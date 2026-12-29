import Foundation

public struct RoadmapFeature: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let key: String?
    public let title: String
    public let status: String
    public let outcome: String?
    public let workflow: String?

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case title
        case status
        case outcome
        case workflow
    }

    public init(
        id: String,
        key: String? = nil,
        title: String = "",
        status: String = "",
        outcome: String? = nil,
        workflow: String? = nil
    ) {
        self.id = id
        self.key = key
        self.title = title
        self.status = status
        self.outcome = outcome
        self.workflow = workflow
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        title = container.lenientString(forKey: .title)
        status = container.lenientString(forKey: .status)
        outcome = trimmedNonEmpty(container.lenientOptionalString(forKey: .outcome))
        workflow = trimmedNonEmpty(container.lenientOptionalString(forKey: .workflow))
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
