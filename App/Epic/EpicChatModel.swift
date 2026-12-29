import Foundation
import Combine
import ConductorCore

struct EpicChatRoute: Identifiable, Hashable {
    let id: String
    let key: String
    let title: String
    let mode: EpicMode

    var displayKey: String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? title : trimmed
    }
}

@MainActor
final class EpicChatModel: ObservableObject {
    @Published private(set) var chat: EpicChatCore.State
    @Published private(set) var brief: EpicBriefCore.State
    @Published private(set) var isModeRequesting = false
    @Published private(set) var promotingIds: Set<String> = []

    let route: EpicChatRoute

    private let chatCore: EpicChatCore
    private let briefCore: EpicBriefCore
    private let poller: ForegroundPoller
    private var tracksActionIds = false
    private var lastActionIds: [String] = []
    private var isOnScreen = false

    init(
        route: EpicChatRoute,
        credentials: ServerCredentials,
        transport: HTTPTransport
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let chatCore = EpicChatCore(epicId: route.id, client: client)
        let briefCore = EpicBriefCore(epicId: route.id, client: client)
        self.route = route
        self.chatCore = chatCore
        self.briefCore = briefCore
        self.chat = chatCore.state
        self.brief = briefCore.state
        self.poller = chatCore.makeActionPoller(
            isLowPower: { ProcessInfo.processInfo.isLowPowerModeEnabled }
        )
        chatCore.onChange = { [weak self] state in
            self?.applyChat(state)
        }
        briefCore.onChange = { [weak self] state in
            self?.brief = state
        }
        briefCore.onActionsChanged = { [weak self] in
            guard let self else {
                return
            }
            Task { @MainActor in
                await self.chatCore.refreshActions()
            }
        }
    }

    private func applyChat(_ state: EpicChatCore.State) {
        chat = state
        guard tracksActionIds else {
            return
        }
        let ids = state.actions.map(\.id)
        guard ids != lastActionIds else {
            return
        }
        lastActionIds = ids
        Task { @MainActor in
            await self.briefCore.loadDecisions()
        }
    }

    func activate() async {
        isOnScreen = true
        await chatCore.activate()
        await briefCore.loadDecisions()
        lastActionIds = chatCore.state.actions.map(\.id)
        tracksActionIds = true
        chat = chatCore.state
        brief = briefCore.state
        guard isOnScreen else {
            return
        }
        poller.setVisible(true)
        poller.setActive(true)
    }

    func deactivate() {
        isOnScreen = false
        poller.setVisible(false)
        poller.setActive(false)
        chatCore.deactivate()
    }

    func wake() async {
        isOnScreen = true
        await chatCore.wake()
        await chatCore.loadPolicy()
        chat = chatCore.state
        guard isOnScreen else {
            return
        }
        poller.setVisible(true)
        poller.setActive(true)
    }

    func loadPolicyForBrief() async {
        await chatCore.loadPolicy()
        await briefCore.loadPolicy()
        chat = chatCore.state
        brief = briefCore.state
    }

    func loadDecisions() async {
        await briefCore.loadDecisions()
        brief = briefCore.state
    }

    func clearActionError() {
        briefCore.clearActionError()
    }

    func setComposerText(_ text: String) {
        chatCore.setComposerText(text)
    }

    func stageDraft(_ text: String) {
        chatCore.stageDraft(text)
    }

    func send() async {
        await chatCore.send()
        briefCore.clearActionError()
    }

    func stop() async {
        await chatCore.stop()
    }

    func removeQueued(id: String) async {
        await chatCore.removeQueued(id: id)
    }

    func compact() async {
        await chatCore.compact()
    }

    func startNewChat() async {
        await chatCore.startNewChat()
    }

    func openSession(id: String) async {
        await chatCore.openSession(id: id)
    }

    func openActive() async {
        await chatCore.openActive()
    }

    func selectHarness(_ harness: CodingHarness) {
        chatCore.selectHarness(harness)
    }

    func selectModel(_ model: String) {
        chatCore.selectModel(model)
    }

    func selectEffort(_ effort: String) {
        chatCore.selectEffort(effort)
    }

    func requestMode(_ mode: EpicMode) async {
        guard !isModeRequesting else {
            return
        }
        isModeRequesting = true
        defer { isModeRequesting = false }
        if mode == .autopilot && !(chatCore.state.policy?.hasNorthStarBrief ?? false) {
            await chatCore.loadPolicy()
        }
        await chatCore.requestMode(mode)
        chat = chatCore.state
    }

    func confirmMode() async {
        guard !isModeRequesting else {
            return
        }
        isModeRequesting = true
        defer { isModeRequesting = false }
        await chatCore.confirmMode()
        chat = chatCore.state
    }

    func cancelMode() {
        chatCore.cancelMode()
    }

    func override(id: String, reason: String) async {
        briefCore.clearActionError()
        await briefCore.override(id: id, reason: reason)
        brief = briefCore.state
    }

    func promote(id: String) async {
        guard !promotingIds.contains(id) else {
            return
        }
        promotingIds.insert(id)
        defer { promotingIds.remove(id) }
        briefCore.clearActionError()
        await briefCore.promote(id: id)
        brief = briefCore.state
    }

    func promote(id: String, text: String) async {
        guard !promotingIds.contains(id) else {
            return
        }
        promotingIds.insert(id)
        defer { promotingIds.remove(id) }
        briefCore.clearActionError()
        await briefCore.promote(id: id, text: text)
        brief = briefCore.state
    }
}
