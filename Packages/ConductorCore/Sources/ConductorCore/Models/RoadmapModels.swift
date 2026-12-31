import Foundation

/// A blocker of a roadmap feature: another item that holds this feature back.
public struct RoadmapBlocker: Decodable, Equatable, Sendable {
    public let id: String
    public let key: String?
    public let title: String
    public let level: String?
    public let status: String
    public let openGate: Bool
    public let held: Bool
    public let waitingTaskId: String?
    public let waitingTaskKey: String?
    /// The blocker id this row is reached through (a chain row), nil for a direct blocker.
    public let viaBlockerId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case title
        case level
        case status
        case openGate = "open_gate"
        case held
        case waitingTaskId = "waiting_task_id"
        case waitingTaskKey = "waiting_task_key"
        case viaBlockerId = "via_blocker_id"
    }

    public init(
        id: String,
        key: String? = nil,
        title: String = "",
        level: String? = nil,
        status: String = "",
        openGate: Bool = false,
        held: Bool = false,
        waitingTaskId: String? = nil,
        waitingTaskKey: String? = nil,
        viaBlockerId: String? = nil
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.level = level
        self.status = status
        self.openGate = openGate
        self.held = held
        self.waitingTaskId = waitingTaskId
        self.waitingTaskKey = waitingTaskKey
        self.viaBlockerId = viaBlockerId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        title = container.lenientString(forKey: .title)
        level = trimmedNonEmpty(container.lenientOptionalString(forKey: .level))
        status = container.lenientString(forKey: .status)
        openGate = container.lenientBool(forKey: .openGate)
        held = container.lenientBool(forKey: .held)
        waitingTaskId = trimmedNonEmpty(container.lenientOptionalString(forKey: .waitingTaskId))
        waitingTaskKey = trimmedNonEmpty(container.lenientOptionalString(forKey: .waitingTaskKey))
        viaBlockerId = trimmedNonEmpty(container.lenientOptionalString(forKey: .viaBlockerId))
    }
}

public struct RoadmapFeature: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let key: String?
    public let title: String
    public let status: String
    public let outcome: String?
    public let workflow: String?
    public let blockers: [RoadmapBlocker]
    public let tasksClosed: Bool
    public let blockedTasks: Int

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case title
        case status
        case outcome
        case workflow
        case blockers
        case tasksClosed = "tasks_closed"
        case blockedTasks = "blocked_tasks"
    }

    public init(
        id: String,
        key: String? = nil,
        title: String = "",
        status: String = "",
        outcome: String? = nil,
        workflow: String? = nil,
        blockers: [RoadmapBlocker] = [],
        tasksClosed: Bool = false,
        blockedTasks: Int = 0
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.status = status
        self.outcome = outcome
        self.workflow = workflow
        self.blockers = blockers
        self.tasksClosed = tasksClosed
        self.blockedTasks = blockedTasks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        title = container.lenientString(forKey: .title)
        status = container.lenientString(forKey: .status)
        outcome = trimmedNonEmpty(container.lenientOptionalString(forKey: .outcome))
        workflow = trimmedNonEmpty(container.lenientOptionalString(forKey: .workflow))
        let blockerWrappers = lenientDecode(
            [FailableDecodable<RoadmapBlocker>].self,
            from: container,
            forKey: .blockers
        ) ?? []
        blockers = blockerWrappers.compactMap(\.value)
        tasksClosed = container.lenientBool(forKey: .tasksClosed)
        blockedTasks = container.lenientInt(forKey: .blockedTasks)
    }

    public var isRunning: Bool {
        outcome == nil && ["running", "in_progress", "waiting_external"].contains(status)
    }

    public var isDone: Bool {
        outcome == "done"
    }

    public var isCounted: Bool {
        outcome == nil || outcome == "done" || outcome == "failed"
    }
}

public struct RoadmapEpic: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let key: String?
    public let title: String
    public let status: String
    public let epicMode: EpicMode
    public let hasNorthStarBrief: Bool
    public let decisionCount: Int
    public let features: [RoadmapFeature]

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case title
        case status
        case epicMode = "epic_mode"
        case hasNorthStarBrief = "has_north_star_brief"
        case decisionCount = "decision_count"
        case features
    }

    public init(
        id: String,
        key: String? = nil,
        title: String = "",
        status: String = "",
        epicMode: EpicMode = .paused,
        hasNorthStarBrief: Bool = false,
        decisionCount: Int = 0,
        features: [RoadmapFeature] = []
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.status = status
        self.epicMode = epicMode
        self.hasNorthStarBrief = hasNorthStarBrief
        self.decisionCount = decisionCount
        self.features = features
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        title = container.lenientString(forKey: .title)
        status = container.lenientString(forKey: .status)
        epicMode = trimmedNonEmpty(container.lenientOptionalString(forKey: .epicMode))
            .flatMap(EpicMode.init(rawValue:)) ?? .paused
        hasNorthStarBrief = container.lenientBool(forKey: .hasNorthStarBrief)
        decisionCount = container.lenientInt(forKey: .decisionCount)
        let wrappers = lenientDecode(
            [FailableDecodable<RoadmapFeature>].self,
            from: container,
            forKey: .features
        ) ?? []
        features = wrappers.compactMap(\.value)
    }

    public var running: Int {
        features.filter(\.isRunning).count
    }

    public var done: Int {
        features.filter(\.isDone).count
    }

    public var counted: Int {
        features.filter(\.isCounted).count
    }

    public var overview: EpicOverview {
        EpicOverview(
            id: id,
            key: key,
            title: title,
            status: status,
            epicMode: epicMode,
            hasNorthStarBrief: hasNorthStarBrief,
            decisionCount: decisionCount,
            running: running,
            done: done,
            counted: counted
        )
    }
}

/// The project roadmap: the epics, and the open features that belong to no epic (`unplaced`).
public struct ProjectRoadmap: Decodable, Equatable, Sendable {
    public let epics: [RoadmapEpic]
    public let unplaced: [RoadmapFeature]

    enum CodingKeys: String, CodingKey {
        case epics
        case unplaced
    }

    public init(epics: [RoadmapEpic] = [], unplaced: [RoadmapFeature] = []) {
        self.epics = epics
        self.unplaced = unplaced
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let epicWrappers = lenientDecode(
            [FailableDecodable<RoadmapEpic>].self,
            from: container,
            forKey: .epics
        ) ?? []
        epics = epicWrappers.compactMap(\.value)
        let featureWrappers = lenientDecode(
            [FailableDecodable<RoadmapFeature>].self,
            from: container,
            forKey: .unplaced
        ) ?? []
        unplaced = featureWrappers.compactMap(\.value)
    }
}

public struct EpicOverview: Equatable, Sendable, Identifiable {
    public let id: String
    public let key: String?
    public let title: String
    public let status: String
    public let epicMode: EpicMode
    public let hasNorthStarBrief: Bool
    public let decisionCount: Int
    public let running: Int
    public let done: Int
    public let counted: Int

    public init(
        id: String,
        key: String? = nil,
        title: String = "",
        status: String = "",
        epicMode: EpicMode = .paused,
        hasNorthStarBrief: Bool = false,
        decisionCount: Int = 0,
        running: Int = 0,
        done: Int = 0,
        counted: Int = 0
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.status = status
        self.epicMode = epicMode
        self.hasNorthStarBrief = hasNorthStarBrief
        self.decisionCount = decisionCount
        self.running = running
        self.done = done
        self.counted = counted
    }
}

/// A task under a roadmap feature (a tracker item at `level=task`).
public struct RoadmapTask: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let key: String?
    public let title: String
    public let status: String
    public let outcome: String?
    public let parentId: String?
    public let rank: Double

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case title
        case status
        case outcome
        case parentId = "parent_id"
        case rank
    }

    public init(
        id: String,
        key: String? = nil,
        title: String = "",
        status: String = "",
        outcome: String? = nil,
        parentId: String? = nil,
        rank: Double = 0
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.status = status
        self.outcome = outcome
        self.parentId = parentId
        self.rank = rank
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        title = container.lenientString(forKey: .title)
        status = container.lenientString(forKey: .status)
        outcome = trimmedNonEmpty(container.lenientOptionalString(forKey: .outcome))
        parentId = trimmedNonEmpty(container.lenientOptionalString(forKey: .parentId))
        rank = container.lenientDouble(forKey: .rank)
    }

    /// Counted in a feature's task total: no outcome yet, or finished as done or failed.
    public var isCounted: Bool {
        outcome == nil || outcome == "done" || outcome == "failed"
    }

    /// Done for the feature's progress: finished, or waiting on consolidation (Web `taskCounts`).
    public var isDone: Bool {
        outcome == "done" || status == "awaiting_consolidation"
    }
}

/// One page of the project's task read (`items` lossy, `total` the server count).
public struct RoadmapTaskPage: Decodable, Equatable, Sendable {
    public let items: [RoadmapTask]
    public let total: Int

    enum CodingKeys: String, CodingKey {
        case items
        case total
    }

    public init(items: [RoadmapTask], total: Int) {
        self.items = items
        self.total = total
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let wrappers = lenientDecode(
            [FailableDecodable<RoadmapTask>].self,
            from: container,
            forKey: .items
        ) ?? []
        items = wrappers.compactMap(\.value)
        total = container.lenientInt(forKey: .total)
    }
}

public struct RoadmapTaskCount: Equatable, Sendable {
    public let done: Int
    public let total: Int

    public init(done: Int, total: Int) {
        self.done = done
        self.total = total
    }
}

public enum RoadmapTasks {
    /// Counted tasks that have a parent, grouped by parent id, each group in rank then id order.
    public static func byFeature(_ tasks: [RoadmapTask]) -> [String: [RoadmapTask]] {
        var grouped: [String: [RoadmapTask]] = [:]
        for task in tasks where task.isCounted {
            guard let parent = task.parentId else {
                continue
            }
            grouped[parent, default: []].append(task)
        }
        return grouped.mapValues { $0.sorted(by: precedes) }
    }

    /// Done and total counted tasks per parent id (Web `taskCounts`).
    public static func counts(_ tasks: [RoadmapTask]) -> [String: RoadmapTaskCount] {
        var done: [String: Int] = [:]
        var total: [String: Int] = [:]
        for task in tasks where task.isCounted {
            guard let parent = task.parentId else {
                continue
            }
            total[parent, default: 0] += 1
            if task.isDone {
                done[parent, default: 0] += 1
            }
        }
        var result: [String: RoadmapTaskCount] = [:]
        for (parent, count) in total {
            result[parent] = RoadmapTaskCount(done: done[parent] ?? 0, total: count)
        }
        return result
    }

    private static func precedes(_ lhs: RoadmapTask, _ rhs: RoadmapTask) -> Bool {
        if lhs.rank != rhs.rank {
            return lhs.rank < rhs.rank
        }
        return lhs.id < rhs.id
    }
}
