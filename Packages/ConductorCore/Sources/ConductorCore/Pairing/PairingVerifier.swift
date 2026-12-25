import Foundation

public struct PairingVerifier: Sendable {
    public enum Outcome: Sendable, Equatable {
        case connected(summary: MobileSummary, credentials: ServerCredentials)
        case tokenRejected
    }

    private let transport: HTTPTransport
    private let store: CredentialStore

    public init(transport: HTTPTransport, store: CredentialStore) {
        self.transport = transport
        self.store = store
    }

    public func verify(serverText: String, token: String) async throws -> Outcome {
        let serverURL = try ServerURL(serverText)
        let providedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)

        let resolvedToken: String
        if providedToken.isEmpty {
            if let stored = try store.load(), stored.serverURL == serverURL {
                resolvedToken = stored.token
            } else {
                resolvedToken = ""
            }
        } else {
            resolvedToken = providedToken
        }

        try Task.checkCancellation()
        let client = ConductorAPIClient(
            baseURL: serverURL,
            token: resolvedToken,
            transport: transport
        )
        let status = try await client.authStatus()
        try Task.checkCancellation()
        if status.authRequired && !status.authenticated {
            return .tokenRejected
        }
        let summary = try await client.mobileSummary()
        try Task.checkCancellation()
        let credentials = ServerCredentials(serverURL: serverURL, token: resolvedToken)
        try store.save(credentials)
        return .connected(summary: summary, credentials: credentials)
    }
}
