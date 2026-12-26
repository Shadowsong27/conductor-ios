import Foundation
import Combine
import ConductorCore

@MainActor
final class CodingChatsModel: ObservableObject {
    @Published private(set) var state: CodingChatsCore.State
    var onUnseenCountChange: (@MainActor (Int) -> Void)?

    private let transport: HTTPTransport
    private let interval: @MainActor () -> TimeInterval
    private var credentials: ServerCredentials?
    private var hasCapability = false
    private var sceneActive = false
    private var core: CodingChatsCore?
    private var poller: ForegroundPoller?

    init(
        transport: HTTPTransport = URLSessionTransport(),
        interval: @escaping @MainActor () -> TimeInterval = { 30 }
    ) {
        self.transport = transport
        self.interval = interval
        self.state = CodingChatsCore.State()
    }

    func configure(credentials: ServerCredentials?, capability: Bool) {
        let credentialsChanged = credentials != self.credentials
        self.credentials = credentials
        hasCapability = capability
        if credentialsChanged {
            poller = nil
            if let credentials {
                let client = ConductorAPIClient(
                    baseURL: credentials.serverURL,
                    token: credentials.token,
                    transport: transport
                )
                let core = CodingChatsCore(
                    client: client,
                    preferences: UserDefaults.standard
                )
                self.core = core
                apply(core.state)
                core.onChange = { [weak self] newState in
                    self?.apply(newState)
                }
            } else {
                core = nil
                apply(CodingChatsCore.State())
            }
        }
        updatePoller()
    }

    func setActive(_ active: Bool) {
        sceneActive = active
        poller?.setActive(active)
    }

    func refreshIntervalChanged() {
        guard hasCapability, credentials != nil, core != nil else {
            return
        }
        poller?.setVisible(false)
        updatePoller()
    }

    func load() async {
        guard hasCapability, credentials != nil, let core else {
            return
        }
        await core.load()
    }

    func loadOptions(chatId: String) async {
        guard hasCapability, let core else {
            return
        }
        await core.loadOptions(chatId: chatId)
    }

    func loadRepos() async {
        guard hasCapability, let core else {
            return
        }
        await core.loadRepos()
    }

    func create(_ request: CodingChatCreate) async -> CodingChatSummary? {
        guard hasCapability, let core else {
            return nil
        }
        return await core.create(request)
    }

    @discardableResult
    func close(id: String) async -> Bool {
        guard hasCapability, let core else {
            return false
        }
        return await core.close(id: id)
    }

    func markSeen(id: String, lastTurnAt: Date?) {
        core?.markSeen(id: id, lastTurnAt: lastTurnAt)
    }

    private func apply(_ newState: CodingChatsCore.State) {
        state = newState
        onUnseenCountChange?(newState.unseenCount)
    }

    private func updatePoller() {
        ensurePoller()
        poller?.setActive(sceneActive)
        poller?.setVisible(hasCapability && core != nil && credentials != nil)
    }

    private func ensurePoller() {
        guard poller == nil else {
            return
        }
        poller = ForegroundPoller(
            clock: SystemPollClock(),
            interval: { [weak self] in
                self?.interval() ?? 30
            },
            isLowPower: { ProcessInfo.processInfo.isLowPowerModeEnabled },
            action: { [weak self] in
                guard let self else {
                    return
                }
                await self.refreshFromPoller()
            }
        )
    }

    private func refreshFromPoller() async {
        guard hasCapability, credentials != nil, let core else {
            return
        }
        await core.load()
    }
}
