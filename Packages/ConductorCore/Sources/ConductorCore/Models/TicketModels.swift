import Foundation

/// One tracker item read for the Ticket Quick-View (`GET /api/tracker/v1/items/{id}` and
/// `.../items/by-key/{key}`, HARN-5397 D5). Lenient like `TrackerItem`: only `id` is required.
public struct TicketItem: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let level: String?
    public let key: String?
    public let title: String
    public let status: TrackerItemStatus
    public let outcome: String?
    public let goal: String?
    public let parentId: String?
    public let epicMode: EpicMode?
    public let links: [TicketLink]

    enum CodingKeys: String, CodingKey {
        case id
        case level
        case key
        case title
        case status
        case outcome
        case goal
        case parentId = "parent_id"
        case epicMode = "epic_mode"
        case links
    }

    public init(
        id: String,
        level: String? = nil,
        key: String? = nil,
        title: String = "",
        status: TrackerItemStatus = .unknown("unknown"),
        outcome: String? = nil,
        goal: String? = nil,
        parentId: String? = nil,
        epicMode: EpicMode? = nil,
        links: [TicketLink] = []
    ) {
        self.id = id
        self.level = level
        self.key = key
        self.title = title
        self.status = status
        self.outcome = outcome
        self.goal = goal
        self.parentId = parentId
        self.epicMode = epicMode
        self.links = links
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        level = trimmedNonEmpty(container.lenientOptionalString(forKey: .level))
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        title = container.lenientString(forKey: .title)
        status = (try? container.decodeIfPresent(TrackerItemStatus.self, forKey: .status))
            ?? .unknown("unknown")
        outcome = trimmedNonEmpty(container.lenientOptionalString(forKey: .outcome))
        goal = trimmedNonEmpty(container.lenientOptionalString(forKey: .goal))
        parentId = trimmedNonEmpty(container.lenientOptionalString(forKey: .parentId))
        epicMode = trimmedNonEmpty(container.lenientOptionalString(forKey: .epicMode))
            .flatMap(EpicMode.init(rawValue:))
        let wrappers = lenientDecode(
            [FailableDecodable<TicketLink>].self,
            from: container,
            forKey: .links
        ) ?? []
        links = wrappers.compactMap(\.value)
    }
}

/// A link between two tracker items. A link without both ends is dropped by `TicketItem`.
public struct TicketLink: Decodable, Equatable, Sendable {
    public let fromItemId: String
    public let toItemId: String
    public let kind: String

    enum CodingKeys: String, CodingKey {
        case fromItemId = "from_item_id"
        case toItemId = "to_item_id"
        case kind
    }

    public init(fromItemId: String, toItemId: String, kind: String) {
        self.fromItemId = fromItemId
        self.toItemId = toItemId
        self.kind = kind
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fromItemId = try container.decode(String.self, forKey: .fromItemId)
        toItemId = try container.decode(String.self, forKey: .toItemId)
        kind = container.lenientString(forKey: .kind)
    }
}
