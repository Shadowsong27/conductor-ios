import Foundation

public struct ConductorChatRef: Decodable, Equatable, Sendable {
    public let sessionId: String
    public let kind: String
    public let label: String
    public let url: String
    public let open: Bool

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case kind
        case label
        case url
        case open
    }

    public init(
        sessionId: String,
        kind: String,
        label: String,
        url: String,
        open: Bool
    ) {
        self.sessionId = sessionId
        self.kind = kind
        self.label = label
        self.url = url
        self.open = open
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try container.decode(String.self, forKey: .sessionId)
        kind = container.lenientString(forKey: .kind)
        label = container.lenientString(forKey: .label)
        url = container.lenientString(forKey: .url)
        open = container.lenientBool(forKey: .open)
    }
}

public struct ConductorChatList: Decodable, Equatable, Sendable {
    public let chats: [ConductorChatRef]

    enum CodingKeys: String, CodingKey {
        case chats
    }

    public init(chats: [ConductorChatRef]) {
        self.chats = chats
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        chats = try container.decode([ConductorChatRef].self, forKey: .chats)
    }
}

public struct ConductorSessionEntry: Decodable, Equatable, Sendable {
    public let id: String
    public let projectId: String?
    public let decisionId: String?
    public let epicId: String?
    public let number: Int
    public let model: String?
    public let effort: String?
    public let harness: String?
    public let status: String
    public let closedReason: String?
    public let turns: Int
    public let usage: CodingChatUsage?
    public let openedAt: Date?
    public let lastTurnAt: Date?
    public let closedAt: Date?
    public let title: String?
    public let decisionKey: String?
    public let decisionState: String?
    public let allProjects: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case projectId = "project_id"
        case decisionId = "decision_id"
        case epicId = "epic_id"
        case number
        case model
        case effort
        case harness
        case status
        case closedReason = "closed_reason"
        case turns
        case usage
        case openedAt = "opened_at"
        case lastTurnAt = "last_turn_at"
        case closedAt = "closed_at"
        case title
        case decisionKey = "decision_key"
        case decisionState = "decision_state"
        case allProjects = "all_projects"
    }

    public init(
        id: String,
        projectId: String? = nil,
        decisionId: String? = nil,
        epicId: String? = nil,
        number: Int = 0,
        model: String? = nil,
        effort: String? = nil,
        harness: String? = nil,
        status: String = "",
        closedReason: String? = nil,
        turns: Int = 0,
        usage: CodingChatUsage? = nil,
        openedAt: Date? = nil,
        lastTurnAt: Date? = nil,
        closedAt: Date? = nil,
        title: String? = nil,
        decisionKey: String? = nil,
        decisionState: String? = nil,
        allProjects: Bool = false
    ) {
        self.id = id
        self.projectId = projectId
        self.decisionId = decisionId
        self.epicId = epicId
        self.number = number
        self.model = model
        self.effort = effort
        self.harness = harness
        self.status = status
        self.closedReason = closedReason
        self.turns = turns
        self.usage = usage
        self.openedAt = openedAt
        self.lastTurnAt = lastTurnAt
        self.closedAt = closedAt
        self.title = title
        self.decisionKey = decisionKey
        self.decisionState = decisionState
        self.allProjects = allProjects
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        projectId = trimmedNonEmpty(container.lenientOptionalString(forKey: .projectId))
        decisionId = trimmedNonEmpty(container.lenientOptionalString(forKey: .decisionId))
        epicId = trimmedNonEmpty(container.lenientOptionalString(forKey: .epicId))
        number = container.lenientInt(forKey: .number)
        model = trimmedNonEmpty(container.lenientOptionalString(forKey: .model))
        effort = trimmedNonEmpty(container.lenientOptionalString(forKey: .effort))
        harness = trimmedNonEmpty(container.lenientOptionalString(forKey: .harness))
        status = container.lenientString(forKey: .status)
        closedReason = trimmedNonEmpty(container.lenientOptionalString(forKey: .closedReason))
        turns = container.lenientInt(forKey: .turns)
        usage = lenientDecode(CodingChatUsage.self, from: container, forKey: .usage)
        openedAt = container.lenientDate(forKey: .openedAt)
        lastTurnAt = container.lenientDate(forKey: .lastTurnAt)
        closedAt = container.lenientDate(forKey: .closedAt)
        title = trimmedNonEmpty(container.lenientOptionalString(forKey: .title))
        decisionKey = trimmedNonEmpty(container.lenientOptionalString(forKey: .decisionKey))
        decisionState = trimmedNonEmpty(container.lenientOptionalString(forKey: .decisionState))
        allProjects = container.lenientBool(forKey: .allProjects)
    }

    public var isOpen: Bool {
        status == "open"
    }
}

public struct QueuedMessage: Decodable, Equatable, Sendable {
    public let id: String
    public let text: String
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case text
        case createdAt = "created_at"
    }

    public init(id: String, text: String, createdAt: Date?) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        text = container.lenientString(forKey: .text)
        createdAt = container.lenientDate(forKey: .createdAt)
    }
}

public struct ConductorMessage: Decodable, Equatable, Sendable {
    public let role: String
    public let text: String
    public let toolCount: Int

    public init(role: String, text: String, toolCount: Int) {
        self.role = role
        self.text = text
        self.toolCount = toolCount
    }

    enum CodingKeys: String, CodingKey {
        case role
        case text
        case operatorText
        case parts
    }

    private struct Part: Decodable {
        let type: String
        let text: String?

        enum CodingKeys: String, CodingKey {
            case type
            case text
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            type = container.lenientString(forKey: .type)
            text = container.lenientOptionalString(forKey: .text)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let role = try container.decode(String.self, forKey: .role)
        if role == "user" {
            let operatorText = container.lenientOptionalString(forKey: .operatorText)
            let raw: String
            if let operatorText, !operatorText.isEmpty {
                raw = operatorText
            } else {
                raw = container.lenientString(forKey: .text)
            }
            let text = Self.removingScopeLine(from: raw)
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw DecodingError.dataCorrupted(
                    DecodingError.Context(
                        codingPath: container.codingPath,
                        debugDescription: "empty user message"
                    )
                )
            }
            self.role = role
            self.text = text
            self.toolCount = 0
            return
        }

        guard role == "assistant" else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "unsupported message role"
                )
            )
        }

        let wrappers = lenientDecode(
            [FailableDecodable<Part>].self,
            from: container,
            forKey: .parts
        ) ?? []
        let parts = wrappers.compactMap(\.value)
        let texts = parts
            .filter { $0.type == "text" }
            .compactMap(\.text)
        let joined = texts.joined(separator: "\n\n")
        let tools = parts.filter { $0.type.hasPrefix("tool") }.count
        guard !joined.isEmpty || tools > 0 else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "assistant message has no text and no tools"
                )
            )
        }
        self.role = role
        self.text = joined
        self.toolCount = tools
    }

    public var isUser: Bool {
        role == "user"
    }

    private static let scopeLineSuffix = ". Answer and order for this project only.\n\n"

    static func removingScopeLine(from text: String) -> String {
        guard text.hasPrefix("Scope: "),
              let suffixRange = text.range(of: scopeLineSuffix)
        else {
            return text
        }
        let head = text[text.startIndex..<suffixRange.lowerBound]
        guard !head.contains("\n") else {
            return text
        }
        return String(text[suffixRange.upperBound...])
    }
}

public struct ConductorSessionView: Decodable, Equatable, Sendable {
    public let session: ConductorSessionEntry
    public let messages: [ConductorMessage]
    public let queuedMessages: [QueuedMessage]
    public let turnInProgress: Bool

    enum CodingKeys: String, CodingKey {
        case messages
        case queuedMessages = "queued_messages"
        case turnInProgress = "turn_in_progress"
    }

    public init(
        session: ConductorSessionEntry,
        messages: [ConductorMessage],
        queuedMessages: [QueuedMessage],
        turnInProgress: Bool
    ) {
        self.session = session
        self.messages = messages
        self.queuedMessages = queuedMessages
        self.turnInProgress = turnInProgress
    }

    public init(from decoder: Decoder) throws {
        session = try ConductorSessionEntry(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let messageWrappers = lenientDecode(
            [FailableDecodable<ConductorMessage>].self,
            from: container,
            forKey: .messages
        ) ?? []
        messages = messageWrappers.compactMap(\.value)
        let queuedWrappers = lenientDecode(
            [FailableDecodable<QueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) ?? []
        queuedMessages = queuedWrappers.compactMap(\.value)
        turnInProgress = container.lenientBool(forKey: .turnInProgress)
    }

    public var id: String {
        session.id
    }

    public var status: String {
        session.status
    }
}

public enum SendOutcome: Equatable, Sendable {
    case started
    case queued([QueuedMessage])
}
