import Foundation

@MainActor
public final class ChatThreadCore {
    public enum Source: Equatable, Sendable {
        case session(id: String)
        case decision(id: String)
    }

    public struct State: Equatable, Sendable {
        public var sessionId: String?
        public var status: String?
        public var messages: [ConductorMessage]
        public var queuedMessages: [QueuedMessage]
        public var turnInProgress: Bool
        public var turnCount: Int
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var isPolling: Bool
        public var isReadOnly: Bool
        public var canContinue: Bool
        public var isDecisionAnswered: Bool
        public var isSending: Bool
        public var pendingText: String?
        public var composerText: String
        public var error: String?
        public var lastReadAt: Date?

        public init(
            sessionId: String? = nil,
            status: String? = nil,
            messages: [ConductorMessage] = [],
            queuedMessages: [QueuedMessage] = [],
            turnInProgress: Bool = false,
            turnCount: Int = 0,
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            isPolling: Bool = false,
            isReadOnly: Bool = false,
            canContinue: Bool = false,
            isDecisionAnswered: Bool = false,
            isSending: Bool = false,
            pendingText: String? = nil,
            composerText: String = "",
            error: String? = nil,
            lastReadAt: Date? = nil
        ) {
            self.sessionId = sessionId
            self.status = status
            self.messages = messages
            self.queuedMessages = queuedMessages
            self.turnInProgress = turnInProgress
            self.turnCount = turnCount
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.isPolling = isPolling
            self.isReadOnly = isReadOnly
            self.canContinue = canContinue
            self.isDecisionAnswered = isDecisionAnswered
            self.isSending = isSending
            self.pendingText = pendingText
            self.composerText = composerText
            self.error = error
            self.lastReadAt = lastReadAt
        }

        public var canSend: Bool {
            !isReadOnly && !isDecisionAnswered && !isSending
        }

        public var isComposerDisabled: Bool {
            isReadOnly || isDecisionAnswered
        }
    }

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
                syncPolling()
            }
        }
    }

    public var onChange: ((State) -> Void)?

    public let source: Source

    private let client: ConductorAPIClient
    private let now: () -> Date
    private let pollInterval: TimeInterval
    private let sleep: @MainActor (TimeInterval) async -> Void
    private var isActive = false
    private var pollTask: Task<Void, Never>?
    private var pollGeneration = 0
    private var readGeneration = 0
    private var pendingSendId: UUID?
    private var pendingSendText: String?
    private var firstSendSucceeded = false
    private var pendingBaselineUserCount = 0
    private var actionError: String?
    private var readError: String?

    private func publishError() {
        state.error = actionError ?? readError
    }

    public init(
        source: Source,
        client: ConductorAPIClient,
        now: @escaping () -> Date = { Date() },
        pollInterval: TimeInterval = 3,
        sleep: @escaping @MainActor (TimeInterval) async -> Void = { seconds in
            try? await Task<Never, Never>.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        }
    ) {
        self.pollInterval = pollInterval
        self.sleep = sleep
        self.source = source
        self.client = client
        self.now = now
        var initial = State()
        if case .session(let id) = source {
            initial.sessionId = id
        }
        self.state = initial
    }

    public var canSend: Bool {
        state.canSend
    }

    /// The screen appeared: load the chat and poll while a turn or queue is active.
    public func activate() async {
        isActive = true
        await load()
        syncPolling()
    }

    /// The screen went away or the app left the foreground: stop polling.
    public func deactivate() {
        isActive = false
        stopPolling()
    }

    /// The app returned to the foreground: reload and resume polling if needed.
    public func wake() async {
        await activate()
    }

    private func syncPolling() {
        if isActive && state.isPolling {
            startPollingIfNeeded()
        } else {
            stopPolling()
        }
    }

    private func startPollingIfNeeded() {
        guard pollTask == nil else {
            return
        }
        pollGeneration &+= 1
        let generation = pollGeneration
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let interval = self?.pollInterval, let sleeper = self?.sleep else {
                    return
                }
                await sleeper(interval)
                guard !Task.isCancelled,
                      let self,
                      self.pollGeneration == generation,
                      self.isActive,
                      self.state.isPolling
                else {
                    break
                }
                await self.poll()
            }
            guard let self, self.pollGeneration == generation else {
                return
            }
            self.pollTask = nil
        }
    }

    private func stopPolling() {
        pollGeneration &+= 1
        pollTask?.cancel()
        pollTask = nil
    }

    public func setComposerText(_ text: String) {
        state.composerText = text
    }

    public func load() async {
        readGeneration &+= 1
        let generation = readGeneration
        state.isLoading = true

        switch source {
        case .session(let id):
            do {
                let view = try await client.conductorSession(id: id)
                guard generation == readGeneration else {
                    return
                }
                apply(view, decisionSource: false)
            } catch is CancellationError {
                guard generation == readGeneration else {
                    return
                }
                state.isLoading = false
            } catch {
                guard generation == readGeneration else {
                    return
                }
                readError = conductorErrorMessage(for: error)
                publishError()
                state.isLoading = false
                state.hasLoaded = true
            }

        case .decision(let id):
            do {
                let entry = try await client.decisionChat(id: id)
                guard generation == readGeneration else {
                    return
                }
                guard let entry else {
                    clearForEmptyDecisionChat()
                    return
                }
                state.sessionId = entry.id
                state.turnCount = entry.turns
                if entry.turns > 0 {
                    firstSendSucceeded = true
                }
                let view = try await client.conductorSession(id: entry.id)
                guard generation == readGeneration else {
                    return
                }
                apply(view, decisionSource: true)
            } catch is CancellationError {
                guard generation == readGeneration else {
                    return
                }
                state.isLoading = false
            } catch {
                guard generation == readGeneration else {
                    return
                }
                readError = conductorErrorMessage(for: error)
                publishError()
                state.isLoading = false
                state.hasLoaded = true
            }
        }
    }

    public func poll() async {
        guard let id = state.sessionId else {
            return
        }
        readGeneration &+= 1
        let generation = readGeneration
        do {
            let view = try await client.conductorSession(id: id)
            guard generation == readGeneration else {
                return
            }
            let isDecisionSource: Bool
            if case .decision = source {
                isDecisionSource = true
            } else {
                isDecisionSource = false
            }
            apply(view, decisionSource: isDecisionSource)
        } catch is CancellationError {
            return
        } catch {
            guard generation == readGeneration else {
                return
            }
            readError = conductorErrorMessage(for: error)
            publishError()
        }
    }

    public func send(_ text: String? = nil) async {
        guard state.canSend else {
            return
        }
        let outgoing = text ?? state.composerText
        guard !outgoing.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let baseline = state.messages.filter(\.isUser).count
        actionError = nil
        readError = nil
        publishError()
        state.composerText = ""
        state.pendingText = outgoing
        state.isSending = true
        pendingBaselineUserCount = baseline

        var sessionId = state.sessionId
        if sessionId == nil {
            guard case .decision(let decisionId) = source else {
                finishSendWithoutRequest(outgoing)
                return
            }
            do {
                let entry = try await client.openDecisionChat(id: decisionId)
                state.sessionId = entry.id
                state.turnCount = entry.turns
                if entry.turns > 0 {
                    firstSendSucceeded = true
                }
                sessionId = entry.id
            } catch is CancellationError {
                finishSendWithoutRequest(outgoing)
                return
            } catch {
                finishSendWithoutRequest(outgoing, error: error)
                if Self.hasCode(error, "decision_answered") {
                    state.isDecisionAnswered = true
                }
                return
            }
        }

        guard let sessionId else {
            finishSendWithoutRequest(outgoing)
            return
        }

        var sendId: UUID?
        if case .decision = source, state.turnCount == 0, !firstSendSucceeded {
            if let existingId = pendingSendId, pendingSendText == outgoing {
                sendId = existingId
            } else {
                let newId = UUID()
                pendingSendId = newId
                pendingSendText = outgoing
                sendId = newId
            }
        }

        do {
            let outcome = try await client.sendConductorMessage(
                sessionId: sessionId,
                message: outgoing,
                sendId: sendId
            )
            // Drop any read that started before this reply, so a stale snapshot
            // cannot overwrite the polling flag or the queue.
            readGeneration &+= 1
            state.isLoading = false
            state.hasLoaded = true
            state.isSending = false
            firstSendSucceeded = true
            pendingSendId = nil
            pendingSendText = nil
            switch outcome {
            case .started:
                state.isPolling = true
            case .queued(let messages):
                state.pendingText = nil
                state.queuedMessages = messages
                state.isPolling = true
            }
        } catch is CancellationError {
            finishSendWithoutRequest(outgoing)
        } catch {
            finishSendWithoutRequest(outgoing, error: error)
            if Self.hasCode(error, "decision_answered") {
                state.isDecisionAnswered = true
            }
            if Self.hasCode(error, "session_closed") {
                state.isReadOnly = true
                state.isPolling = false
                if case .decision = source {
                    state.canContinue = true
                }
            }
        }
    }

    public func stop() async {
        guard let sessionId = state.sessionId else {
            return
        }
        actionError = nil
        readError = nil
        publishError()
        do {
            try await client.stopConductorTurn(sessionId: sessionId)
        } catch is CancellationError {
            return
        } catch {
            if !Self.hasCode(error, "no_turn_in_progress") {
                actionError = conductorErrorMessage(for: error)
                publishError()
                return
            }
        }
        await load()
    }

    public func continueChat() async {
        guard case .decision(let id) = source, state.canContinue else {
            return
        }
        actionError = nil
        readError = nil
        publishError()
        do {
            _ = try await client.continueDecisionChat(id: id)
        } catch is CancellationError {
            return
        } catch {
            actionError = conductorErrorMessage(for: error)
            publishError()
            return
        }
        await load()
    }

    private func apply(_ view: ConductorSessionView, decisionSource: Bool) {
        state.sessionId = view.id
        state.status = view.session.status
        state.turnCount = view.session.turns
        state.messages = view.messages
        state.queuedMessages = view.queuedMessages
        state.turnInProgress = view.turnInProgress
        let isOpen = view.session.status == "open"
        state.isReadOnly = !isOpen
        state.canContinue = decisionSource && !isOpen
        state.isPolling = isOpen && (view.turnInProgress || !view.queuedMessages.isEmpty)
        if state.pendingText != nil {
            let userCount = view.messages.filter(\.isUser).count
            if userCount > pendingBaselineUserCount {
                state.pendingText = nil
            }
        }
        readError = nil
        publishError()
        state.isLoading = false
        state.hasLoaded = true
        state.lastReadAt = now()
    }

    private func clearForEmptyDecisionChat() {
        state.sessionId = nil
        state.status = nil
        state.messages = []
        state.queuedMessages = []
        state.turnInProgress = false
        state.turnCount = 0
        state.isReadOnly = false
        state.canContinue = false
        state.isPolling = false
        readError = nil
        publishError()
        state.isLoading = false
        state.hasLoaded = true
        state.lastReadAt = now()
    }

    private func finishSendWithoutRequest(_ outgoing: String, error: Error? = nil) {
        state.isSending = false
        state.pendingText = nil
        if state.composerText.isEmpty {
            state.composerText = outgoing
        }
        if let error {
            actionError = conductorErrorMessage(for: error)
            publishError()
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
}
