import Foundation
import Combine
import ConductorCore

@MainActor
final class RunsModel: ObservableObject {
    @Published private(set) var needsYou: [RunRow] = []
    @Published private(set) var running: [RunRow] = []
    @Published private(set) var recent: [RunRow] = []
    @Published private(set) var paused = false
    @Published private(set) var pausedReason: String? = nil
    @Published private(set) var serviceHealth: [ServiceHealthEntry] = []
    @Published private(set) var serviceHealthLoaded = false
    @Published private(set) var error: String? = nil
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var actionMessage: String? = nil
    @Published private(set) var actionIsError = false
    @Published private(set) var actionInFlight: Set<String> = []
    @Published private(set) var credentialsRevision = 0

    private let core: RunsCore

    init(
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport,
        window: @escaping @MainActor () -> RunsWindow = { .day }
    ) {
        let core = RunsCore(store: store, transport: transport, window: window)
        self.core = core
        apply(core.state)
        core.onChange = { [weak self] state in
            self?.apply(state)
        }
    }

    func reload() async {
        await core.reload()
    }

    func stop(identifier: String) async {
        await core.stop(identifier: identifier)
    }

    func handOver(identifier: String) async {
        await core.handOver(identifier: identifier)
    }

    func credentialsChanged() {
        core.credentialsChanged()
    }

    func isActionInFlight(_ identifier: String) -> Bool {
        actionInFlight.contains(identifier)
    }

    private func apply(_ state: RunsCore.State) {
        needsYou = state.needsYou
        running = state.running
        recent = state.recent
        paused = state.paused
        pausedReason = state.pausedReason
        serviceHealth = state.serviceHealth
        serviceHealthLoaded = state.serviceHealthLoaded
        error = state.error
        isLoading = state.isLoading
        hasLoaded = state.hasLoaded
        actionMessage = state.actionMessage
        actionIsError = state.actionIsError
        actionInFlight = state.actionInFlight
        credentialsRevision = state.credentialsRevision
    }
}

@MainActor
final class ProjectsModel: ObservableObject {
    @Published private(set) var projects: [TrackerItem] = []
    @Published private(set) var epics: [String: ProjectsCore.EpicList] = [:]
    @Published private(set) var epicOverviews: [String: [String: EpicOverview]] = [:]
    @Published private(set) var epicErrors: [String: String] = [:]
    @Published private(set) var error: String? = nil
    @Published private(set) var isLoadingProjects = false
    @Published private(set) var hasLoadedProjects = false
    @Published private(set) var loadingEpics: Set<String> = []
    @Published private(set) var roadmaps: [String: ProjectsCore.Roadmap] = [:]
    @Published private(set) var roadmapErrors: [String: String] = [:]
    @Published private(set) var loadingRoadmaps: Set<String> = []

    private let core: ProjectsCore

    init(
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport
    ) {
        let core = ProjectsCore(store: store, transport: transport)
        self.core = core
        apply(core.state)
        core.onChange = { [weak self] state in
            self?.apply(state)
        }
    }

    func reloadProjects() async {
        await core.reloadProjects()
    }

    func loadEpics(projectID: String) async {
        await core.loadEpics(projectID: projectID)
    }

    func loadEpicOverviews(projectID: String) async {
        await core.loadEpicOverviews(projectID: projectID)
    }

    func loadRoadmap(projectID: String) async {
        await core.loadRoadmap(projectID: projectID)
    }

    func credentialsChanged() {
        core.credentialsChanged()
    }

    private func apply(_ state: ProjectsCore.State) {
        projects = state.projects
        epics = state.epics
        epicOverviews = state.epicOverviews
        epicErrors = state.epicErrors
        error = state.error
        isLoadingProjects = state.isLoadingProjects
        hasLoadedProjects = state.hasLoadedProjects
        loadingEpics = state.loadingEpics
        roadmaps = state.roadmaps
        roadmapErrors = state.roadmapErrors
        loadingRoadmaps = state.loadingRoadmaps
    }
}

@MainActor
final class PushTestModel: ObservableObject {
    @Published private(set) var pushTest: PushTestState = .idle

    private let core: PushTestCore

    init(
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport
    ) {
        let core = PushTestCore(store: store, transport: transport)
        self.core = core
        apply(core.state)
        core.onChange = { [weak self] state in
            self?.apply(state)
        }
    }

    func send() async {
        await core.send()
    }

    func credentialsChanged() {
        core.credentialsChanged()
    }

    private func apply(_ state: PushTestCore.State) {
        pushTest = state.pushTest
    }
}
