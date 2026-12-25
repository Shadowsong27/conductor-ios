import Foundation
import Combine
import ConductorCore

@MainActor
final class AppSession: ObservableObject {
    @Published private(set) var credentials: ServerCredentials? = nil
    @Published private(set) var summary: MobileSummary? = nil
    @Published private(set) var refreshError: String? = nil
    @Published private(set) var isRefreshing = false

    let transport: HTTPTransport
    let store: CredentialStore

    private var loadFailed = false
    private var refreshGeneration = 0

    var isPaired: Bool {
        credentials != nil
    }

    var hasStoredToken: Bool {
        guard let credentials else {
            return false
        }
        return !credentials.token.isEmpty
    }

    init(
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport()
    ) {
        self.store = store
        self.transport = transport
        do {
            credentials = try store.load()
            loadFailed = false
        } catch {
            credentials = nil
            loadFailed = true
            refreshError = Self.loadErrorMessage(for: error)
        }
    }

    func refreshSummary() async {
        guard !isRefreshing else {
            return
        }
        if loadFailed {
            do {
                credentials = try store.load()
                loadFailed = false
                refreshError = nil
            } catch {
                credentials = nil
                refreshError = Self.loadErrorMessage(for: error)
                return
            }
        }
        guard let usedCredentials = credentials else {
            summary = nil
            refreshError = nil
            return
        }
        isRefreshing = true
        refreshGeneration &+= 1
        let generation = refreshGeneration
        defer {
            if refreshGeneration == generation {
                isRefreshing = false
            }
        }
        let client = ConductorAPIClient(
            baseURL: usedCredentials.serverURL,
            token: usedCredentials.token,
            transport: transport
        )
        do {
            let newSummary = try await client.mobileSummary()
            guard refreshGeneration == generation, self.credentials == usedCredentials else {
                return
            }
            summary = newSummary
            refreshError = nil
        } catch is CancellationError {
            // Keep the last counts and the current error line.
        } catch {
            guard refreshGeneration == generation, self.credentials == usedCredentials else {
                return
            }
            refreshError = Self.message(for: error)
        }
    }

    func pair(serverText: String, token: String) async throws -> PairingVerifier.Outcome {
        let verifier = PairingVerifier(transport: transport, store: store)
        let outcome = try await verifier.verify(serverText: serverText, token: token)
        if case .connected(let summary, let credentials) = outcome {
            refreshGeneration &+= 1
            isRefreshing = false
            loadFailed = false
            self.credentials = credentials
            self.summary = summary
            self.refreshError = nil
        }
        return outcome
    }

    func forgetServer() throws {
        try store.clear()
        refreshGeneration &+= 1
        isRefreshing = false
        loadFailed = false
        credentials = nil
        summary = nil
        refreshError = nil
    }

    static func loadErrorMessage(for error: Error) -> String {
        "Could not read the stored credentials. \(error.localizedDescription)"
    }

    static func message(for error: Error) -> String {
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
