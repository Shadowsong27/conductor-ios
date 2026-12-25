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
        } catch {
            credentials = nil
            refreshError = "Could not read the stored credentials. \(error.localizedDescription)"
        }
    }

    func refreshSummary() async {
        guard !isRefreshing else {
            return
        }
        guard let credentials else {
            summary = nil
            refreshError = nil
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        do {
            let newSummary = try await client.mobileSummary()
            summary = newSummary
            refreshError = nil
        } catch is CancellationError {
            // Keep the last counts and the current error line.
        } catch {
            refreshError = Self.message(for: error)
        }
    }

    func pair(serverText: String, token: String) async throws -> PairingVerifier.Outcome {
        let verifier = PairingVerifier(transport: transport, store: store)
        let outcome = try await verifier.verify(serverText: serverText, token: token)
        if case .connected(let summary, let credentials) = outcome {
            self.credentials = credentials
            self.summary = summary
            self.refreshError = nil
        }
        return outcome
    }

    func forgetServer() throws {
        try store.clear()
        credentials = nil
        summary = nil
        refreshError = nil
        isRefreshing = false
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
