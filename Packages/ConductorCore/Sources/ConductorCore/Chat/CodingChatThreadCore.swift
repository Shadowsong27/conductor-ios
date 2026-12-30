import Foundation

public struct CodingTurnOptions: Sendable, Equatable {
    public var model: String
    public var effort: String
    public var mode: CodingMode

    public init(model: String = "", effort: String = "", mode: CodingMode = .build) {
        self.model = model
        self.effort = effort
        self.mode = mode
    }
}

@MainActor
public final class CodingChatThreadCore {
    public struct State: Equatable, Sendable {
        public var chat: CodingChatSummary?
        public var messages: [CodingMessage]
        public var liveTurn: LiveTurn?
        public var turnStartedAt: Date?
        public var pendingText: String?
        public var turnOptions: CodingTurnOptions
        public var options: CodingChatOptions?
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var isSending: Bool
        public var isStopping: Bool
        public var error: String?
        public var openedTerminal: TerminalRecord?
        public var composerText: String
        public var queuedMessages: [CodingQueuedMessage]
        public var removingQueuedIds: Set<String>
        public var isCompacting: Bool

        public init(
            chat: CodingChatSummary? = nil,
            messages: [CodingMessage] = [],
            liveTurn: LiveTurn? = nil,
            turnStartedAt: Date? = nil,
            pendingText: String? = nil,
            turnOptions: CodingTurnOptions = CodingTurnOptions(),
            options: CodingChatOptions? = nil,
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            isSending: Bool = false,
            isStopping: Bool = false,
            error: String? = nil,
            openedTerminal: TerminalRecord? = nil,
            composerText: String = "",
            queuedMessages: [CodingQueuedMessage] = [],
            removingQueuedIds: Set<String> = [],
            isCompacting: Bool = false
        ) {
            self.chat = chat
            self.messages = messages
            self.liveTurn = liveTurn
            self.turnStartedAt = turnStartedAt
            self.pendingText = pendingText
            self.turnOptions = turnOptions
            self.options = options
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.isSending = isSending
            self.isStopping = isStopping
            self.error = error
            self.openedTerminal = openedTerminal
            self.composerText = composerText
            self.queuedMessages = queuedMessages
            self.removingQueuedIds = removingQueuedIds
            self.isCompacting = isCompacting
        }

        public var sessionId: String? { chat?.sessionId }

        public var isClosed: Bool {
            guard let chat else {
                return false
            }
            return chat.status == .closed
        }

        public var hasTurnRunning: Bool {
            if let liveTurn {
                return !liveTurn.isEnded
            }
            return chat?.activeTurn != nil
        }

        /// A chat that has sent or shown anything. Decides whether the picker sheets show the prompt-cache note.
        public var isStarted: Bool {
            !messages.isEmpty || pendingText != nil || hasTurnRunning
        }

        public var canSend: Bool {
            guard let chat, chat.status != .closed else {
                return false
            }
            return !isSending && !(liveTurn?.isEnded ?? false)
        }

        public var canCompact: Bool {
            guard let chat, chat.status != .closed else {
                return false
            }
            return chat.sessionId != nil && !isSending && !isCompacting && !hasTurnRunning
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

    public let chatId: String

    private let client: ConductorAPIClient
    private let sleep: @MainActor (TimeInterval) async -> Void
    private let now: @MainActor () -> Date
    private let retryDelay: TimeInterval

    private var isActive = false
    private var hasSeededTurnOptions = false
    private var pendingBaseline = 0
    private var readGeneration = 0
    private var followGeneration = 0
    private var followTask: Task<Void, Never>?

    private static let maxFailedReloads = 3

    public init(
        chatId: String,
        client: ConductorAPIClient,
        retryDelay: TimeInterval = 2,
        now: @escaping @MainActor () -> Date = { Date() },
        sleep: @escaping @MainActor (TimeInterval) async -> Void = { seconds in
            try? await Task<Never, Never>.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.chatId = chatId
        self.client = client
        self.retryDelay = retryDelay
        self.now = now
        self.sleep = sleep
        self.state = State()
    }

    public var canSend: Bool {
        state.canSend
    }

    public func activate() async {
        isActive = true
        await load()
    }

    public func deactivate() {
        isActive = false
        stopFollow()
    }

    public func wake() async {
        isActive = true
        await load()
    }

    public func setComposerText(_ text: String) {
        state.composerText = text
    }

    public func clearOpenedTerminal() {
        state.openedTerminal = nil
    }

    public func selectModel(_ model: String) {
        state.turnOptions.model = model
        let harness = state.chat?.harness ?? CodingHarness.unknown("")
        let options = state.options?.option(for: harness)
        let efforts = options?.models.first { $0.model == model }?.efforts ?? []
        state.turnOptions.effort = Self.defaultEffort(
            current: state.turnOptions.effort,
            offered: efforts
        )
    }

    public func selectEffort(_ effort: String) {
        state.turnOptions.effort = effort
    }

    public func selectMode(_ mode: CodingMode) {
        if mode == .plan || state.chat?.buildAllowed != false {
            state.turnOptions.mode = mode
        } else {
            state.turnOptions.mode = .plan
        }
    }

    nonisolated static func defaultEffort(current: String, offered: [String]) -> String {
        if offered.contains(current) {
            return current
        }
        if offered.contains("medium") {
            return "medium"
        }
        if let first = offered.first {
            return first
        }
        return ""
    }

    public func load() async {
        readGeneration &+= 1
        let generation = readGeneration
        state.isLoading = true
        do {
            let view = try await client.codingChat(id: chatId)
            guard generation == readGeneration else {
                return
            }
            applyView(view)
            if isActive, let streamPath = view.activeTurn?.streamPath, !streamPath.isEmpty {
                startFollow(streamPath: streamPath)
            } else {
                stopFollow()
            }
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
        guard state.canSend else {
            return
        }
        let outgoing = text ?? state.composerText
        guard trimmedNonEmpty(outgoing) != nil else {
            return
        }
        let queuing = state.hasTurnRunning
        state.error = nil
        state.composerText = ""
        // Read before the POST: a reload that lands while it is in flight already counts the new message.
        let baseline = Self.userMessageCount(matching: outgoing, in: state.messages)
        if !queuing {
            state.pendingText = outgoing
            pendingBaseline = baseline
        }
        state.isSending = true
        let request = CodingTurnRequest(
            message: outgoing,
            model: trimmedNonEmpty(state.turnOptions.model),
            effort: trimmedNonEmpty(state.turnOptions.effort),
            mode: queuing ? nil : state.turnOptions.mode
        )
        do {
            let result = try await client.startCodingTurn(chatId: chatId, request)
            switch result {
            case .queued(_, let queue):
                state.queuedMessages = queue
                state.isSending = false
                if !queuing {
                    // The chat looked idle but another client had a turn running: the
                    // message is queued server-side, so drop the pending bubble and resync.
                    state.pendingText = nil
                    await load()
                }
            case .started(let started):
                if queuing {
                    // The turn ended before this send: the server started a new turn from it.
                    state.pendingText = outgoing
                    pendingBaseline = baseline
                }
                readGeneration &+= 1
                state.isLoading = false
                state.hasLoaded = true
                state.liveTurn = LiveTurn()
                state.turnStartedAt = now()
                state.isSending = false
                if pendingMessageIsStored(in: state.messages) {
                    state.pendingText = nil
                }
                if isActive {
                    startFollow(streamPath: started.streamPath)
                }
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

    public func removeQueued(id: String) async {
        guard !state.removingQueuedIds.contains(id) else {
            return
        }
        state.removingQueuedIds.insert(id)
        defer { state.removingQueuedIds.remove(id) }
        state.error = nil
        do {
            try await client.removeQueuedCodingMessage(chatId: chatId, messageId: id)
            state.queuedMessages.removeAll { $0.id == id }
        } catch is CancellationError {
            return
        } catch {
            if Self.isNotFound(error) {
                do {
                    let queue = try await client.codingChatQueue(chatId: chatId)
                    state.queuedMessages = queue
                } catch is CancellationError {
                    return
                } catch {
                    state.error = conductorErrorMessage(for: error)
                }
            } else {
                state.error = conductorErrorMessage(for: error)
            }
        }
    }

    /// Deletes a queued message on the server, then puts its text above the composer draft.
    /// Returns true when the text was added, so the view can focus the composer.
    public func editQueued(id: String) async -> Bool {
        guard !state.removingQueuedIds.contains(id),
              let row = state.queuedMessages.first(where: { $0.id == id }) else {
            return false
        }
        state.removingQueuedIds.insert(id)
        defer { state.removingQueuedIds.remove(id) }
        state.error = nil
        do {
            try await client.removeQueuedCodingMessage(chatId: chatId, messageId: id)
        } catch is CancellationError {
            return false
        } catch {
            if Self.isNotFound(error) {
                // Stop may have taken the queue first and already merged this text: add nothing.
                let idsBeforeRead = Set(state.queuedMessages.map(\.id))
                do {
                    let fetched = try await client.codingChatQueue(chatId: chatId)
                    state.queuedMessages = Self.queueAfterRead(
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
        state.composerText = Self.mergeQueuedIntoComposer(
            queued: [row.text],
            current: state.composerText
        )
        return true
    }

    public func stop() async {
        guard state.chat != nil, !state.isStopping else {
            return
        }
        state.isStopping = true
        state.error = nil
        defer { state.isStopping = false }
        let taken: [CodingQueuedMessage]
        do {
            taken = try await client.stopCodingTurn(chatId: chatId)
        } catch is CancellationError {
            return
        } catch {
            state.error = conductorErrorMessage(for: error)
            return
        }
        state.composerText = Self.mergeQueuedIntoComposer(
            queued: taken.map(\.text),
            current: state.composerText
        )
        state.queuedMessages = []
        await load()
    }

    public func compact() async {
        guard state.canCompact else {
            return
        }
        state.error = nil
        state.isCompacting = true
        defer { state.isCompacting = false }
        do {
            let started = try await client.compactCodingChat(chatId: chatId)
            readGeneration &+= 1
            state.isLoading = false
            state.hasLoaded = true
            state.liveTurn = LiveTurn()
            state.turnStartedAt = now()
            if isActive {
                startFollow(streamPath: started.streamPath)
            }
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

    public func close() async {
        state.error = nil
        do {
            _ = try await client.closeCodingChat(id: chatId)
        } catch is CancellationError {
            return
        } catch {
            state.error = conductorErrorMessage(for: error)
            return
        }
        await load()
    }

    public func openTerminal() async {
        state.error = nil
        do {
            let record = try await client.openCodingChatTerminal(chatId: chatId)
            state.openedTerminal = record
        } catch is CancellationError {
            return
        } catch {
            state.error = conductorErrorMessage(for: error)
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

    /// Queue after a re-read that answered an edit's 404. Rows the server returned win. A row added
    /// locally while the GET was in flight (not in `idsBeforeRead`) survives unless the GET already has it.
    nonisolated static func queueAfterRead(
        fetched: [CodingQueuedMessage],
        local: [CodingQueuedMessage],
        idsBeforeRead: Set<String>
    ) -> [CodingQueuedMessage] {
        let fetchedIds = Set(fetched.map(\.id))
        let addedDuringRead = local.filter {
            !idsBeforeRead.contains($0.id) && !fetchedIds.contains($0.id)
        }
        return fetched + addedDuringRead
    }

    nonisolated static func mergeQueuedIntoComposer(
        queued: [String],
        current: String
    ) -> String {
        (queued + [current])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private func applyView(_ view: CodingChatView) {
        state.chat = view.summary
        state.messages = view.messages
        state.options = view.options
        state.queuedMessages = view.queuedMessages
        if !hasSeededTurnOptions {
            state.turnOptions = CodingTurnOptions(
                model: view.summary.model,
                effort: view.summary.effort,
                mode: view.summary.mode
            )
            hasSeededTurnOptions = true
        }
        if !view.summary.buildAllowed {
            state.turnOptions.mode = .plan
        }
        let resumedStartedAt: Date?
        if let startedAt = view.activeTurn?.startedAt {
            resumedStartedAt = startedAt
        } else if view.activeTurn != nil {
            resumedStartedAt = state.turnStartedAt ?? now()
        } else {
            resumedStartedAt = nil
        }
        state.turnStartedAt = resumedStartedAt
        state.liveTurn = nil
        if state.pendingText != nil {
            let stored = pendingMessageIsStored(in: view.messages)
            let hasActiveTurn = view.activeTurn != nil
            if stored {
                state.pendingText = nil
            } else if !state.isSending && !hasActiveTurn {
                state.pendingText = nil
            }
        }
        state.error = view.activeTurn == nil ? view.error : nil
        state.isLoading = false
        state.hasLoaded = true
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

    private func pendingMessageIsStored(in messages: [CodingMessage]) -> Bool {
        guard let pending = state.pendingText else {
            return false
        }
        return Self.userMessageCount(matching: pending, in: messages) > pendingBaseline
    }

    private func stopFollow() {
        followGeneration &+= 1
        followTask?.cancel()
        followTask = nil
    }

    private func startFollow(streamPath: String) {
        stopFollow()
        let generation = followGeneration
        state.liveTurn = LiveTurn()
        followTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            await self.runFollow(streamPath: streamPath, generation: generation)
            if self.followGeneration == generation {
                self.followTask = nil
            }
        }
    }

    private func isCurrent(_ generation: Int) -> Bool {
        !Task.isCancelled && followGeneration == generation
    }

    private func consumeStream(path: String, generation: Int) async throws {
        let stream = try await client.codingTurnStream(path: path)
        for try await event in stream {
            guard isCurrent(generation) else {
                return
            }
            var live = state.liveTurn ?? LiveTurn()
            live.apply(event)
            state.liveTurn = live
        }
    }

    private func runFollow(streamPath: String, generation: Int) async {
        var nextPath: String? = streamPath
        var failedReloads = 0
        while isCurrent(generation) {
            var streamFailed = false
            if let path = nextPath {
                do {
                    try await consumeStream(path: path, generation: generation)
                } catch is CancellationError {
                    return
                } catch {
                    guard isCurrent(generation) else {
                        return
                    }
                    if !Self.isNotFound(error) {
                        streamFailed = true
                    }
                }
                guard isCurrent(generation) else {
                    return
                }
                if streamFailed {
                    await sleep(retryDelay)
                    guard isCurrent(generation) else {
                        return
                    }
                }
            }
            do {
                let view = try await client.codingChat(id: chatId)
                guard isCurrent(generation) else {
                    return
                }
                applyView(view)
                failedReloads = 0
                if let activePath = view.activeTurn?.streamPath, !activePath.isEmpty {
                    state.liveTurn = LiveTurn()
                    if !streamFailed {
                        await sleep(retryDelay)
                        guard isCurrent(generation) else {
                            return
                        }
                    }
                    nextPath = activePath
                    continue
                }
                return
            } catch is CancellationError {
                return
            } catch {
                guard isCurrent(generation) else {
                    return
                }
                failedReloads += 1
                if failedReloads >= Self.maxFailedReloads {
                    state.error = conductorErrorMessage(for: error)
                    state.isLoading = false
                    return
                }
                await sleep(retryDelay)
                guard isCurrent(generation) else {
                    return
                }
                nextPath = nil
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
}
