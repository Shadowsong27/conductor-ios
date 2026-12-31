import Foundation

@MainActor
public final class ProjectsCore {
    public struct EpicList: Equatable, Sendable {
        public var open: [TrackerItem]
        public var closed: [TrackerItem]

        public init(open: [TrackerItem] = [], closed: [TrackerItem] = []) {
            self.open = open
            self.closed = closed
        }
    }

    /// One project's roadmap: the epics and unplaced features, and the counted tasks per feature id.
    public struct Roadmap: Equatable, Sendable {
        public var roadmap: ProjectRoadmap
        public var tasksByFeature: [String: [RoadmapTask]]

        public init(roadmap: ProjectRoadmap, tasksByFeature: [String: [RoadmapTask]] = [:]) {
            self.roadmap = roadmap
            self.tasksByFeature = tasksByFeature
        }
    }

    public struct State: Equatable, Sendable {
        public var credentials: ServerCredentials?
        public var projects: [TrackerItem]
        public var epics: [String: EpicList]
        public var epicErrors: [String: String]
        public var epicOverviews: [String: [String: EpicOverview]]
        public var roadmaps: [String: Roadmap]
        public var roadmapErrors: [String: String]
        public var error: String?
        public var isLoadingProjects: Bool
        public var hasLoadedProjects: Bool
        public var loadingEpics: Set<String>
        public var loadingRoadmaps: Set<String>

        public init(
            credentials: ServerCredentials? = nil,
            projects: [TrackerItem] = [],
            epics: [String: EpicList] = [:],
            epicErrors: [String: String] = [:],
            epicOverviews: [String: [String: EpicOverview]] = [:],
            roadmaps: [String: Roadmap] = [:],
            roadmapErrors: [String: String] = [:],
            error: String? = nil,
            isLoadingProjects: Bool = false,
            hasLoadedProjects: Bool = false,
            loadingEpics: Set<String> = [],
            loadingRoadmaps: Set<String> = []
        ) {
            self.credentials = credentials
            self.projects = projects
            self.epics = epics
            self.epicErrors = epicErrors
            self.epicOverviews = epicOverviews
            self.roadmaps = roadmaps
            self.roadmapErrors = roadmapErrors
            self.error = error
            self.isLoadingProjects = isLoadingProjects
            self.hasLoadedProjects = hasLoadedProjects
            self.loadingEpics = loadingEpics
            self.loadingRoadmaps = loadingRoadmaps
        }
    }

    private enum FetchResult<Value: Sendable>: Sendable {
        case success(Value)
        case failure(String)
        case cancelled
    }

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
            }
        }
    }

    public var onChange: ((State) -> Void)?

    public let store: CredentialStore
    public let transport: HTTPTransport

    private var projectsGeneration = 0
    private var epicGenerations: [String: Int] = [:]
    private var overviewGenerations: [String: Int] = [:]
    private var roadmapGenerations: [String: Int] = [:]

    public init(store: CredentialStore, transport: HTTPTransport) {
        self.store = store
        self.transport = transport
        var initial = State()
        do {
            initial.credentials = try store.load()
        } catch {
            initial.credentials = nil
            initial.error = AppSessionCore.loadErrorMessage(for: error)
        }
        self.state = initial
    }

    public func reloadProjects() async {
        let loadedCredentials: ServerCredentials?
        do {
            loadedCredentials = try store.load()
        } catch {
            projectsGeneration &+= 1
            state.isLoadingProjects = false
            state.hasLoadedProjects = true
            state.error = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        applyCredentials(loadedCredentials)

        guard let usedCredentials = loadedCredentials else {
            projectsGeneration &+= 1
            overviewGenerations = [:]
            roadmapGenerations = [:]
            state.projects = []
            state.epics = [:]
            state.epicErrors = [:]
            state.epicOverviews = [:]
            state.roadmaps = [:]
            state.roadmapErrors = [:]
            state.error = nil
            state.isLoadingProjects = false
            state.hasLoadedProjects = true
            return
        }

        projectsGeneration &+= 1
        let generation = projectsGeneration
        state.isLoadingProjects = true

        let client = ConductorAPIClient(
            baseURL: usedCredentials.serverURL,
            token: usedCredentials.token,
            transport: transport
        )
        let result: FetchResult<[TrackerItem]>
        do {
            result = .success(try await client.projects())
        } catch is CancellationError {
            result = .cancelled
        } catch {
            result = .failure(AppSessionCore.message(for: error))
        }

        let currentCredentials: ServerCredentials?
        do {
            currentCredentials = try store.load()
        } catch {
            guard projectsGeneration == generation else {
                return
            }
            state.isLoadingProjects = false
            state.hasLoadedProjects = true
            state.error = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        guard currentCredentials == usedCredentials,
              state.credentials == usedCredentials,
              projectsGeneration == generation
        else {
            if projectsGeneration == generation, currentCredentials != usedCredentials {
                applyCredentials(currentCredentials)
                projectsGeneration &+= 1
                state.projects = []
                state.epics = [:]
                state.epicErrors = [:]
                state.epicOverviews = [:]
                state.roadmaps = [:]
                state.roadmapErrors = [:]
                state.error = nil
                state.isLoadingProjects = false
                state.hasLoadedProjects = false
            }
            return
        }

        switch result {
        case .success(let projects):
            state.projects = Self.sortProjects(projects)
            state.error = nil
        case .failure(let message):
            state.error = message
        case .cancelled:
            state.isLoadingProjects = false
            return
        }
        state.isLoadingProjects = false
        state.hasLoadedProjects = true
    }

    public func loadEpics(projectID: String) async {
        let loadedCredentials: ServerCredentials?
        do {
            loadedCredentials = try store.load()
        } catch {
            state.epicErrors[projectID] = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        applyCredentials(loadedCredentials)

        guard let usedCredentials = loadedCredentials else {
            state.epics = [:]
            state.epicErrors = [:]
            state.epicOverviews = [:]
            state.roadmaps = [:]
            state.roadmapErrors = [:]
            state.error = nil
            return
        }

        let generation = (epicGenerations[projectID] ?? 0) &+ 1
        epicGenerations[projectID] = generation
        state.loadingEpics.insert(projectID)

        let client = ConductorAPIClient(
            baseURL: usedCredentials.serverURL,
            token: usedCredentials.token,
            transport: transport
        )
        let result: FetchResult<TrackerItemList>
        do {
            result = .success(try await client.projectEpics(projectID: projectID))
        } catch is CancellationError {
            result = .cancelled
        } catch {
            result = .failure(AppSessionCore.message(for: error))
        }

        let currentCredentials: ServerCredentials?
        do {
            currentCredentials = try store.load()
        } catch {
            guard epicGenerations[projectID] == generation else {
                return
            }
            state.loadingEpics.remove(projectID)
            state.epicErrors[projectID] = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        guard currentCredentials == usedCredentials,
              state.credentials == usedCredentials,
              epicGenerations[projectID] == generation
        else {
            if epicGenerations[projectID] == generation, currentCredentials != usedCredentials {
                applyCredentials(currentCredentials)
                epicGenerations[projectID] = generation &+ 1
                state.epics = [:]
                state.epicErrors = [:]
                state.epicOverviews = [:]
                state.roadmaps = [:]
                state.roadmapErrors = [:]
                state.loadingEpics = []
                state.loadingRoadmaps = []
                state.error = nil
                state.hasLoadedProjects = false
            }
            return
        }

        state.loadingEpics.remove(projectID)

        switch result {
        case .success(let list):
            state.epics[projectID] = Self.splitEpics(list.items)
            state.epicErrors[projectID] = nil
        case .failure(let message):
            state.epicErrors[projectID] = message
        case .cancelled:
            break
        }
    }

    public func loadEpicOverviews(projectID: String) async {
        let loadedCredentials: ServerCredentials?
        do {
            loadedCredentials = try store.load()
        } catch {
            state.epicOverviews[projectID] = nil
            return
        }

        applyCredentials(loadedCredentials)

        guard let usedCredentials = loadedCredentials else {
            state.epicOverviews[projectID] = nil
            return
        }

        let generation = (overviewGenerations[projectID] ?? 0) &+ 1
        overviewGenerations[projectID] = generation

        let client = ConductorAPIClient(
            baseURL: usedCredentials.serverURL,
            token: usedCredentials.token,
            transport: transport
        )
        let result: FetchResult<[RoadmapEpic]>
        do {
            result = .success(
                try await client.projectRoadmap(projectID: projectID, includeClosed: false)
            )
        } catch is CancellationError {
            result = .cancelled
        } catch {
            result = .failure(AppSessionCore.message(for: error))
        }

        let currentCredentials: ServerCredentials?
        do {
            currentCredentials = try store.load()
        } catch {
            guard overviewGenerations[projectID] == generation else {
                return
            }
            state.epicOverviews[projectID] = nil
            return
        }

        guard currentCredentials == usedCredentials,
              state.credentials == usedCredentials,
              overviewGenerations[projectID] == generation
        else {
            if overviewGenerations[projectID] == generation, currentCredentials != usedCredentials {
                applyCredentials(currentCredentials)
                overviewGenerations[projectID] = generation &+ 1
            }
            return
        }

        switch result {
        case .success(let epics):
            var rows: [String: EpicOverview] = [:]
            for epic in epics {
                rows[epic.id] = epic.overview
            }
            state.epicOverviews[projectID] = rows
        case .failure:
            state.epicOverviews[projectID] = nil
        case .cancelled:
            break
        }
    }

    /// Loads one project's roadmap and its counted tasks in parallel (HARN-5398 D4). A failed task
    /// read keeps the earlier tasks and still shows the roadmap. A failed roadmap read keeps the last roadmap.
    public func loadRoadmap(projectID: String) async {
        let loadedCredentials: ServerCredentials?
        do {
            loadedCredentials = try store.load()
        } catch {
            state.roadmapErrors[projectID] = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        applyCredentials(loadedCredentials)

        guard let usedCredentials = loadedCredentials else {
            state.roadmaps = [:]
            state.roadmapErrors = [:]
            state.loadingRoadmaps = []
            return
        }

        let generation = (roadmapGenerations[projectID] ?? 0) &+ 1
        roadmapGenerations[projectID] = generation
        state.loadingRoadmaps.insert(projectID)

        let client = ConductorAPIClient(
            baseURL: usedCredentials.serverURL,
            token: usedCredentials.token,
            transport: transport
        )
        async let roadmapRead = client.projectRoadmapDetail(projectID: projectID, includeClosed: false)
        async let taskRead = client.projectTasks(projectID: projectID)

        let roadmapResult: FetchResult<ProjectRoadmap>
        do {
            roadmapResult = .success(try await roadmapRead)
        } catch is CancellationError {
            roadmapResult = .cancelled
        } catch {
            roadmapResult = .failure(AppSessionCore.message(for: error))
        }
        let taskResult: FetchResult<[RoadmapTask]>
        do {
            taskResult = .success(try await taskRead)
        } catch is CancellationError {
            taskResult = .cancelled
        } catch {
            taskResult = .failure(AppSessionCore.message(for: error))
        }

        let currentCredentials: ServerCredentials?
        do {
            currentCredentials = try store.load()
        } catch {
            guard roadmapGenerations[projectID] == generation else {
                return
            }
            state.loadingRoadmaps.remove(projectID)
            state.roadmapErrors[projectID] = AppSessionCore.loadErrorMessage(for: error)
            return
        }

        guard currentCredentials == usedCredentials,
              state.credentials == usedCredentials,
              roadmapGenerations[projectID] == generation
        else {
            if roadmapGenerations[projectID] == generation, currentCredentials != usedCredentials {
                applyCredentials(currentCredentials)
                roadmapGenerations[projectID] = generation &+ 1
                state.roadmaps = [:]
                state.roadmapErrors = [:]
                state.loadingRoadmaps = []
            }
            return
        }

        state.loadingRoadmaps.remove(projectID)

        switch roadmapResult {
        case .success(let roadmap):
            var byFeature = state.roadmaps[projectID]?.tasksByFeature ?? [:]
            if case .success(let tasks) = taskResult {
                byFeature = RoadmapTasks.byFeature(tasks)
            }
            state.roadmaps[projectID] = Roadmap(roadmap: roadmap, tasksByFeature: byFeature)
            state.roadmapErrors[projectID] = nil
        case .failure(let message):
            state.roadmapErrors[projectID] = message
        case .cancelled:
            break
        }
    }

    public func credentialsChanged() {
        let loaded: ServerCredentials?
        do {
            loaded = try store.load()
        } catch {
            loaded = nil
        }
        guard loaded != state.credentials else {
            return
        }
        projectsGeneration &+= 1
        epicGenerations = [:]
        overviewGenerations = [:]
        roadmapGenerations = [:]
        state.credentials = loaded
        state.projects = []
        state.epics = [:]
        state.epicErrors = [:]
        state.epicOverviews = [:]
        state.roadmaps = [:]
        state.roadmapErrors = [:]
        state.error = nil
        state.isLoadingProjects = false
        state.hasLoadedProjects = false
        state.loadingEpics = []
        state.loadingRoadmaps = []
    }

    private func applyCredentials(_ loadedCredentials: ServerCredentials?) {
        guard loadedCredentials != state.credentials else {
            return
        }
        projectsGeneration &+= 1
        epicGenerations = [:]
        overviewGenerations = [:]
        roadmapGenerations = [:]
        state.credentials = loadedCredentials
        state.projects = []
        state.epics = [:]
        state.epicErrors = [:]
        state.epicOverviews = [:]
        state.roadmaps = [:]
        state.roadmapErrors = [:]
        state.error = nil
        state.loadingEpics = []
        state.loadingRoadmaps = []
    }

    /// The project the Roadmap shows (HARN-5398 D2): the stored id when it is in the list, else the
    /// first non-Plane project, else the first project. A stored id from another server falls back.
    public static func selectedProject(in projects: [TrackerItem], storedID: String?) -> TrackerItem? {
        if let storedID, let stored = projects.first(where: { $0.id == storedID }) {
            return stored
        }
        return projects.first(where: { $0.tracker != "plane" }) ?? projects.first
    }

    private static func sortProjects(_ projects: [TrackerItem]) -> [TrackerItem] {
        projects.sorted { lhs, rhs in
            let left = (lhs.title ?? "").lowercased()
            let right = (rhs.title ?? "").lowercased()
            if left != right {
                return left < right
            }
            let leftKey = lhs.key ?? ""
            let rightKey = rhs.key ?? ""
            if leftKey != rightKey {
                return leftKey < rightKey
            }
            return lhs.id < rhs.id
        }
    }

    private static func splitEpics(_ items: [TrackerItem]) -> EpicList {
        var open: [TrackerItem] = []
        var closed: [TrackerItem] = []
        for item in items {
            if item.status.isClosed {
                closed.append(item)
            } else {
                open.append(item)
            }
        }
        open.sort { lhs, rhs in
            let left = lhs.rank ?? .greatestFiniteMagnitude
            let right = rhs.rank ?? .greatestFiniteMagnitude
            if left != right {
                return left < right
            }
            return lhs.id < rhs.id
        }
        closed.sort { lhs, rhs in
            let left = lhs.rank ?? .greatestFiniteMagnitude
            let right = rhs.rank ?? .greatestFiniteMagnitude
            if left != right {
                return left < right
            }
            return lhs.id < rhs.id
        }
        return EpicList(open: open, closed: closed)
    }
}
