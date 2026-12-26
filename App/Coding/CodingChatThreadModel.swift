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
    private var hasMarked = false
    private var lastMarkedTurnAt: Date?

    init(
        chatId: String,
        credentials: ServerCredentials,
        transport: HTTPTransport = URLSessionTransport(),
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

    func selectModel(_ model: String) {
        core.selectModel(model)
    }

    func selectEffort(_ effort: String) {
        core.selectEffort(effort)
    }

    func selectMode(_ mode: CodingMode) {
        core.selectMode(mode)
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
        enforceBuildAllowed(newState)
    }

    private func enforceBuildAllowed(_ newState: CodingChatThreadCore.State) {
        guard let chat = newState.chat, !chat.buildAllowed else {
            return
        }
        if newState.turnOptions.mode != .plan {
            core.selectMode(.plan)
        }
    }

    private func markSeenIfNeeded() {
        guard isActive, let chat = state.chat else {
            return
        }
        let turnAt = chat.lastTurnAt
        if !hasMarked || turnAt != lastMarkedTurnAt {
            hasMarked = true
            lastMarkedTurnAt = turnAt
            onMarkSeen?(chat.id, turnAt)
        }
    }
}
