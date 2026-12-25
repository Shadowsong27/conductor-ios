import Foundation

@MainActor
public final class RunsCore {
    public struct State: Equatable, Sendable {
        public var credentials: ServerCredentials?
        public var needsYou: [RunRow]
        public var running: [RunRow]
        public var recent: [RunRow]
        public var paused: Bool
        public var pausedReason: String?
        public var serviceHealth: [ServiceHealthEntry]
        public var serviceHealthLoaded: Bool
        public var error: String?
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var actionMessage: String?
        public var actionIsError: Bool
        public var actionInFlight: Set<String>
        public var credentialsRevision: Int

        public init(
            credentials: ServerCredentials? = nil,
            needsYou: [RunRow] = [],
            running: [RunRow] = [],
            recent: [RunRow] = [],
            paused: Bool = false,
            pausedReason: String? = nil,
            serviceHealth: [ServiceHealthEntry] = [],
            serviceHealthLoaded: Bool = false,
            error: String? = nil,
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            actionMessage: String? = nil,
            actionIsError: Bool = false,
            actionInFlight: Set<String> = [],
            credentialsRevision: Int = 0
        ) {
            self.credentials = credentials
            self.needsYou = needsYou
            self.running = running
            self.recent = recent
            self.paused = paused
            self.pausedReason = pausedReason
            self.serviceHealth = serviceHealth
            self.serviceHealthLoaded = serviceHealthLoaded
            self.error = error
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.actionMessage = actionMessage
            self.actionIsError = actionIsError
            self.actionInFlight = actionInFlight
            self.credentialsRevision = credentialsRevision
        }
    }

    private enum FetchResult<Value: Sendable>: Sendable {
        case success(Value)
        case failure(String)
        case cancelled
    }

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
            }
        }
    }

    public var onChange: ((State) -> Void)?

    public let store: CredentialStore
    public let transport: HTTPTransport

    private let window: @MainActor () -> RunsWindow
    private let limit: Int
    private var refreshGeneration = 0

    public init(
        store: CredentialStore,
        transport: HTTPTransport,
        window: @escaping @MainActor () -> RunsWindow = { .day },
        limit: Int = 100
    ) {
        self.store = store
        self.transport = transport
        self.window = window
        self.limit = limit
        var initial = State()
        do {
            initial.credentials = try store.load()
        } catch {
            initial.credentials = nil
            initial.error = AppSessionCore.loadErrorMessage(for: error)
        }
        self.state = initial
    }

    public func reload() async {
        state.actionMessage = nil
        state.actionIsError = false

        let loadedCredentials: ServerCredentials?
        do {
            loadedCredentials = try store.load()
        } catch {
            refreshGeneration &+= 1
            state.isLoading = false
            state.hasLoaded = true
            state.error = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        if loadedCredentials != state.credentials {
            refreshGeneration &+= 1
            clearRuns()
            state.credentials = loadedCredentials
            state.credentialsRevision &+= 1
            state.error = nil
            state.actionInFlight = []
        }

        guard let usedCredentials = loadedCredentials else {
            refreshGeneration &+= 1
            clearRuns()
            state.credentials = nil
            state.error = nil
            state.isLoading = false
            state.hasLoaded = true
            state.actionInFlight = []
            return
        }

        refreshGeneration &+= 1
        let generation = refreshGeneration
        state.isLoading = true

        let client = ConductorAPIClient(
            baseURL: usedCredentials.serverURL,
            token: usedCredentials.token,
            transport: transport
        )
        let selectedWindow = window()
        async let runsTask = Self.fetchRuns(client, window: selectedWindow, limit: limit)
        async let stateTask = Self.fetchState(client)
        let (runsResult, stateResult) = await (runsTask, stateTask)

        let currentCredentials: ServerCredentials?
        do {
            currentCredentials = try store.load()
        } catch {
            guard refreshGeneration == generation else {
                return
            }
            state.isLoading = false
            state.hasLoaded = true
            state.error = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        guard currentCredentials == usedCredentials,
              state.credentials == usedCredentials,
              refreshGeneration == generation
        else {
            if refreshGeneration == generation, currentCredentials != usedCredentials {
                refreshGeneration &+= 1
                clearRuns()
                state.credentials = currentCredentials
                state.credentialsRevision &+= 1
                state.error = nil
                state.isLoading = false
                state.hasLoaded = true
                state.actionInFlight = []
            }
            return
        }

        if case .cancelled = runsResult {
            state.isLoading = false
            return
        }
        if case .cancelled = stateResult {
            state.isLoading = false
            return
        }

        var failureMessage: String?
        switch runsResult {
        case .success(let document):
            apply(runs: document.runs)
        case .failure(let message):
            failureMessage = message
        case .cancelled:
            break
        }
        switch stateResult {
        case .success(let summary):
            state.paused = summary.paused
            state.pausedReason = summary.pausedReason
            state.serviceHealth = summary.serviceHealth
            state.serviceHealthLoaded = true
        case .failure(let message):
            if failureMessage == nil {
                failureMessage = message
            }
        case .cancelled:
            break
        }

        state.error = failureMessage
        state.isLoading = false
        state.hasLoaded = true
    }

    @discardableResult
    public func stop(identifier: String) async -> String? {
        await performAction(
            identifier: identifier,
            successText: "Stopped \(identifier). The item is held in the Inbox."
        ) { client in
            _ = try await client.stopRun(identifier: identifier)
        }
    }

    @discardableResult
    public func handOver(identifier: String) async -> String? {
        await performAction(
            identifier: identifier,
            successText: "Handed \(identifier) over. It restarts on another host."
        ) { client in
            _ = try await client.handOverRun(identifier: identifier)
        }
    }

    public func credentialsChanged() {
        let loaded: ServerCredentials?
        do {
            loaded = try store.load()
        } catch {
            loaded = nil
        }
        guard loaded != state.credentials else {
            return
        }
        refreshGeneration &+= 1
        clearRuns()
        state.credentials = loaded
        state.credentialsRevision &+= 1
        state.error = nil
        state.actionMessage = nil
        state.actionIsError = false
        state.actionInFlight = []
        state.isLoading = false
        state.hasLoaded = false
    }

    private func performAction(
        identifier: String,
        successText: String,
        operation: @MainActor (ConductorAPIClient) async throws -> Void
    ) async -> String? {
        guard !state.actionInFlight.contains(identifier) else {
            return nil
        }
        state.actionInFlight.insert(identifier)
        defer {
            state.actionInFlight.remove(identifier)
        }

        let credentials: ServerCredentials?
        do {
            credentials = try store.load()
        } catch {
            return setActionMessage(AppSessionCore.loadErrorMessage(for: error), isError: true)
        }
        guard let credentials else {
            return setActionMessage("Connect to a server first.", isError: true)
        }

        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        do {
            try await operation(client)
            await reload()
            return setActionMessage(successText, isError: false)
        } catch is CancellationError {
            return nil
        } catch let error as ConductorAPIError {
            if case .server(let status, _, let message) = error {
                if status == 404 {
                    let text = "\(identifier) has no live run any more."
                    await reload()
                    return setActionMessage(text, isError: true)
                }
                if status == 409 {
                    let text = message ?? AppSessionCore.message(for: error)
                    return setActionMessage(text, isError: true)
                }
            }
            return setActionMessage(AppSessionCore.message(for: error), isError: true)
        } catch {
            return setActionMessage(AppSessionCore.message(for: error), isError: true)
        }
    }

    @discardableResult
    private func setActionMessage(_ text: String, isError: Bool) -> String {
        state.actionMessage = text
        state.actionIsError = isError
        return text
    }

    private func clearRuns() {
        state.needsYou = []
        state.running = []
        state.recent = []
        state.paused = false
        state.pausedReason = nil
        state.serviceHealth = []
        state.serviceHealthLoaded = false
    }

    private func apply(runs: [RunRow]) {
        let sections = Self.sections(for: runs)
        state.needsYou = sections.needsYou
        state.running = sections.running
        state.recent = sections.recent
    }

    private static func sections(
        for runs: [RunRow]
    ) -> (needsYou: [RunRow], running: [RunRow], recent: [RunRow]) {
        var needsYou: [RunRow] = []
        var running: [RunRow] = []
        var recent: [RunRow] = []
        for run in runs {
            if run.isNeedsYou {
                needsYou.append(run)
            } else if run.running {
                running.append(run)
            } else {
                recent.append(run)
            }
        }
        needsYou.sort { lhs, rhs in
            let left = lhs.startedAt ?? .distantFuture
            let right = rhs.startedAt ?? .distantFuture
            if left != right {
                return left < right
            }
            return lhs.issueIdentifier < rhs.issueIdentifier
        }
        running.sort { lhs, rhs in
            let left = lhs.startedAt ?? .distantPast
            let right = rhs.startedAt ?? .distantPast
            if left != right {
                return left > right
            }
            return lhs.issueIdentifier < rhs.issueIdentifier
        }
        recent.sort { lhs, rhs in
            let left = lhs.finishedAt ?? .distantPast
            let right = rhs.finishedAt ?? .distantPast
            if left != right {
                return left > right
            }
            return lhs.issueIdentifier < rhs.issueIdentifier
        }
        return (needsYou, running, recent)
    }

    private nonisolated static func fetchRuns(
        _ client: ConductorAPIClient,
        window: RunsWindow,
        limit: Int
    ) async -> FetchResult<RunsDocument> {
        do {
            return .success(try await client.runs(window: window, limit: limit))
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failure(AppSessionCore.message(for: error))
        }
    }

    private nonisolated static func fetchState(
        _ client: ConductorAPIClient
    ) async -> FetchResult<DaemonStateSummary> {
        do {
            return .success(try await client.daemonState())
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failure(AppSessionCore.message(for: error))
        }
    }
}
