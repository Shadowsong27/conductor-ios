import Foundation
import Combine
import ConductorCore

/// A request from an Epic Chat sheet to show the Desk tab: one decision, or the list (HARN-5397 D8).
struct DeskRequest: Equatable {
    let id = UUID()
    let decisionId: String?
}

@MainActor
final class AppSession: ObservableObject {
    @Published var deskRequest: DeskRequest? = nil
    @Published private(set) var credentials: ServerCredentials? = nil
    @Published private(set) var summary: MobileSummary? = nil
    @Published private(set) var refreshError: String? = nil
    @Published private(set) var isRefreshing = false
    @Published private(set) var codingUnseenCount = 0

    @Published var refreshInterval: RefreshInterval {
        didSet {
            if preferences.refreshInterval != refreshInterval {
                preferences.refreshInterval = refreshInterval
            }
        }
    }

    @Published var runsWindow: RunsWindow {
        didSet {
            if preferences.runsWindow != runsWindow {
                preferences.runsWindow = runsWindow
            }
        }
    }

    /// The project the Roadmap shows (HARN-5398 D2). Choosing one in the switcher sets it.
    @Published var roadmapProjectID: String? {
        didSet {
            if preferences.roadmapProjectID != roadmapProjectID {
                preferences.roadmapProjectID = roadmapProjectID
            }
        }
    }

    let store: CredentialStore
    let transport: HTTPTransport
    let preferences: AppPreferences
    let runsModel: RunsModel
    let projectsModel: ProjectsModel
    let pushTestModel: PushTestModel
    let codingChatsModel: CodingChatsModel

    private let core: AppSessionCore

    var isPaired: Bool {
        core.state.isPaired
    }

    var hasStoredToken: Bool {
        core.state.hasStoredToken
    }

    init(
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport(),
        preferences: AppPreferences? = nil
    ) {
        let resolvedPreferences = preferences ?? AppPreferences(store: UserDefaults.standard)
        self.store = store
        self.transport = transport
        self.preferences = resolvedPreferences
        self.refreshInterval = resolvedPreferences.refreshInterval
        self.runsWindow = resolvedPreferences.runsWindow
        self.roadmapProjectID = resolvedPreferences.roadmapProjectID
        let runsModel = RunsModel(
            store: store,
            transport: transport,
            window: { resolvedPreferences.runsWindow }
        )
        self.runsModel = runsModel
        self.projectsModel = ProjectsModel(store: store, transport: transport)
        self.pushTestModel = PushTestModel(store: store, transport: transport)
        let codingChatsModel = CodingChatsModel(
            transport: transport,
            interval: { resolvedPreferences.refreshInterval.seconds }
        )
        self.codingChatsModel = codingChatsModel
        let core = AppSessionCore(store: store, transport: transport)
        self.core = core
        codingChatsModel.onUnseenCountChange = { [weak self] count in
            self?.codingUnseenCount = count
        }
        apply(core.state)
        core.onChange = { [weak self] state in
            self?.apply(state)
        }
    }

    /// The session for this launch: fixture data when a debug build gets `-ui-fixtures`, otherwise the live session.
    static func launched() -> AppSession {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-fixtures") {
            return UIFixtures.makeSession()
        }
        #endif
        return AppSession()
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

    static func message(for error: Error) -> String {
        AppSessionCore.message(for: error)
    }

    private func apply(_ state: AppSessionCore.State) {
        let previousCredentials = credentials
        let previousCapability = summary?.capabilities.codingChats ?? false
        let newCapability = state.summary?.capabilities.codingChats ?? false
        credentials = state.credentials
        summary = state.summary
        refreshError = state.refreshError
        isRefreshing = state.isRefreshing
        if previousCredentials != state.credentials {
            runsModel.credentialsChanged()
            projectsModel.credentialsChanged()
            pushTestModel.credentialsChanged()
        }
        if previousCredentials != state.credentials || previousCapability != newCapability {
            codingChatsModel.configure(
                credentials: state.credentials,
                capability: newCapability
            )
        }
    }
}
