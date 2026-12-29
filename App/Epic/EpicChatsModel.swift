import Foundation
import Combine
import ConductorCore

@MainActor
final class EpicChatsModel: ObservableObject {
    @Published private(set) var epics: EpicChatsListCore.State
    @Published private(set) var chats: ConductorChatsCore.State
    @Published private(set) var loadCount = 0

    private let epicsCore: EpicChatsListCore
    private let chatsCore: ConductorChatsCore

    init(
        credentials: ServerCredentials,
        transport: HTTPTransport
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let epicsCore = EpicChatsListCore(client: client)
        let chatsCore = ConductorChatsCore(client: client)
        self.epicsCore = epicsCore
        self.chatsCore = chatsCore
        self.epics = epicsCore.state
        self.chats = chatsCore.state
        epicsCore.onChange = { [weak self] state in
            self?.epics = state
        }
        chatsCore.onChange = { [weak self] state in
            self?.chats = state
        }
    }

    func load() async {
        async let epicsLoad: Void = epicsCore.load()
        async let chatsLoad: Void = chatsCore.load()
        _ = await (epicsLoad, chatsLoad)
        epics = epicsCore.state
        chats = chatsCore.state
        loadCount += 1
    }

    func loadReplyTime(for epicId: String) async {
        await epicsCore.loadReplyTime(for: epicId)
        epics = epicsCore.state
    }

    func startNewMainChat() async -> String? {
        await chatsCore.startNewMainChat()
    }

    var needsCloseConfirm: Bool {
        chats.needsCloseConfirm
    }
}
