import Foundation

public enum SessionInboxError: Error, LocalizedError, Equatable, Sendable {
    case invalidLabel
    case invalidCwd
    case notConnected

    public var errorDescription: String? {
        switch self {
        case .invalidLabel:
            return "Use at most 64 characters: letters, digits, space or . _ : / @ + -."
        case .invalidCwd:
            return "Enter a folder that starts with /."
        case .notConnected:
            return "Connect to a server first."
        }
    }
}

@MainActor
public final class SessionInboxCore {
    public struct State: Equatable, Sendable {
        public var credentials: ServerCredentials?
        public var sessions: [InboxSession]
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var error: String?

        public init(
            credentials: ServerCredentials? = nil,
            sessions: [InboxSession] = [],
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            error: String? = nil
        ) {
            self.credentials = credentials
            self.sessions = sessions
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.error = error
        }
    }

    private enum ListResult<Value: Sendable>: Sendable {
        case success(Value)
        case failure(String)
        case cancelled
    }

    private static let allowedLabelCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 . _ : / @ + -"
    )
    private static let maxLabelLength = 64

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

    private var conductorRecords: [TerminalRecord] = []
    private var externalRecords: [ExternalTerminal] = []
    private var refreshGeneration = 0

    public init(store: CredentialStore, transport: HTTPTransport) {
        self.store = store
        self.transport = transport
        var initial = State()
        do {
            initial.credentials = try store.load()
        } catch {
            initial.credentials = nil
            initial.error = AppSessionCore.loadErrorMessage(for: error)
        }
        self.state = initial
    }

    public func load() async {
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
            clearRows()
            state.credentials = loadedCredentials
            state.error = nil
        }

        guard let usedCredentials = loadedCredentials else {
            refreshGeneration &+= 1
            clearRows()
            state.credentials = nil
            state.error = nil
            state.isLoading = false
            state.hasLoaded = true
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
        async let conductorTask = Self.fetchConductor(client)
        async let externalTask = Self.fetchExternal(client)
        let (conductorResult, externalResult) = await (conductorTask, externalTask)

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
              refreshGeneration == generation else {
            if refreshGeneration == generation, currentCredentials != usedCredentials {
                refreshGeneration &+= 1
                clearRows()
                state.credentials = currentCredentials
                state.error = nil
                state.isLoading = false
                state.hasLoaded = true
            }
            return
        }

        var failureMessage: String?
        switch conductorResult {
        case .success(let records):
            conductorRecords = records
        case .failure(let message):
            failureMessage = message
        case .cancelled:
            break
        }
        switch externalResult {
        case .success(let records):
            externalRecords = records
        case .failure(let message):
            if failureMessage == nil {
                failureMessage = message
            }
        case .cancelled:
            break
        }

        state.sessions = SessionInboxSorter.sort(
            conductor: conductorRecords,
            external: externalRecords
        )
        state.error = failureMessage
        state.isLoading = false
        state.hasLoaded = true
    }

    public func stop(id: String) async {
        guard let credentials = try? store.load() else {
            state.error = AppSessionCore.message(for: SessionInboxError.notConnected)
            return
        }
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        do {
            _ = try await client.stopTerminal(id: id)
        } catch is CancellationError {
            return
        } catch {
            if case ConductorAPIError.server(let status, _, _) = error, status == 404 {
                // The session is already gone; reload the lists below.
            } else {
                state.error = AppSessionCore.message(for: error)
                return
            }
        }
        await load()
    }

    public func create(
        preset: TerminalPreset,
        label: String = "",
        cwd: String = ""
    ) async throws -> TerminalRecord {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCwd = cwd.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedLabel.isEmpty, !Self.isValidLabel(trimmedLabel) {
            throw SessionInboxError.invalidLabel
        }
        if !trimmedCwd.isEmpty, !trimmedCwd.hasPrefix("/") {
            throw SessionInboxError.invalidCwd
        }

        guard let credentials = try? store.load() else {
            throw SessionInboxError.notConnected
        }

        let request = TerminalCreateRequest(
            preset: preset,
            cwd: trimmedCwd.isEmpty ? nil : trimmedCwd,
            label: trimmedLabel.isEmpty ? nil : trimmedLabel
        )
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        return try await client.createTerminal(request)
    }

    private func clearRows() {
        conductorRecords = []
        externalRecords = []
        state.sessions = []
    }

    private static func isValidLabel(_ label: String) -> Bool {
        guard label.count <= maxLabelLength else {
            return false
        }
        return label.unicodeScalars.allSatisfy { scalar in
            allowedLabelCharacters.contains(scalar)
        }
    }

    private nonisolated static func fetchConductor(
        _ client: ConductorAPIClient
    ) async -> ListResult<[TerminalRecord]> {
        do {
            return .success(try await client.terminals())
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failure(AppSessionCore.message(for: error))
        }
    }

    private nonisolated static func fetchExternal(
        _ client: ConductorAPIClient
    ) async -> ListResult<[ExternalTerminal]> {
        do {
            return .success(try await client.externalTerminals())
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failure(AppSessionCore.message(for: error))
        }
    }
}
