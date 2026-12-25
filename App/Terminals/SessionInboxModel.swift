import Foundation
import Combine
import ConductorCore

@MainActor
final class SessionInboxModel: ObservableObject {
    @Published private(set) var sessions: [InboxSession] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var error: String? = nil
    @Published private(set) var stopError: String? = nil

    private let core: SessionInboxCore

    init(
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport()
    ) {
        let core = SessionInboxCore(store: store, transport: transport)
        self.core = core
        apply(core.state)
        core.onChange = { [weak self] state in
            self?.apply(state)
        }
    }

    func load() async {
        await core.load()
    }

    func poll() async {
        await core.poll()
    }

    func stop(id: String) async {
        await core.stop(id: id)
    }

    func reportStopError(_ message: String) {
        core.reportStopError(message)
    }

    func dismissStopError() {
        core.dismissStopError()
    }

    func create(
        preset: TerminalPreset,
        label: String,
        cwd: String
    ) async throws -> TerminalRecord {
        try await core.create(preset: preset, label: label, cwd: cwd)
    }

    private func apply(_ state: SessionInboxCore.State) {
        sessions = state.sessions
        isLoading = state.isLoading
        hasLoaded = state.hasLoaded
        error = state.error
        stopError = state.stopError
    }
}
