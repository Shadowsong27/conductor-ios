import Foundation
import Combine
import ConductorCore

@MainActor
final class ChatThreadModel: ObservableObject {
    @Published private(set) var state: ChatThreadCore.State

    private let core: ChatThreadCore

    init(
        source: ChatThreadCore.Source,
        credentials: ServerCredentials,
        transport: HTTPTransport = URLSessionTransport()
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let core = ChatThreadCore(source: source, client: client)
        self.core = core
        self.state = core.state
        core.onChange = { [weak self] state in
            self?.state = state
        }
    }

    func activate() async {
        await core.activate()
    }

    func deactivate() {
        core.deactivate()
    }

    func wake() async {
        await core.wake()
    }

    func setComposerText(_ text: String) {
        core.setComposerText(text)
    }

    func send() async {
        await core.send()
    }

    func stop() async {
        await core.stop()
    }

    func continueChat() async {
        await core.continueChat()
    }
}
