import Foundation

public struct EpicChatPick: Equatable, Sendable {
    public var harness: String?
    public var model: String?
    public var effort: String?

    public init(harness: String? = nil, model: String? = nil, effort: String? = nil) {
        self.harness = harness
        self.model = model
        self.effort = effort
    }
}

@MainActor
public final class EpicChatCore {
    public static let actionPollInterval: TimeInterval = 10

    public struct State: Equatable, Sendable {
        public var mode: EpicMode = .paused
        public var needsBrief: Bool = false
        public var pendingMode: EpicMode?
        public var modeError: String?

        public var agentReady: Bool = true
        public var session: ConductorSessionEntry?
        public var messages: [CodingMessage] = []
        public var queuedMessages: [CodingQueuedMessage] = []
        public var liveTurn: LiveTurn?
        public var turnStartedAt: Date?
        public var turnInProgress: Bool = false
        public var pendingText: String?

        public var composerText: String = ""
        public var isSending: Bool = false
        public var isStopping: Bool = false
        public var isCompacting: Bool = false
        public var removingQueuedIds: Set<String> = []

        public var isLoading: Bool = false
        public var hasLoaded: Bool = false
        public var error: String?

        public var actions: [EpicAction] = []
        public var actionsTruncated: Bool = false
        public var actionsError: String?

        public var sessions: [ConductorSessionEntry] = []
        public var options: CodingChatOptions?
        public var policy: EpicPolicy?

        public var pick = EpicChatPick()
        public var hasChangedPick: Bool = false

        public var pastSession: EpicChatSession?

        public var isPast: Bool {
            pastSession != nil
        }

        public var canSend: Bool {
            pastSession == nil && !isSending && trimmedNonEmpty(composerText) != nil
        }

        public var canCompact: Bool {
            pastSession == nil
                && (session?.turns ?? 0) > 0
                && !turnInProgress
                && !isSending
                && !isCompacting
        }

        /// A session that has sent or shown anything. Decides whether the picker sheets show the prompt-cache note.
        public var isStarted: Bool {
            session != nil && (!messages.isEmpty || turnInProgress || pendingText != nil)
        }
    }

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
            }
        }
    }

    public var onChange: ((State) -> Void)?

    public let epicId: String

    private let client: ConductorAPIClient
    private let sleep: @MainActor (TimeInterval) async -> Void
    private let now: @MainActor () -> Date
    private let retryDelay: TimeInterval

    private var isActive = false
    private var isFollowing = false
    private var followTask: Task<Void, Never>?
    private var followGeneration = 0
    private var readGeneration = 0
    private var pendingBaseline = 0
    private var actionSessionId: String?
    private var actionSessionTurns = 0
    private var actionTurnInProgress = false
    private var hasActionBaseline = false
    private var actionReadGeneration = 0
    private var actionReadSequence = 0
    private var sessionsReadSequence = 0
    private var policySequence = 0
    private var loadedSessionId: String?
    private var loadedSessionTurns = 0
    private var loadedTurnInProgress = false
    private var hasLoadedChatSnapshot = false

    private static let maxFailedReloads = 3

    public init(
        epicId: String,
        client: ConductorAPIClient,
        retryDelay: TimeInterval = 2,
        now: @escaping @MainActor () -> Date = { Date() },
        sleep: @escaping @MainActor (TimeInterval) async -> Void = { seconds in
            try? await Task<Never, Never>.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.epicId = epicId
        self.client = client
        self.retryDelay = retryDelay
        self.now = now
        self.sleep = sleep
        self.state = State()
    }

    public func activate() async {
        isActive = true
        await load()
        await loadPolicy()
        await loadSessions()
        await loadOptions()
        await refreshActions()
    }

    public func deactivate() {
        isActive = false
        stopFollow()
    }

    public func wake() async {
        isActive = true
        if state.pastSession != nil {
            await refreshActions()
            return
        }
        await load()
        await refreshActions()
    }

    public func makeActionPoller(
        clock: any PollClock = SystemPollClock(),
        isLowPower: @escaping @MainActor () -> Bool = { false }
    ) -> ForegroundPoller {
        ForegroundPoller(
            clock: clock,
            interval: { Self.actionPollInterval },
            isLowPower: isLowPower
        ) { [weak self] in
            guard let self else {
                return
            }
            await self.pollActions()
        }
    }

    public func setComposerText(_ text: String) {
        state.composerText = text
    }

    public func stageDraft(_ text: String) {
        state.composerText = EpicChatText.addDraftText(state.composerText, text)
    }

    /// Picks a harness and model together, as the grouped Epic Model sheet does. Keeps the current
    /// effort when the new model offers it.
    public func selectChoice(harness: CodingHarness, model: String) {
        state.pick.harness = harness.rawValue
        state.pick.model = model
        let efforts = ChatModelChoices.efforts(options: state.options, harness: harness, model: model)
        state.pick.effort = Self.defaultEffort(current: state.pick.effort, offered: efforts)
        state.hasChangedPick = true
    }

    public func selectModel(_ model: String) {
        state.pick.model = model
        let efforts: [String]
        if let harness = state.pick.harness.flatMap(CodingHarness.init(rawValue:)),
           let option = state.options?.option(for: harness),
           let chosen = option.models.first(where: { $0.model == model })
        {
            efforts = chosen.efforts
        } else {
            efforts = []
        }
        state.pick.effort = Self.defaultEffort(current: state.pick.effort, offered: efforts)
        state.hasChangedPick = true
    }

    public func selectEffort(_ effort: String) {
        state.pick.effort = effort
        state.hasChangedPick = true
    }

    // MARK: - Chat read and follow

    public func load() async {
        guard state.pastSession == nil else {
            return
        }
        readGeneration &+= 1
        let generation = readGeneration
        state.isLoading = true
        do {
            let snapshot = try await client.epicChat(epicId: epicId)
            guard generation == readGeneration else {
                return
            }
            guard state.pastSession == nil else {
                state.isLoading = false
                return
            }
            applyLoadedSnapshot(snapshot)
        } catch is CancellationError {
            guard generation == readGeneration else {
                return
            }
            state.isLoading = false
        } catch {
            guard generation == readGeneration else {
                return
            }
            state.error = conductorErrorMessage(for: error)
            state.isLoading = false
            state.hasLoaded = true
        }
    }

    public func send(_ text: String? = nil) async {
        guard state.pastSession == nil, !state.isSending else {
            return
        }
        let outgoing = text ?? state.composerText
        guard trimmedNonEmpty(outgoing) != nil else {
            return
        }
        let queuing = state.turnInProgress
        state.error = nil
        state.composerText = ""
        let baseline = Self.userMessageCount(matching: outgoing, in: state.messages)
        if !queuing {
            state.pendingText = outgoing
            pendingBaseline = baseline
        }
        state.isSending = true
        let pick: EpicChatPick? = state.hasChangedPick ? state.pick : nil
        do {
            let result = try await client.sendEpicMessage(
                epicId: epicId,
                message: outgoing,
                harness: pick?.harness,
                model: pick?.model,
                effort: pick?.effort
            )
            switch result {
            case .queued(let queue):
                state.queuedMessages = queue
                state.isSending = false
                if !queuing {
                    state.pendingText = nil
                    await load()
                }
            case .started:
                if queuing {
                    state.pendingText = outgoing
                    pendingBaseline = baseline
                }
                if state.pastSession != nil {
                    state.isSending = false
                    return
                }
                readGeneration &+= 1
                state.isLoading = false
                state.hasLoaded = true
                state.liveTurn = LiveTurn()
                state.turnStartedAt = now()
                state.turnInProgress = true
                state.isSending = false
                if let pending = state.pendingText,
                   pendingMessageIsStored(pending, in: state.messages)
                {
                    state.pendingText = nil
                }
                startFollow()
            }
        } catch is CancellationError {
            finishSendFailure(outgoing, clearPending: !queuing)
        } catch {
            if Self.hasCode(error, "turn_in_progress") {
                finishSendFailure(outgoing, showError: false, clearPending: !queuing)
                await load()
            } else {
                finishSendFailure(outgoing, error: error, clearPending: !queuing)
            }
        }
    }

    public func stop() async {
        guard state.session != nil || state.turnInProgress, !state.isStopping else {
            return
        }
        state.isStopping = true
        state.error = nil
        defer { state.isStopping = false }
        let taken: [CodingQueuedMessage]
        do {
            taken = try await client.stopEpicTurn(epicId: epicId)
        } catch is CancellationError {
            return
        } catch {
            state.error = conductorErrorMessage(for: error)
            return
        }
        state.composerText = CodingChatThreadCore.mergeQueuedIntoComposer(
            queued: taken.map(\.text),
            current: state.composerText
        )
        state.queuedMessages = []
        stopFollow()
        state.turnInProgress = false
        state.liveTurn = nil
        state.turnStartedAt = nil
        await load()
    }

    /// Deletes a queued message on the server, then puts its text above the composer draft.
    /// Returns true when the text was added, so the view can focus the composer.
    public func editQueued(id: String) async -> Bool {
        guard state.pastSession == nil, let sessionId = state.session?.id else {
            return false
        }
        guard !state.removingQueuedIds.contains(id),
              let row = state.queuedMessages.first(where: { $0.id == id }) else {
            return false
        }
        state.removingQueuedIds.insert(id)
        defer { state.removingQueuedIds.remove(id) }
        state.error = nil
        do {
            try await client.removeQueuedConductorMessage(sessionId: sessionId, messageId: id)
        } catch is CancellationError {
            return false
        } catch {
            if Self.isNotFound(error) {
                // Stop may have taken the queue first and already merged this text: add nothing.
                let idsBeforeRead = Set(state.queuedMessages.map(\.id))
                do {
                    let fetched = try await client.conductorSessionQueue(sessionId: sessionId)
                    state.queuedMessages = CodingChatThreadCore.queueAfterRead(
                        fetched: fetched,
                        local: state.queuedMessages,
                        idsBeforeRead: idsBeforeRead
                    )
                } catch is CancellationError {
                    return false
                } catch {
                    state.error = conductorErrorMessage(for: error)
                }
            } else {
                state.error = conductorErrorMessage(for: error)
            }
            return false
        }
        state.queuedMessages.removeAll { $0.id == id }
        // Read the draft after the await so text typed meanwhile is kept.
        state.composerText = CodingChatThreadCore.mergeQueuedIntoComposer(
            queued: [row.text],
            current: state.composerText
        )
        return true
    }

    public func removeQueued(id: String) async {
        guard state.pastSession == nil, let sessionId = state.session?.id else {
            return
        }
        guard !state.removingQueuedIds.contains(id) else {
            return
        }
        state.removingQueuedIds.insert(id)
        defer { state.removingQueuedIds.remove(id) }
        state.error = nil
        do {
            try await client.removeQueuedConductorMessage(sessionId: sessionId, messageId: id)
            state.queuedMessages.removeAll { $0.id == id }
        } catch is CancellationError {
            return
        } catch {
            if Self.isNotFound(error) {
                state.queuedMessages.removeAll { $0.id == id }
            } else {
                state.error = conductorErrorMessage(for: error)
            }
        }
    }

    public func compact() async {
        guard state.canCompact else {
            return
        }
        state.error = nil
        state.isCompacting = true
        defer { state.isCompacting = false }
        do {
            try await client.compactEpicChat(epicId: epicId)
            if state.pastSession != nil {
                return
            }
            readGeneration &+= 1
            state.isLoading = false
            state.hasLoaded = true
            state.liveTurn = LiveTurn()
            state.turnStartedAt = now()
            state.turnInProgress = true
            startFollow()
        } catch is CancellationError {
            return
        } catch {
            if Self.hasCode(error, "turn_in_progress") {
                await load()
            } else {
                state.error = conductorErrorMessage(for: error)
            }
        }
    }

    public func startNewChat() async {
        guard state.pastSession == nil else {
            return
        }
        state.error = nil
        let composerAtStart = state.composerText
        do {
            let snapshot = try await client.newEpicChat(epicId: epicId)
            readGeneration &+= 1
            stopFollow()
            state.agentReady = snapshot.agentReady
            state.session = snapshot.session
            state.messages = snapshot.messages
            state.queuedMessages = snapshot.queuedMessages
            state.liveTurn = nil
            state.turnInProgress = snapshot.turnInProgress
            state.turnStartedAt = nil
            state.pendingText = nil
            state.actions = []
            state.actionsTruncated = false
            actionReadGeneration &+= 1
            loadedSessionId = snapshot.session?.id
            loadedSessionTurns = snapshot.session?.turns ?? 0
            loadedTurnInProgress = snapshot.turnInProgress
            hasLoadedChatSnapshot = true
            if state.composerText == composerAtStart {
                state.composerText = ""
            }
            state.isLoading = false
            state.hasLoaded = true
            if let session = snapshot.session, !state.hasChangedPick {
                state.pick = EpicChatPick(
                    harness: session.harness ?? state.pick.harness,
                    model: session.model ?? state.pick.model,
                    effort: session.effort ?? state.pick.effort
                )
            }
            await loadSessions()
        } catch is CancellationError {
            return
        } catch {
            state.error = conductorErrorMessage(for: error)
        }
    }

    // MARK: - Past sessions

    public func openSession(id: String) async {
        guard state.pastSession?.id != id else {
            return
        }
        state.error = nil
        actionReadGeneration &+= 1
        let generation = actionReadGeneration
        do {
            let session = try await client.epicSession(id: id)
            guard generation == actionReadGeneration else {
                return
            }
            readGeneration &+= 1
            stopFollow()
            state.pastSession = session
            state.turnInProgress = false
            state.liveTurn = nil
            state.turnStartedAt = nil
            state.isLoading = false
            state.actions = []
            state.actionsTruncated = false
            state.actionsError = nil
        } catch is CancellationError {
            return
        } catch {
            guard generation == actionReadGeneration else {
                return
            }
            state.error = conductorErrorMessage(for: error)
            return
        }
        actionReadSequence &+= 1
        let sequence = actionReadSequence
        do {
            let list = try await client.epicActions(epicId: epicId, sessionId: id)
            guard generation == actionReadGeneration, sequence == actionReadSequence else {
                return
            }
            applyActionList(list)
        } catch is CancellationError {
            return
        } catch {
            guard generation == actionReadGeneration, sequence == actionReadSequence else {
                return
            }
            state.actionsError = conductorErrorMessage(for: error)
        }
    }

    public func openActive() async {
        guard state.pastSession != nil else {
            return
        }
        state.pastSession = nil
        actionReadGeneration &+= 1
        state.actions = []
        state.actionsTruncated = false
        state.actionsError = nil
        state.error = nil
        await load()
        await refreshActions()
    }

    // MARK: - Action poll

    public func refreshActions() async {
        let requestedPastId = state.pastSession?.id
        let generation = actionReadGeneration
        actionReadSequence &+= 1
        let sequence = actionReadSequence
        let previousId = actionSessionId
        let previousTurns = actionSessionTurns
        let previousTurnInProgress = actionTurnInProgress
        do {
            let list = try await client.epicActions(
                epicId: epicId,
                sessionId: requestedPastId
            )
            guard generation == actionReadGeneration, sequence == actionReadSequence else {
                return
            }
            guard state.pastSession?.id == requestedPastId else {
                return
            }
            applyActionList(list)
            guard requestedPastId == nil, !isFollowing, hasLoadedChatSnapshot else {
                return
            }
            let sessionChanged = list.session?.id != loadedSessionId
            let turnsChanged = (list.session?.turns ?? 0) != loadedSessionTurns
            let turnStateChanged = list.turnInProgress != loadedTurnInProgress
            if sessionChanged || turnsChanged || turnStateChanged {
                await load()
                restoreActionBaselineIfReadFailed(
                    id: previousId,
                    turns: previousTurns,
                    running: previousTurnInProgress
                )
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == actionReadGeneration, sequence == actionReadSequence else {
                return
            }
            state.actionsError = conductorErrorMessage(for: error)
        }
    }

    public func pollActions() async {
        if state.pastSession != nil {
            await refreshActions()
            return
        }
        let generation = actionReadGeneration
        actionReadSequence &+= 1
        let sequence = actionReadSequence
        let previousId = actionSessionId
        let previousTurns = actionSessionTurns
        let previousTurnInProgress = actionTurnInProgress
        let hadBaseline = hasActionBaseline
        do {
            let list = try await client.epicActions(epicId: epicId, sessionId: nil)
            guard generation == actionReadGeneration, sequence == actionReadSequence else {
                return
            }
            guard state.pastSession == nil else {
                return
            }
            applyActionList(list)
            guard hadBaseline else {
                guard hasLoadedChatSnapshot else {
                    return
                }
                let sessionChanged = list.session?.id != loadedSessionId
                let turnsChanged = (list.session?.turns ?? 0) != loadedSessionTurns
                let turnStateChanged = list.turnInProgress != loadedTurnInProgress
                if sessionChanged {
                    await loadSessions()
                }
                if (sessionChanged || turnsChanged || turnStateChanged), !isFollowing {
                    let loadedId = loadedSessionId
                    let loadedTurns = loadedSessionTurns
                    let loadedRunning = loadedTurnInProgress
                    await load()
                    restoreActionBaselineIfReadFailed(
                        id: loadedId,
                        turns: loadedTurns,
                        running: loadedRunning
                    )
                }
                return
            }
            let sessionChanged = list.session?.id != previousId
            let turnsChanged = (list.session?.turns ?? 0) != previousTurns
            let turnStateChanged = list.turnInProgress != previousTurnInProgress
            if sessionChanged {
                await loadSessions()
                if !isFollowing {
                    await load()
                    restoreActionBaselineIfReadFailed(id: previousId, turns: previousTurns, running: previousTurnInProgress)
                }
            } else if turnsChanged || turnStateChanged {
                if !isFollowing {
                    await load()
                    restoreActionBaselineIfReadFailed(id: previousId, turns: previousTurns, running: previousTurnInProgress)
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard generation == actionReadGeneration, sequence == actionReadSequence else {
                return
            }
            state.actionsError = conductorErrorMessage(for: error)
        }
    }

    // MARK: - Mode switch

    public func requestMode(_ mode: EpicMode) async {
        guard mode != state.mode else {
            return
        }
        state.modeError = nil
        if mode == .autopilot && !hasNorthStarBrief {
            state.needsBrief = true
            return
        }
        state.needsBrief = false
        if state.mode == .paused {
            state.pendingMode = mode
            return
        }
        let previous = state.mode
        state.mode = mode
        await saveMode(mode, previous: previous)
    }

    public func confirmMode() async {
        guard let pending = state.pendingMode else {
            return
        }
        state.pendingMode = nil
        state.modeError = nil
        if pending == .autopilot && !hasNorthStarBrief {
            state.needsBrief = true
            return
        }
        let previous = state.mode
        state.mode = pending
        await saveMode(pending, previous: previous)
    }

    public func cancelMode() {
        state.pendingMode = nil
    }

    private func saveMode(_ mode: EpicMode, previous: EpicMode) async {
        policySequence &+= 1
        do {
            let policy = try await client.setEpicMode(epicId: epicId, mode: mode)
            state.policy = policy
            state.mode = mode
            state.needsBrief = false
            state.modeError = nil
        } catch is CancellationError {
            state.mode = previous
        } catch {
            state.mode = previous
            if Self.isNorthStarBriefRequired(error) {
                state.needsBrief = true
                state.modeError = nil
            } else {
                state.modeError = conductorErrorMessage(for: error)
            }
        }
    }

    // MARK: - Private reads

    private var hasNorthStarBrief: Bool {
        trimmedNonEmpty(state.policy?.northStarBrief) != nil
    }

    public func loadPolicy() async {
        policySequence &+= 1
        let sequence = policySequence
        do {
            let policy = try await client.epicPolicy(epicId: epicId)
            guard sequence == policySequence else {
                return
            }
            state.policy = policy
            if state.pendingMode == nil {
                state.mode = policy.epicMode
            }
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    private func loadSessions() async {
        sessionsReadSequence &+= 1
        let sequence = sessionsReadSequence
        do {
            let sessions = try await client.epicSessions(epicId: epicId)
            guard sequence == sessionsReadSequence else {
                return
            }
            state.sessions = sessions
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    private func loadOptions() async {
        do {
            let options = try await client.conductorOptions(role: "autopilot")
            state.options = options
            if !state.hasChangedPick {
                state.pick = EpicChatPick(
                    harness: state.pick.harness ?? options.defaultHarness,
                    model: state.pick.model ?? options.defaultModel,
                    effort: state.pick.effort ?? options.defaultEffort
                )
            }
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    /// Keeps the chat reload pending: when the read after a detected change failed,
    /// the old baseline returns so the next poll sees the change again.
    private func restoreActionBaselineIfReadFailed(id: String?, turns: Int, running: Bool) {
        guard state.error != nil else {
            return
        }
        actionSessionId = id
        actionSessionTurns = turns
        actionTurnInProgress = running
    }

    private func applyActionList(_ list: EpicActionList) {
        state.actions = list.actions
        state.actionsTruncated = list.truncated
        state.actionsError = nil
        actionSessionId = list.session?.id
        actionSessionTurns = list.session?.turns ?? 0
        actionTurnInProgress = list.turnInProgress
        hasActionBaseline = true
    }

    // MARK: - Private state application

    private func applyLoadedSnapshot(_ snapshot: EpicChatSnapshot) {
        guard state.pastSession == nil else {
            return
        }
        let following = isFollowing
        state.agentReady = snapshot.agentReady
        state.session = snapshot.session
        state.messages = snapshot.messages
        state.queuedMessages = snapshot.queuedMessages
        loadedSessionId = snapshot.session?.id
        loadedSessionTurns = snapshot.session?.turns ?? 0
        loadedTurnInProgress = snapshot.turnInProgress
        hasLoadedChatSnapshot = true
        if !state.hasChangedPick, let session = snapshot.session {
            state.pick = EpicChatPick(
                harness: session.harness ?? state.pick.harness,
                model: session.model ?? state.pick.model,
                effort: session.effort ?? state.pick.effort
            )
        }
        if !following {
            state.liveTurn = nil
            if snapshot.turnInProgress {
                state.turnInProgress = true
                state.turnStartedAt = state.turnStartedAt ?? now()
            } else {
                state.turnInProgress = false
                state.turnStartedAt = nil
            }
        }
        reconcilePending(with: snapshot)
        state.isLoading = false
        state.hasLoaded = true
        state.error = nil
        if snapshot.turnInProgress, !following, isActive, state.pastSession == nil {
            startFollow()
        }
    }

    private func applyFollowSnapshot(_ snapshot: EpicChatSnapshot) {
        state.agentReady = snapshot.agentReady
        state.session = snapshot.session
        state.messages = snapshot.messages
        state.queuedMessages = snapshot.queuedMessages
        loadedSessionId = snapshot.session?.id
        loadedSessionTurns = snapshot.session?.turns ?? 0
        loadedTurnInProgress = snapshot.turnInProgress
        hasLoadedChatSnapshot = true
        reconcilePending(with: snapshot)
        state.isLoading = false
        state.hasLoaded = true
        state.error = nil
    }

    private func reconcilePending(with snapshot: EpicChatSnapshot) {
        guard let pending = state.pendingText else {
            return
        }
        if pendingMessageIsStored(pending, in: snapshot.messages) {
            state.pendingText = nil
        } else if !state.isSending && !snapshot.turnInProgress {
            state.pendingText = nil
        }
    }

    private func finishSendFailure(
        _ outgoing: String,
        error: Error? = nil,
        showError: Bool = true,
        clearPending: Bool = true
    ) {
        state.isSending = false
        if clearPending {
            state.pendingText = nil
        }
        if state.composerText.isEmpty {
            state.composerText = outgoing
        }
        if showError, let error {
            state.error = conductorErrorMessage(for: error)
        }
    }

    private static func userMessageCount(matching text: String, in messages: [CodingMessage]) -> Int {
        let target = trimmedNonEmpty(text) ?? text
        return messages.filter { message in
            guard message.isUser else {
                return false
            }
            return (trimmedNonEmpty(message.text) ?? message.text) == target
        }.count
    }

    private func pendingMessageIsStored(_ pending: String, in messages: [CodingMessage]) -> Bool {
        Self.userMessageCount(matching: pending, in: messages) > pendingBaseline
    }

    private static func defaultEffort(current: String?, offered: [String]) -> String? {
        if offered.isEmpty {
            return current
        }
        if let current, offered.contains(current) {
            return current
        }
        if offered.contains("medium") {
            return "medium"
        }
        return offered.first ?? current
    }

    // MARK: - Follow

    private func stopFollow() {
        followGeneration &+= 1
        followTask?.cancel()
        followTask = nil
        isFollowing = false
    }

    private func startFollow() {
        stopFollow()
        let generation = followGeneration
        state.turnInProgress = true
        if state.liveTurn == nil {
            state.liveTurn = LiveTurn()
        }
        if state.turnStartedAt == nil {
            state.turnStartedAt = now()
        }
        isFollowing = true
        followTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            await self.runFollow(generation: generation)
            if self.followGeneration == generation {
                self.followTask = nil
                self.isFollowing = false
            }
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        !Task.isCancelled && followGeneration == generation
    }

    private func consumeEpicStream(generation: Int) async {
        do {
            let stream = try await client.epicTurnStream(epicId: epicId)
            for try await event in stream {
                guard isCurrent(generation) else {
                    return
                }
                var live = state.liveTurn ?? LiveTurn()
                live.apply(event)
                state.liveTurn = live
            }
        } catch is CancellationError {
            return
        } catch {
            return
        }
    }

    private func runFollow(generation: Int) async {
        var failedReads = 0
        var needStream = true
        while isCurrent(generation) {
            if needStream {
                state.liveTurn = LiveTurn()
                await consumeEpicStream(generation: generation)
                guard isCurrent(generation) else {
                    return
                }
            }
            readGeneration &+= 1
            let read = readGeneration
            do {
                let snapshot = try await client.epicChat(epicId: epicId)
                guard isCurrent(generation) else {
                    return
                }
                guard read == readGeneration else {
                    await sleep(retryDelay)
                    needStream = false
                    continue
                }
                failedReads = 0
                applyFollowSnapshot(snapshot)
                if snapshot.turnInProgress {
                    state.turnInProgress = true
                    state.turnStartedAt = state.turnStartedAt ?? now()
                    await sleep(retryDelay)
                    guard isCurrent(generation) else {
                        return
                    }
                    state.liveTurn = LiveTurn()
                    needStream = true
                    continue
                }
                state.turnInProgress = false
                state.liveTurn = nil
                state.turnStartedAt = nil
                return
            } catch is CancellationError {
                return
            } catch {
                guard isCurrent(generation) else {
                    return
                }
                guard read == readGeneration else {
                    // A newer read took over; the consecutive-failure streak starts fresh.
                    failedReads = 0
                    await sleep(retryDelay)
                    guard isCurrent(generation) else {
                        return
                    }
                    needStream = false
                    continue
                }
                failedReads += 1
                if failedReads >= Self.maxFailedReloads {
                    state.error = conductorErrorMessage(for: error)
                    state.isLoading = false
                    return
                }
                await sleep(retryDelay)
                guard isCurrent(generation) else {
                    return
                }
                needStream = false
                continue
            }
        }
    }

    private static func hasCode(_ error: Error, _ expected: String) -> Bool {
        guard let apiError = error as? ConductorAPIError,
              case .server(_, let code, _) = apiError
        else {
            return false
        }
        return code == expected
    }

    private static func isNotFound(_ error: Error) -> Bool {
        guard let apiError = error as? ConductorAPIError,
              case .server(let status, _, _) = apiError
        else {
            return false
        }
        return status == 404
    }

    private static func isNorthStarBriefRequired(_ error: Error) -> Bool {
        guard let apiError = error as? ConductorAPIError,
              case .server(let status, let code, _) = apiError
        else {
            return false
        }
        return status == 409 && code == "north_star_brief_required"
    }
}
