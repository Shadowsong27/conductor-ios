import Foundation
import Combine
import ConductorCore

@MainActor
final class CodingChatThreadModel: ObservableObject {
    @Published private(set) var state: CodingChatThreadCore.State
    @Published private(set) var isOpeningTerminal = false
    var onMarkSeen: (@MainActor (String, Date?) -> Void)?

    private let core: CodingChatThreadCore
    private let chatId: String
    private var isActive = false
    private var seenMarker = SeenMarker()

    init(
        chatId: String,
        credentials: ServerCredentials,
        transport: HTTPTransport,
        onMarkSeen: (@MainActor (String, Date?) -> Void)? = nil
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let core = CodingChatThreadCore(chatId: chatId, client: client)
        self.core = core
        self.chatId = chatId
        self.onMarkSeen = onMarkSeen
        self.state = core.state
        core.onChange = { [weak self] newState in
            self?.apply(newState)
        }
    }

    func activate() async {
        isActive = true
        await core.activate()
        markSeenIfNeeded()
    }

    func deactivate() {
        isActive = false
        core.deactivate()
    }

    func wake() async {
        isActive = true
        await core.wake()
        markSeenIfNeeded()
    }

    func reload() async {
        isActive = true
        await core.load()
        markSeenIfNeeded()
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

    func removeQueued(id: String) async {
        await core.removeQueued(id: id)
    }

    func editQueued(id: String) async -> Bool {
        await core.editQueued(id: id)
    }

    func compact() async {
        await core.compact()
    }

    func selectModel(_ model: String) {
        core.selectModel(model)
    }

    func selectEffort(_ effort: String) {
        core.selectEffort(effort)
    }

    func openTerminal() async {
        guard !isOpeningTerminal else {
            return
        }
        isOpeningTerminal = true
        defer { isOpeningTerminal = false }
        await core.openTerminal()
    }

    func clearOpenedTerminal() {
        core.clearOpenedTerminal()
    }

    private func apply(_ newState: CodingChatThreadCore.State) {
        state = newState
        markSeenIfNeeded()
    }

    private func markSeenIfNeeded() {
        guard let chat = state.chat,
              let mark = seenMarker.nextMark(
                  isActive: isActive,
                  chatId: chat.id,
                  lastTurnAt: chat.lastTurnAt
              )
        else {
            return
        }
        onMarkSeen?(mark.id, mark.lastTurnAt)
    }
}
