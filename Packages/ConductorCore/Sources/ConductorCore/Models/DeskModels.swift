import Foundation

public struct DeskDecisionList: Decodable, Equatable, Sendable {
    public let filterLive: Bool
    public let awaitingBrief: Int
    public let decisions: [DeskDecision]

    enum CodingKeys: String, CodingKey {
        case filterLive = "filter_live"
        case awaitingBrief = "awaiting_brief"
        case decisions
    }

    public init(
        filterLive: Bool = false,
        awaitingBrief: Int = 0,
        decisions: [DeskDecision]
    ) {
        self.filterLive = filterLive
        self.awaitingBrief = awaitingBrief
        self.decisions = decisions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        filterLive = container.lenientBool(forKey: .filterLive)
        awaitingBrief = container.lenientInt(forKey: .awaitingBrief)
        decisions = try container.decode([DeskDecision].self, forKey: .decisions)
    }
}

public struct DeskForegroundList: Decodable, Equatable, Sendable {
    public let foreground: [DeskDecision]

    enum CodingKeys: String, CodingKey {
        case foreground
    }

    public init(foreground: [DeskDecision]) {
        self.foreground = foreground
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        foreground = try container.decode([DeskDecision].self, forKey: .foreground)
    }
}

/// The epic a Desk decision belongs to (the row's `epic` brief). Lenient like Web `parseBrief`:
/// a missing or blank `id` or `title` makes the whole ref absent.
public struct DeskEpicRef: Decodable, Equatable, Sendable {
    public let id: String
    public let key: String?
    public let title: String

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case title
    }

    public init(id: String, key: String?, title: String) {
        self.id = id
        self.key = key
        self.title = title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = trimmedNonEmpty(container.lenientOptionalString(forKey: .id)),
              let title = trimmedNonEmpty(container.lenientOptionalString(forKey: .title))
        else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "epic is missing id or title"
                )
            )
        }
        self.id = id
        self.title = title
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
    }
}

public struct DeskDecision: Decodable, Equatable, Sendable {
    public let id: String
    public let kind: String
    public let cardKind: String
    public let context: String?
    public let brief: DeskBrief?
    public let options: [DeskOption]
    public let recommendation: DeskRecommendation?
    public let projectKey: String?
    public let members: [DeskMember]
    public let oldestFiledAt: Date?
    public let chat: DeskDecisionChat?
    public let epic: DeskEpicRef?

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case cardKind = "card_kind"
        case context
        case brief
        case options
        case recommendation
        case project
        case members
        case oldestFiledAt = "oldest_filed_at"
        case chat
        case epic
    }

    private struct ProjectRef: Decodable {
        let key: String?

        enum CodingKeys: String, CodingKey {
            case key
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        }
    }

    public init(
        id: String,
        kind: String,
        cardKind: String,
        context: String?,
        brief: DeskBrief?,
        options: [DeskOption],
        recommendation: DeskRecommendation?,
        projectKey: String?,
        members: [DeskMember],
        oldestFiledAt: Date?,
        chat: DeskDecisionChat?,
        epic: DeskEpicRef? = nil
    ) {
        self.id = id
        self.kind = kind
        self.cardKind = cardKind
        self.context = context
        self.brief = brief
        self.options = options
        self.recommendation = recommendation
        self.projectKey = projectKey
        self.members = members
        self.oldestFiledAt = oldestFiledAt
        self.chat = chat
        self.epic = epic
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        kind = container.lenientString(forKey: .kind)
        cardKind = container.lenientString(forKey: .cardKind)
        context = trimmedNonEmpty(container.lenientOptionalString(forKey: .context))
        brief = lenientDecode(DeskBrief.self, from: container, forKey: .brief)
        options = try container.decodeIfPresent([DeskOption].self, forKey: .options) ?? []
        recommendation = lenientDecode(DeskRecommendation.self, from: container, forKey: .recommendation)
        let project = lenientDecode(ProjectRef.self, from: container, forKey: .project)
        projectKey = project?.key
        members = try container.decodeIfPresent([DeskMember].self, forKey: .members) ?? []
        oldestFiledAt = container.lenientDate(forKey: .oldestFiledAt)
        chat = lenientDecode(DeskDecisionChat.self, from: container, forKey: .chat)
        epic = lenientDecode(DeskEpicRef.self, from: container, forKey: .epic)
    }

    public var title: String {
        if let question = trimmedNonEmpty(brief?.ask.question) {
            return question
        }
        if let question = trimmedNonEmpty(members.first?.question) {
            return question
        }
        if let context = trimmedNonEmpty(context) {
            return context
        }
        if let itemTitle = trimmedNonEmpty(members.first?.itemTitle) {
            return itemTitle
        }
        return "Decision"
    }
}

public struct DeskBrief: Decodable, Equatable, Sendable {
    public struct Context: Decodable, Equatable, Sendable {
        public let lead: String
        public let bullets: [String]

        enum CodingKeys: String, CodingKey {
            case lead
            case bullets
        }

        public init(lead: String, bullets: [String]) {
            self.lead = lead
            self.bullets = bullets
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            lead = container.lenientString(forKey: .lead)
            bullets = container.lenientStrings(forKey: .bullets)
        }
    }

    public struct Ask: Decodable, Equatable, Sendable {
        public let question: String
        public let bullets: [String]

        enum CodingKeys: String, CodingKey {
            case question
            case bullets
        }

        public init(question: String, bullets: [String]) {
            self.question = question
            self.bullets = bullets
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            question = container.lenientString(forKey: .question)
            bullets = container.lenientStrings(forKey: .bullets)
        }
    }

    public let context: Context
    public let ask: Ask
    public let steps: [DeskStep]

    enum CodingKeys: String, CodingKey {
        case context
        case ask
        case steps
    }

    public init(context: Context, ask: Ask, steps: [DeskStep]) {
        self.context = context
        self.ask = ask
        self.steps = steps
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let context = try container.decodeIfPresent(Context.self, forKey: .context),
              let ask = try container.decodeIfPresent(Ask.self, forKey: .ask)
        else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "brief is missing context or ask"
                )
            )
        }
        self.context = context
        self.ask = ask
        steps = lenientDecode([DeskStep].self, from: container, forKey: .steps) ?? []
    }
}

public struct DeskStep: Decodable, Equatable, Sendable {
    public let text: String
    public let cmd: String?

    enum CodingKeys: String, CodingKey {
        case text
        case cmd
    }

    public init(text: String, cmd: String?) {
        self.text = text
        self.cmd = cmd
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = container.lenientString(forKey: .text)
        cmd = trimmedNonEmpty(container.lenientOptionalString(forKey: .cmd))
    }
}

public struct DeskOption: Decodable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let consequences: [String]

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case consequences
    }

    public init(id: String, label: String, consequences: [String]) {
        self.id = id
        self.label = label
        self.consequences = consequences
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        label = container.lenientString(forKey: .label)
        consequences = container.lenientStrings(forKey: .consequences)
    }
}

public struct DeskRecommendation: Decodable, Equatable, Sendable {
    public let optionId: String
    public let why: String?

    public init(optionId: String, why: String?) {
        self.optionId = optionId
        self.why = why
    }

    private enum CodingKeys: String, CodingKey {
        case optionId = "option_id"
        case why
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let bare = try? single.decode(String.self),
           let optionId = trimmedNonEmpty(bare) {
            self.optionId = optionId
            self.why = nil
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        optionId = try container.decode(String.self, forKey: .optionId)
        why = trimmedNonEmpty(container.lenientOptionalString(forKey: .why))
    }
}

public struct DeskMember: Decodable, Equatable, Sendable {
    public let escalationId: String?
    public let question: String
    public let itemKey: String?
    public let itemTitle: String?
    public let gateKind: String?

    enum CodingKeys: String, CodingKey {
        case escalationId = "escalation_id"
        case question
        case item
        case gate
    }

    private struct Item: Decodable {
        let key: String?
        let title: String?
        let goal: String?

        enum CodingKeys: String, CodingKey {
            case key
            case title
            case goal
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
            title = trimmedNonEmpty(container.lenientOptionalString(forKey: .title))
            goal = trimmedNonEmpty(container.lenientOptionalString(forKey: .goal))
        }
    }

    private struct Gate: Decodable {
        let kind: String?

        enum CodingKeys: String, CodingKey {
            case kind
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = trimmedNonEmpty(container.lenientOptionalString(forKey: .kind))
        }
    }

    public init(
        escalationId: String?,
        question: String,
        itemKey: String?,
        itemTitle: String?,
        gateKind: String?
    ) {
        self.escalationId = escalationId
        self.question = question
        self.itemKey = itemKey
        self.itemTitle = itemTitle
        self.gateKind = gateKind
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        escalationId = trimmedNonEmpty(container.lenientOptionalString(forKey: .escalationId))
        question = container.lenientString(forKey: .question)
        let item = lenientDecode(Item.self, from: container, forKey: .item)
        itemKey = item?.key
        itemTitle = item?.title
        let gate = lenientDecode(Gate.self, from: container, forKey: .gate)
        gateKind = gate?.kind
    }
}

public struct DeskDecisionChat: Decodable, Equatable, Sendable {
    public let sessionId: String
    public let lastMessageAt: Date?
    public let messages: Int
    public let turns: Int
    public let turnInProgress: Bool

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case lastMessageAt = "last_message_at"
        case messages
        case turns
        case turnInProgress = "turn_in_progress"
    }

    public init(
        sessionId: String,
        lastMessageAt: Date?,
        messages: Int,
        turns: Int,
        turnInProgress: Bool
    ) {
        self.sessionId = sessionId
        self.lastMessageAt = lastMessageAt
        self.messages = messages
        self.turns = turns
        self.turnInProgress = turnInProgress
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try container.decode(String.self, forKey: .sessionId)
        lastMessageAt = container.lenientDate(forKey: .lastMessageAt)
        messages = container.lenientInt(forKey: .messages)
        turns = container.lenientInt(forKey: .turns)
        turnInProgress = container.lenientBool(forKey: .turnInProgress)
    }
}
