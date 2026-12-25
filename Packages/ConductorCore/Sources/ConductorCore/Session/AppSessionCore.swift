import Foundation

@MainActor
public final class AppSessionCore {
    public struct State: Equatable, Sendable {
        public var credentials: ServerCredentials?
        public var summary: MobileSummary?
        public var refreshError: String?
        public var isRefreshing: Bool

        public init(
            credentials: ServerCredentials? = nil,
            summary: MobileSummary? = nil,
            refreshError: String? = nil,
            isRefreshing: Bool = false
        ) {
            self.credentials = credentials
            self.summary = summary
            self.refreshError = refreshError
            self.isRefreshing = isRefreshing
        }

        public var isPaired: Bool {
            credentials != nil
        }

        public var hasStoredToken: Bool {
            guard let credentials else {
                return false
            }
            return !credentials.token.isEmpty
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

    public let transport: HTTPTransport
    public let store: CredentialStore

    private var loadFailed = false
    private var refreshGeneration = 0

    public init(store: CredentialStore, transport: HTTPTransport) {
        self.store = store
        self.transport = transport
        var initial = State()
        do {
            initial.credentials = try store.load()
        } catch {
            initial.credentials = nil
            initial.refreshError = Self.loadErrorMessage(for: error)
            loadFailed = true
        }
        self.state = initial
    }

    public func refreshSummary() async {
        guard !state.isRefreshing else {
            return
        }
        if loadFailed {
            do {
                state.credentials = try store.load()
                loadFailed = false
                state.refreshError = nil
            } catch {
                state.credentials = nil
                state.refreshError = Self.loadErrorMessage(for: error)
                return
            }
        }
        guard let usedCredentials = state.credentials else {
            state.summary = nil
            state.refreshError = nil
            return
        }
        state.isRefreshing = true
        refreshGeneration &+= 1
        let generation = refreshGeneration
        defer {
            if refreshGeneration == generation {
                state.isRefreshing = false
            }
        }
        let client = ConductorAPIClient(
            baseURL: usedCredentials.serverURL,
            token: usedCredentials.token,
            transport: transport
        )
        do {
            let newSummary = try await client.mobileSummary()
            guard refreshGeneration == generation, state.credentials == usedCredentials else {
                return
            }
            state.summary = newSummary
            state.refreshError = nil
        } catch is CancellationError {
            // Keep the last counts and the current error line.
        } catch {
            guard refreshGeneration == generation, state.credentials == usedCredentials else {
                return
            }
            state.refreshError = Self.message(for: error)
        }
    }

    public func pair(serverText: String, token: String) async throws -> PairingVerifier.Outcome {
        let verifier = PairingVerifier(transport: transport, store: store)
        let outcome = try await verifier.verify(serverText: serverText, token: token)
        if case .connected(let summary, let credentials) = outcome {
            refreshGeneration &+= 1
            loadFailed = false
            state = State(
                credentials: credentials,
                summary: summary,
                refreshError: nil,
                isRefreshing: false
            )
        }
        return outcome
    }

    public func forgetServer() throws {
        try store.clear()
        refreshGeneration &+= 1
        loadFailed = false
        state = State()
    }

    public nonisolated static func loadErrorMessage(for error: Error) -> String {
        "Could not read the stored credentials. \(error.localizedDescription)"
    }

    public nonisolated static func message(for error: Error) -> String {
        if let apiError = error as? ConductorAPIError {
            switch apiError {
            case .unauthorized:
                return "Token rejected. Check the token. After several failures the server blocks attempts for a while."
            case .rateLimited(let retryAfter):
                if let retryAfter {
                    let seconds = max(1, Int(retryAfter.rounded(.up)))
                    return "The server is rate limiting attempts. Try again in \(seconds) seconds."
                }
                return "The server is rate limiting attempts. Try again shortly."
            case .server(let status, let code, let message):
                let detail = message ?? code
                if let detail, !detail.isEmpty {
                    return "Server error \(status): \(detail)."
                }
                return "Server error \(status)."
            case .unexpectedResponse, .decoding:
                return "This address did not answer like a Conductor server."
            case .transport:
                return "Cannot reach this server. Check the address and your connection."
            }
        }
        if let urlError = error as? ServerURLError {
            switch urlError {
            case .invalidURL:
                return "Enter an https:// address."
            }
        }
        return error.localizedDescription
    }
}
