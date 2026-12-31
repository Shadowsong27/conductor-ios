import Foundation

public enum EpicMode: String, Sendable, Equatable, Hashable, Codable {
    case paused
    case standard
    case autopilot
}

public struct EpicChatSnapshot: Decodable, Equatable, Sendable {
    public let agentReady: Bool
    public let session: ConductorSessionEntry?
    public let messages: [CodingMessage]
    public let queuedMessages: [CodingQueuedMessage]
    public let turnInProgress: Bool

    enum CodingKeys: String, CodingKey {
        case agentReady = "agent_ready"
        case session
        case turnInProgress = "turn_in_progress"
    }

    public init(
        agentReady: Bool = true,
        session: ConductorSessionEntry? = nil,
        messages: [CodingMessage] = [],
        queuedMessages: [CodingQueuedMessage] = [],
        turnInProgress: Bool = false
    ) {
        self.agentReady = agentReady
        self.session = session
        self.messages = messages
        self.queuedMessages = queuedMessages
        self.turnInProgress = turnInProgress
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        agentReady = container.lenientBool(forKey: .agentReady, default: true)
        turnInProgress = container.lenientBool(forKey: .turnInProgress)
        if let payload = lenientDecode(SessionPayload.self, from: container, forKey: .session) {
            session = payload.session
            messages = payload.messages
            queuedMessages = payload.queuedMessages
        } else {
            session = nil
            messages = []
            queuedMessages = []
        }
    }
}

private struct SessionPayload: Decodable {
    let session: ConductorSessionEntry
    let messages: [CodingMessage]
    let queuedMessages: [CodingQueuedMessage]

    enum CodingKeys: String, CodingKey {
        case messages
        case queuedMessages = "queued_messages"
    }

    init(from decoder: Decoder) throws {
        session = try ConductorSessionEntry(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let messageWrappers = lenientDecode(
            [FailableDecodable<CodingMessage>].self,
            from: container,
            forKey: .messages
        ) ?? []
        messages = messageWrappers.compactMap(\.value)
        let queuedWrappers = lenientDecode(
            [FailableDecodable<CodingQueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) ?? []
        queuedMessages = queuedWrappers.compactMap(\.value)
    }
}

public struct EpicChatSession: Decodable, Equatable, Sendable {
    public let session: ConductorSessionEntry
    public let messages: [CodingMessage]
    public let queuedMessages: [CodingQueuedMessage]
    public let turnInProgress: Bool

    enum CodingKeys: String, CodingKey {
        case messages
        case queuedMessages = "queued_messages"
        case turnInProgress = "turn_in_progress"
    }

    public init(
        session: ConductorSessionEntry,
        messages: [CodingMessage] = [],
        queuedMessages: [CodingQueuedMessage] = [],
        turnInProgress: Bool = false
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
            [FailableDecodable<CodingMessage>].self,
            from: container,
            forKey: .messages
        ) ?? []
        messages = messageWrappers.compactMap(\.value)
        let queuedWrappers = lenientDecode(
            [FailableDecodable<CodingQueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) ?? []
        queuedMessages = queuedWrappers.compactMap(\.value)
        turnInProgress = container.lenientBool(forKey: .turnInProgress)
    }

    public var id: String {
        session.id
    }
}

public struct EpicDecision: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let question: String
    public let decision: String
    public let rationale: String
    public let status: String
    public let promotedRuleId: String?
    public let overrideDecision: String?
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case question
        case decision
        case rationale
        case status
        case promotedRuleId = "promoted_rule_id"
        case overrideDecision = "override_decision"
        case createdAt = "created_at"
    }

    public init(
        id: String,
        question: String = "",
        decision: String = "",
        rationale: String = "",
        status: String = "active",
        promotedRuleId: String? = nil,
        overrideDecision: String? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.question = question
        self.decision = decision
        self.rationale = rationale
        self.status = status
        self.promotedRuleId = promotedRuleId
        self.overrideDecision = overrideDecision
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        question = container.lenientString(forKey: .question)
        decision = container.lenientString(forKey: .decision)
        rationale = container.lenientString(forKey: .rationale)
        status = trimmedNonEmpty(container.lenientOptionalString(forKey: .status)) ?? "active"
        promotedRuleId = trimmedNonEmpty(container.lenientOptionalString(forKey: .promotedRuleId))
        overrideDecision = trimmedNonEmpty(container.lenientOptionalString(forKey: .overrideDecision))
        createdAt = container.lenientDate(forKey: .createdAt)
    }

    public var isOverridden: Bool {
        status == "overridden"
    }
}

public enum EpicActionKind: String, Sendable, Equatable, Decodable {
    case answer
    case wave
    case decision
    case handoff
}

public struct EpicAction: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let kind: EpicActionKind
    public let at: Date?
    public let itemKey: String?
    public let itemTitle: String?
    public let filed: [String]
    public let redLine: String?
    public let reason: String?
    public let settled: Bool
    public let decision: EpicDecision?
    public let deskDecisionId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case at
        case itemKey = "item_key"
        case itemTitle = "item_title"
        case filed
        case redLine = "red_line"
        case reason
        case settled
        case decision
        case deskDecisionId = "desk_decision_id"
    }

    public init(
        id: String,
        kind: EpicActionKind,
        at: Date? = nil,
        itemKey: String? = nil,
        itemTitle: String? = nil,
        filed: [String] = [],
        redLine: String? = nil,
        reason: String? = nil,
        settled: Bool = false,
        decision: EpicDecision? = nil,
        deskDecisionId: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.at = at
        self.itemKey = itemKey
        self.itemTitle = itemTitle
        self.filed = filed
        self.redLine = redLine
        self.reason = reason
        self.settled = settled
        self.decision = decision
        self.deskDecisionId = deskDecisionId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = trimmedNonEmpty(container.lenientOptionalString(forKey: .id)) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "epic action needs an id"
                )
            )
        }
        let rawKind = container.lenientString(forKey: .kind)
        guard let kind = EpicActionKind(rawValue: rawKind) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "unknown epic action kind"
                )
            )
        }
        self.id = id
        self.kind = kind
        at = container.lenientDate(forKey: .at)
        itemKey = trimmedNonEmpty(container.lenientOptionalString(forKey: .itemKey))
        itemTitle = trimmedNonEmpty(container.lenientOptionalString(forKey: .itemTitle))
        filed = container.lenientStrings(forKey: .filed)
        redLine = trimmedNonEmpty(container.lenientOptionalString(forKey: .redLine))
        reason = trimmedNonEmpty(container.lenientOptionalString(forKey: .reason))
        settled = container.lenientBool(forKey: .settled)
        decision = lenientDecode(EpicDecision.self, from: container, forKey: .decision)
        deskDecisionId = trimmedNonEmpty(container.lenientOptionalString(forKey: .deskDecisionId))
    }
}

public struct EpicActionList: Decodable, Equatable, Sendable {
    public struct Session: Decodable, Equatable, Sendable {
        public let id: String
        public let turns: Int

        enum CodingKeys: String, CodingKey {
            case id
            case turns
        }

        public init(id: String, turns: Int = 0) {
            self.id = id
            self.turns = turns
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            turns = container.lenientInt(forKey: .turns)
        }
    }

    public let session: Session?
    public let turnInProgress: Bool
    public let truncated: Bool
    public let actions: [EpicAction]

    enum CodingKeys: String, CodingKey {
        case session
        case turnInProgress = "turn_in_progress"
        case truncated
        case actions
    }

    public init(
        session: Session? = nil,
        turnInProgress: Bool = false,
        truncated: Bool = false,
        actions: [EpicAction] = []
    ) {
        self.session = session
        self.turnInProgress = turnInProgress
        self.truncated = truncated
        self.actions = actions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        session = lenientDecode(Session.self, from: container, forKey: .session)
        turnInProgress = container.lenientBool(forKey: .turnInProgress)
        truncated = container.lenientBool(forKey: .truncated)
        let wrappers = lenientDecode(
            [FailableDecodable<EpicAction>].self,
            from: container,
            forKey: .actions
        ) ?? []
        actions = wrappers.compactMap(\.value)
    }
}

public struct EpicPolicy: Decodable, Equatable, Sendable {
    public let epicMode: EpicMode
    public let revision: Int
    public let uiDesignBoard: String
    public let releaseCloseout: String
    public let northStarBrief: String?
    public let guardrails: [String]

    enum CodingKeys: String, CodingKey {
        case epicMode = "epic_mode"
        case revision
        case autoDrivePolicy = "auto_drive_policy"
    }

    private struct PolicyBody: Decodable {
        let uiDesignBoard: String?
        let releaseCloseout: String?
        let northStarBrief: String?
        let guardrails: [String]

        enum CodingKeys: String, CodingKey {
            case uiDesignBoard = "ui_design_board"
            case releaseCloseout = "release_closeout"
            case northStarBrief = "north_star_brief"
            case guardrails
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            uiDesignBoard = trimmedNonEmpty(container.lenientOptionalString(forKey: .uiDesignBoard))
            releaseCloseout = trimmedNonEmpty(container.lenientOptionalString(forKey: .releaseCloseout))
            northStarBrief = container.lenientOptionalString(forKey: .northStarBrief)
            guardrails = container.lenientStrings(forKey: .guardrails)
        }
    }

    public init(
        epicMode: EpicMode = .paused,
        revision: Int = 0,
        uiDesignBoard: String = "required",
        releaseCloseout: String = "manual",
        northStarBrief: String? = nil,
        guardrails: [String] = []
    ) {
        self.epicMode = epicMode
        self.revision = revision
        self.uiDesignBoard = uiDesignBoard
        self.releaseCloseout = releaseCloseout
        self.northStarBrief = northStarBrief
        self.guardrails = guardrails
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        epicMode = trimmedNonEmpty(container.lenientOptionalString(forKey: .epicMode))
            .flatMap(EpicMode.init(rawValue:)) ?? .paused
        revision = container.lenientInt(forKey: .revision)
        let body = lenientDecode(PolicyBody.self, from: container, forKey: .autoDrivePolicy)
        uiDesignBoard = body?.uiDesignBoard ?? "required"
        releaseCloseout = body?.releaseCloseout ?? "manual"
        northStarBrief = body?.northStarBrief
        guardrails = body?.guardrails ?? []
    }

    public var hasNorthStarBrief: Bool {
        trimmedNonEmpty(northStarBrief) != nil
    }
}

public struct EpicPromotion: Decodable, Equatable, Sendable {
    public let id: String
    public let decisionId: String
    public let text: String

    enum CodingKeys: String, CodingKey {
        case id
        case decisionId = "decision_id"
        case text
    }

    public init(id: String, decisionId: String, text: String) {
        self.id = id
        self.decisionId = decisionId
        self.text = text
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        decisionId = container.lenientString(forKey: .decisionId)
        text = container.lenientString(forKey: .text)
    }
}

public enum EpicSendOutcome: Equatable, Sendable {
    case started
    case queued([CodingQueuedMessage])
}
