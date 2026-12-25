import Foundation
import Combine
import ConductorCore

@MainActor
final class ConductorChatsModel: ObservableObject {
    @Published private(set) var state: ConductorChatsCore.State

    private let core: ConductorChatsCore

    init(
        credentials: ServerCredentials,
        transport: HTTPTransport = URLSessionTransport()
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let core = ConductorChatsCore(client: client)
        self.core = core
        self.state = core.state
        core.onChange = { [weak self] state in
            self?.state = state
        }
    }

    func load() async {
        await core.load()
    }

    func startNewMainChat() async -> String? {
        await core.startNewMainChat()
    }
}
