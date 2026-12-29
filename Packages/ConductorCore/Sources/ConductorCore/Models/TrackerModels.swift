import Foundation

public enum TrackerItemStatus: Sendable, Equatable, Hashable, Codable {
    case running
    case done
    case waitingOnYou
    case yourHands
    case blocked
    case inProgress
    case cancelled
    case failed
    case split
    case closed
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "running":
            self = .running
        case "done":
            self = .done
        case "waiting_on_you":
            self = .waitingOnYou
        case "your_hands":
            self = .yourHands
        case "blocked":
            self = .blocked
        case "in_progress":
            self = .inProgress
        case "cancelled":
            self = .cancelled
        case "failed":
            self = .failed
        case "split":
            self = .split
        case "closed":
            self = .closed
        default:
            self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .running: return "running"
        case .done: return "done"
        case .waitingOnYou: return "waiting_on_you"
        case .yourHands: return "your_hands"
        case .blocked: return "blocked"
        case .inProgress: return "in_progress"
        case .cancelled: return "cancelled"
        case .failed: return "failed"
        case .split: return "split"
        case .closed: return "closed"
        case .unknown(let rawValue): return rawValue
        }
    }

    public var isClosed: Bool {
        switch self {
        case .done, .cancelled, .failed, .split, .closed:
            return true
        case .running, .waitingOnYou, .yourHands, .blocked, .inProgress, .unknown:
            return false
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct RepoRef: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let org: String
    public let name: String

    enum CodingKeys: String, CodingKey {
        case id
        case org
        case name
    }

    public init(id: String, org: String, name: String) {
        self.id = id
        self.org = org
        self.name = name
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        org = try container.decode(String.self, forKey: .org)
        name = try container.decode(String.self, forKey: .name)
    }
}

public struct TrackerItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let level: String?
    public let key: String?
    public let title: String?
    public let rank: Double?
    public let status: TrackerItemStatus
    public let updatedAt: Date?
    public let tracker: String?
    public let epicMode: EpicMode?

    enum CodingKeys: String, CodingKey {
        case id
        case level
        case key
        case title
        case rank
        case status
        case updatedAt = "updated_at"
        case tracker
        case epicMode = "epic_mode"
    }

    public init(
        id: String,
        level: String? = nil,
        key: String? = nil,
        title: String? = nil,
        rank: Double? = nil,
        status: TrackerItemStatus = .unknown("unknown"),
        updatedAt: Date? = nil,
        tracker: String? = nil,
        epicMode: EpicMode? = nil
    ) {
        self.id = id
        self.level = level
        self.key = key
        self.title = title
        self.rank = rank
        self.status = status
        self.updatedAt = updatedAt
        self.tracker = tracker
        self.epicMode = epicMode
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        level = try container.decodeIfPresent(String.self, forKey: .level)
        key = try container.decodeIfPresent(String.self, forKey: .key)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        rank = try container.decodeIfPresent(Double.self, forKey: .rank)
        status = try container.decodeIfPresent(TrackerItemStatus.self, forKey: .status) ?? .unknown("unknown")
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        tracker = trimmedNonEmpty(container.lenientOptionalString(forKey: .tracker))
        epicMode = trimmedNonEmpty(container.lenientOptionalString(forKey: .epicMode))
            .flatMap(EpicMode.init(rawValue:))
    }
}

public struct TrackerItemList: Codable, Sendable, Equatable {
    public let items: [TrackerItem]
    public let total: Int

    enum CodingKeys: String, CodingKey {
        case items
        case total
    }

    public init(items: [TrackerItem], total: Int? = nil) {
        self.items = items
        self.total = total ?? items.count
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let lossy = try container.decodeIfPresent(LossyArray<TrackerItem>.self, forKey: .items)
        let decodedItems = lossy?.values ?? []
        items = decodedItems
        total = try container.decodeIfPresent(Int.self, forKey: .total) ?? decodedItems.count
    }
}
