import Foundation
import Combine
import ConductorCore

@MainActor
final class AppSession: ObservableObject {
    @Published private(set) var credentials: ServerCredentials? = nil
    @Published private(set) var summary: MobileSummary? = nil
    @Published private(set) var refreshError: String? = nil
    @Published private(set) var isRefreshing = false

    private let core: AppSessionCore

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
        let core = AppSessionCore(store: store, transport: transport)
        self.core = core
        apply(core.state)
        core.onChange = { [weak self] state in
            self?.apply(state)
        }
    }

    func refreshSummary() async {
        await core.refreshSummary()
    }

    func pair(serverText: String, token: String) async throws -> PairingVerifier.Outcome {
        try await core.pair(serverText: serverText, token: token)
    }

    func forgetServer() throws {
        try core.forgetServer()
    }

    static func loadErrorMessage(for error: Error) -> String {
        AppSessionCore.loadErrorMessage(for: error)
    }

    static func message(for error: Error) -> String {
        AppSessionCore.message(for: error)
    }

    private func apply(_ state: AppSessionCore.State) {
        credentials = state.credentials
        summary = state.summary
        refreshError = state.refreshError
        isRefreshing = state.isRefreshing
    }
}
