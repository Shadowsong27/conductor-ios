import Foundation

public enum CodingHarness: Sendable, Equatable, Hashable, Codable {
    case claude
    case agy
    case codex
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "claude":
            self = .claude
        case "agy":
            self = .agy
        case "codex":
            self = .codex
        default:
            self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .claude: return "claude"
        case .agy: return "agy"
        case .codex: return "codex"
        case .unknown(let value): return value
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

public enum CodingMode: Sendable, Equatable, Hashable, Codable {
    case build
    case plan

    public init(rawValue: String) {
        self = rawValue == "plan" ? .plan : .build
    }

    public var rawValue: String {
        switch self {
        case .build: return "build"
        case .plan: return "plan"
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

public enum CodingChatStatus: Sendable, Equatable, Hashable, Codable {
    case idle
    case running
    case closed
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "idle":
            self = .idle
        case "running":
            self = .running
        case "closed":
            self = .closed
        default:
            self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .idle: return "idle"
        case .running: return "running"
        case .closed: return "closed"
        case .unknown(let value): return value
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

public struct CodingActiveTurn: Sendable, Equatable, Decodable {
    public let turnId: String
    public let state: String
    public let startedAt: Date?
    public let streamPath: String

    enum CodingKeys: String, CodingKey {
        case turnId = "turn_id"
        case state
        case startedAt = "started_at"
        case streamPath = "stream"
        case streamPathFallback = "stream_path"
    }

    public init(
        turnId: String,
        state: String = "",
        startedAt: Date? = nil,
        streamPath: String = ""
    ) {
        self.turnId = turnId
        self.state = state
        self.startedAt = startedAt
        self.streamPath = streamPath
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        turnId = container.lenientString(forKey: .turnId)
        state = container.lenientString(forKey: .state)
        startedAt = container.lenientDate(forKey: .startedAt)
        let primary = container.lenientOptionalString(forKey: .streamPath)
        if let primary, !primary.isEmpty {
            streamPath = primary
        } else {
            streamPath = container.lenientString(forKey: .streamPathFallback)
        }
    }
}

public struct CodingChatUsage: Sendable, Equatable, Decodable {
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let costUSD: Double?
    public let contextTokens: Int?
    public let contextWindow: Int?

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheReadTokens = "cache_read_tokens"
        case cacheWriteTokens = "cache_write_tokens"
        case costUSD = "cost_usd"
        case contextTokens = "context_tokens"
        case contextWindow = "context_window"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = container.lenientInt(forKey: .inputTokens)
        outputTokens = container.lenientInt(forKey: .outputTokens)
        cacheReadTokens = container.lenientInt(forKey: .cacheReadTokens)
        cacheWriteTokens = container.lenientInt(forKey: .cacheWriteTokens)
        costUSD = lenientDecode(Double.self, from: container, forKey: .costUSD)
        contextTokens = lenientDecode(Int.self, from: container, forKey: .contextTokens)
        contextWindow = lenientDecode(Int.self, from: container, forKey: .contextWindow)
    }

    public var contextFraction: Double? {
        guard let tokens = contextTokens,
              let window = contextWindow,
              tokens >= 0,
              window > 0
        else {
            return nil
        }
        return min(1, Double(tokens) / Double(window))
    }

    public var contextPercent: Int? {
        guard let fraction = contextFraction else {
            return nil
        }
        return Int((fraction * 100).rounded())
    }

    public var cacheHitPercent: Int? {
        let total = inputTokens + cacheReadTokens + cacheWriteTokens
        guard total > 0 else {
            return nil
        }
        return Int((Double(cacheReadTokens) / Double(total) * 100).rounded())
    }
}

public struct CodingQueuedMessage: Sendable, Equatable, Decodable {
    public let id: String
    public let text: String
    public let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case text
        case createdAt = "created_at"
    }

    public init(id: String, text: String, createdAt: Date? = nil) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = trimmedNonEmpty(container.lenientOptionalString(forKey: .id)),
              let text = trimmedNonEmpty(container.lenientOptionalString(forKey: .text))
        else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "queued message needs id and text"
                )
            )
        }
        self.id = id
        self.text = text
        self.createdAt = container.lenientDate(forKey: .createdAt)
    }
}

public enum CodingTurnSendResult: Sendable, Equatable, Decodable {
    case started(CodingTurnStarted)
    case queued(queued: CodingQueuedMessage?, queue: [CodingQueuedMessage])

    enum CodingKeys: String, CodingKey {
        case state
        case queuedMessage = "queued_message"
        case queuedMessages = "queued_messages"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let state = container.lenientString(forKey: .state)
        if state == "queued" {
            let queuedMessage = lenientDecode(
                CodingQueuedMessage.self,
                from: container,
                forKey: .queuedMessage
            )
            let wrappers = lenientDecode(
                [FailableDecodable<CodingQueuedMessage>].self,
                from: container,
                forKey: .queuedMessages
            ) ?? []
            self = .queued(queued: queuedMessage, queue: wrappers.compactMap(\.value))
        } else {
            self = .started(try CodingTurnStarted(from: decoder))
        }
    }
}

public struct CodingChatSummary: Sendable, Equatable, Decodable {
    public let id: String
    public let label: String
    public let harness: CodingHarness
    public let model: String
    public let effort: String
    public let mode: CodingMode
    public let repoId: String?
    public let cwd: String
    public let worktreePath: String?
    public let branch: String?
    public let isolated: Bool
    public let buildAllowed: Bool
    public let sessionId: String?
    public let status: CodingChatStatus
    public let lastPreview: String?
    public let turns: Int
    public let usage: CodingChatUsage?
    public let createdAt: Date?
    public let updatedAt: Date?
    public let lastTurnAt: Date?
    public let closedAt: Date?
    public var activeTurn: CodingActiveTurn?

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case harness
        case model
        case effort
        case mode
        case repoId = "repo_id"
        case cwd
        case worktreePath = "worktree_path"
        case branch
        case isolated
        case buildAllowed = "build_allowed"
        case sessionId = "session_id"
        case status
        case lastPreview = "last_preview"
        case turns
        case usage
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case lastTurnAt = "last_turn_at"
        case closedAt = "closed_at"
        case activeTurn = "active_turn"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        label = container.lenientString(forKey: .label)
        harness = CodingHarness(rawValue: container.lenientString(forKey: .harness))
        model = container.lenientString(forKey: .model)
        effort = container.lenientString(forKey: .effort)
        mode = CodingMode(rawValue: container.lenientString(forKey: .mode))
        repoId = container.lenientOptionalString(forKey: .repoId)
        cwd = container.lenientString(forKey: .cwd)
        worktreePath = container.lenientOptionalString(forKey: .worktreePath)
        branch = container.lenientOptionalString(forKey: .branch)
        isolated = container.lenientBool(forKey: .isolated)
        buildAllowed = container.lenientBool(forKey: .buildAllowed)
        sessionId = container.lenientOptionalString(forKey: .sessionId)
        status = CodingChatStatus(rawValue: container.lenientString(forKey: .status))
        lastPreview = container.lenientOptionalString(forKey: .lastPreview)
        turns = container.lenientInt(forKey: .turns)
        usage = lenientDecode(CodingChatUsage.self, from: container, forKey: .usage)
        createdAt = container.lenientDate(forKey: .createdAt)
        updatedAt = container.lenientDate(forKey: .updatedAt)
        lastTurnAt = container.lenientDate(forKey: .lastTurnAt)
        closedAt = container.lenientDate(forKey: .closedAt)
        activeTurn = lenientDecode(CodingActiveTurn.self, from: container, forKey: .activeTurn)
    }
}

public struct CodingChatView: Sendable, Equatable, Decodable {
    public let summary: CodingChatSummary
    public let messages: [CodingMessage]
    public let error: String?
    public let options: CodingChatOptions?
    public let queuedMessages: [CodingQueuedMessage]

    public var id: String { summary.id }
    public var label: String { summary.label }
    public var harness: CodingHarness { summary.harness }
    public var model: String { summary.model }
    public var effort: String { summary.effort }
    public var mode: CodingMode { summary.mode }
    public var repoId: String? { summary.repoId }
    public var cwd: String { summary.cwd }
    public var worktreePath: String? { summary.worktreePath }
    public var branch: String? { summary.branch }
    public var isolated: Bool { summary.isolated }
    public var buildAllowed: Bool { summary.buildAllowed }
    public var sessionId: String? { summary.sessionId }
    public var status: CodingChatStatus { summary.status }
    public var lastPreview: String? { summary.lastPreview }
    public var turns: Int { summary.turns }
    public var usage: CodingChatUsage? { summary.usage }
    public var createdAt: Date? { summary.createdAt }
    public var updatedAt: Date? { summary.updatedAt }
    public var lastTurnAt: Date? { summary.lastTurnAt }
    public var closedAt: Date? { summary.closedAt }
    public var activeTurn: CodingActiveTurn? { summary.activeTurn }

    enum CodingKeys: String, CodingKey {
        case messages
        case error
        case options
        case queuedMessages = "queued_messages"
    }

    public init(from decoder: Decoder) throws {
        summary = try CodingChatSummary(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let messageWrappers = lenientDecode(
            [FailableDecodable<CodingMessage>].self,
            from: container,
            forKey: .messages
        ) ?? []
        messages = messageWrappers.compactMap(\.value)
        error = Self.decodeError(from: container)
        options = lenientDecode(CodingChatOptions.self, from: container, forKey: .options)
        let queuedWrappers = lenientDecode(
            [FailableDecodable<CodingQueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) ?? []
        queuedMessages = queuedWrappers.compactMap(\.value)
    }

    private static func decodeError(
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> String? {
        if let text = trimmedNonEmpty(container.lenientOptionalString(forKey: .error)) {
            return text
        }
        guard let body = lenientDecode(
            CodingErrorBody.self,
            from: container,
            forKey: .error
        ) else {
            return nil
        }
        return trimmedNonEmpty(body.message)
            ?? trimmedNonEmpty(body.reason)
            ?? trimmedNonEmpty(body.code)
    }
}

private struct CodingErrorBody: Decodable {
    let code: String?
    let message: String?
    let reason: String?

    enum CodingKeys: String, CodingKey {
        case code
        case message
        case reason
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = container.lenientOptionalString(forKey: .code)
        message = container.lenientOptionalString(forKey: .message)
        reason = container.lenientOptionalString(forKey: .reason)
    }
}

public struct ExternalCodingSession: Sendable, Equatable, Decodable {
    public let sessionId: String
    public let harness: CodingHarness
    public let title: String
    public let cwd: String?
    public let updatedAt: Date
    public let inHerdr: Bool
    public let codingChatId: String?

    enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case harness
        case title
        case cwd
        case updatedAt = "updated_at"
        case inHerdr = "in_herdr"
        case codingChatId = "coding_chat_id"
    }

    public init(
        sessionId: String,
        harness: CodingHarness,
        title: String,
        cwd: String? = nil,
        updatedAt: Date,
        inHerdr: Bool = false,
        codingChatId: String? = nil
    ) {
        self.sessionId = sessionId
        self.harness = harness
        self.title = title
        self.cwd = cwd
        self.updatedAt = updatedAt
        self.inHerdr = inHerdr
        self.codingChatId = codingChatId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionId = try container.decode(String.self, forKey: .sessionId)
        harness = CodingHarness(rawValue: container.lenientString(forKey: .harness))
        title = container.lenientString(forKey: .title)
        cwd = container.lenientOptionalString(forKey: .cwd)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        inHerdr = container.lenientBool(forKey: .inHerdr)
        codingChatId = container.lenientOptionalString(forKey: .codingChatId)
    }
}

public struct CodingMessage: Sendable, Equatable, Decodable {
    public let role: String
    public let text: String
    public let parts: [CodingPart]
    public let createdAt: Date?
    public let imported: Bool

    public var isUser: Bool { role == "user" }
    public var isAssistant: Bool { role == "assistant" }

    enum CodingKeys: String, CodingKey {
        case role
        case text
        case operatorText
        case parts
        case createdAt
        case imported
    }

    public init(
        role: String,
        text: String = "",
        parts: [CodingPart] = [],
        createdAt: Date? = nil,
        imported: Bool = false
    ) {
        self.role = role
        self.text = text
        self.parts = parts
        self.createdAt = createdAt
        self.imported = imported
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        role = try container.decode(String.self, forKey: .role)
        let partWrappers = lenientDecode(
            [FailableDecodable<CodingPart>].self,
            from: container,
            forKey: .parts
        ) ?? []
        let decodedParts = partWrappers.compactMap(\.value)
        parts = decodedParts
        if role == "user" {
            let operatorText = container.lenientString(forKey: .operatorText)
            let plainText = container.lenientString(forKey: .text)
            text = trimmedNonEmpty(operatorText) ?? plainText
        } else {
            text = decodedParts.compactMap { part in
                if case .text(let value) = part {
                    return value
                }
                return nil
            }.joined()
        }
        createdAt = container.lenientDate(forKey: .createdAt)
        imported = container.lenientBool(forKey: .imported)
    }
}

public enum CodingPart: Sendable, Equatable, Decodable {
    case text(String)
    case tool(CodingToolCall)
    case compact(trigger: String)

    enum CodingKeys: String, CodingKey {
        case type
        case text
        case trigger
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = container.lenientString(forKey: .type)
        switch type {
        case "text":
            self = .text(container.lenientString(forKey: .text))
        case "tool":
            self = .tool(try CodingToolCall(from: decoder))
        case "compact":
            self = .compact(trigger: container.lenientString(forKey: .trigger))
        default:
            throw DecodingError.dataCorrupted(
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "unknown coding part type"
                )
            )
        }
    }
}

public struct CodingToolCall: Sendable, Equatable, Decodable {
    public let id: String
    public let name: String
    public let path: String?
    public let isError: Bool
    public let isFinished: Bool
    public let inputSummary: String
    public let resultChars: Int?
    public let inputText: String?
    public let resultText: String?

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case path
        case isError
        case isFinished
        case inputSummary
        case resultChars
        case inputText
        case resultText
        case card
        case input
    }

    public init(
        id: String,
        name: String,
        path: String? = nil,
        isError: Bool = false,
        isFinished: Bool = false,
        inputSummary: String = "",
        resultChars: Int? = nil,
        inputText: String? = nil,
        resultText: String? = nil
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.isError = isError
        self.isFinished = isFinished
        self.inputSummary = inputSummary
        self.resultChars = resultChars
        self.inputText = inputText
        self.resultText = resultText
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.lenientString(forKey: .id)
        name = container.lenientString(forKey: .name)
        path = container.lenientOptionalString(forKey: .path)
        isError = container.lenientBool(forKey: .isError)
        // A tool part in a stored transcript row is complete: the row is written at turn end.
        isFinished = container.lenientBool(forKey: .isFinished, default: true)
        resultChars = lenientDecode(Int.self, from: container, forKey: .resultChars)
        inputText = container.lenientOptionalString(forKey: .inputText)
        resultText = container.lenientOptionalString(forKey: .resultText)
        let card = lenientDecode([String: String].self, from: container, forKey: .card)
        let rawInput = lenientDecode(
            [String: FailableDecodable<JSONScalar>].self,
            from: container,
            forKey: .input
        )
        let input = rawInput?.reduce(into: [String: String]()) { result, entry in
            if let value = entry.value.value?.stringValue {
                result[entry.key] = value
            }
        } ?? [:]
        let existingSummary = container.lenientString(forKey: .inputSummary)
        inputSummary = trimmedNonEmpty(existingSummary)
            ?? CodingToolCall.summary(card: card, input: input)
    }

    private static func summary(card: [String: String]?, input: [String: String]) -> String {
        if let card {
            let preferredKeys = [
                "title", "summary", "label", "brief", "why", "prompt", "command",
            ]
            for key in preferredKeys {
                if let value = trimmedNonEmpty(card[key]) {
                    return value
                }
            }
            for key in card.keys.sorted() {
                if let value = trimmedNonEmpty(card[key]) {
                    return value
                }
            }
        }
        for key in ["command", "file_path", "path", "pattern", "url"] {
            if let value = trimmedNonEmpty(input[key]) {
                return value
            }
        }
        return ""
    }
}

private struct JSONScalar: Decodable {
    let stringValue: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            stringValue = text
        } else if let flag = try? container.decode(Bool.self) {
            stringValue = flag ? "true" : "false"
        } else if let integer = try? container.decode(Int.self) {
            stringValue = String(integer)
        } else if let double = try? container.decode(Double.self) {
            stringValue = String(double)
        } else {
            stringValue = nil
        }
    }
}

public struct CodingModelOption: Sendable, Equatable, Hashable, Decodable {
    public let model: String
    public let efforts: [String]

    enum CodingKeys: String, CodingKey {
        case model
        case efforts
    }

    public init(model: String, efforts: [String]) {
        self.model = model
        self.efforts = efforts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        model = container.lenientString(forKey: .model)
        efforts = container.lenientStrings(forKey: .efforts)
    }
}

public struct CodingHarnessOption: Sendable, Equatable, Decodable {
    public let harness: CodingHarness
    public let chatReady: Bool
    public let models: [CodingModelOption]

    enum CodingKeys: String, CodingKey {
        case harness
        case chatReady = "chat_ready"
        case models
    }

    public init(harness: CodingHarness, chatReady: Bool, models: [CodingModelOption]) {
        self.harness = harness
        self.chatReady = chatReady
        self.models = models
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        harness = CodingHarness(rawValue: container.lenientString(forKey: .harness))
        chatReady = container.lenientBool(forKey: .chatReady)
        let modelWrappers = lenientDecode(
            [FailableDecodable<CodingModelOption>].self,
            from: container,
            forKey: .models
        ) ?? []
        models = modelWrappers.compactMap(\.value)
    }
}

public struct CodingChatOptions: Sendable, Equatable, Decodable {
    public let harnesses: [CodingHarnessOption]
    public let defaultHarness: String?
    public let defaultModel: String?
    public let defaultEffort: String?

    enum CodingKeys: String, CodingKey {
        case harnesses
        case defaultHarness = "default_harness"
        case defaultModel = "default_model"
        case defaultEffort = "default_effort"
    }

    public init(
        harnesses: [CodingHarnessOption],
        defaultHarness: String? = nil,
        defaultModel: String? = nil,
        defaultEffort: String? = nil
    ) {
        self.harnesses = harnesses
        self.defaultHarness = defaultHarness
        self.defaultModel = defaultModel
        self.defaultEffort = defaultEffort
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let wrappers = lenientDecode(
            [FailableDecodable<CodingHarnessOption>].self,
            from: container,
            forKey: .harnesses
        ) ?? []
        harnesses = wrappers.compactMap(\.value)
        defaultHarness = trimmedNonEmpty(container.lenientOptionalString(forKey: .defaultHarness))
        defaultModel = trimmedNonEmpty(container.lenientOptionalString(forKey: .defaultModel))
        defaultEffort = trimmedNonEmpty(container.lenientOptionalString(forKey: .defaultEffort))
    }

    public func option(for harness: CodingHarness) -> CodingHarnessOption? {
        harnesses.first { $0.harness == harness }
    }
}

public struct CodingChatCreate: Sendable, Equatable, Encodable {
    public let label: String?
    public let harness: CodingHarness
    public let model: String?
    public let effort: String?
    public let mode: CodingMode?
    public let repoId: String?
    public let cwd: String?
    public let worktree: Bool?
    public let resumeSessionId: String?

    enum CodingKeys: String, CodingKey {
        case label
        case harness
        case model
        case effort
        case mode
        case repoId = "repo_id"
        case cwd
        case worktree
        case resumeSessionId = "resume_session_id"
    }

    public init(
        label: String? = nil,
        harness: CodingHarness,
        model: String? = nil,
        effort: String? = nil,
        mode: CodingMode? = nil,
        repoId: String? = nil,
        cwd: String? = nil,
        worktree: Bool? = nil,
        resumeSessionId: String? = nil
    ) {
        self.label = label
        self.harness = harness
        self.model = model
        self.effort = effort
        self.mode = mode
        self.repoId = repoId
        self.cwd = cwd
        self.worktree = worktree
        self.resumeSessionId = resumeSessionId
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(label, forKey: .label)
        try container.encode(harness, forKey: .harness)
        try container.encodeIfPresent(model, forKey: .model)
        try container.encodeIfPresent(effort, forKey: .effort)
        try container.encodeIfPresent(mode, forKey: .mode)
        try container.encodeIfPresent(repoId, forKey: .repoId)
        try container.encodeIfPresent(cwd, forKey: .cwd)
        try container.encodeIfPresent(worktree, forKey: .worktree)
        try container.encodeIfPresent(resumeSessionId, forKey: .resumeSessionId)
    }
}

public struct CodingTurnRequest: Sendable, Equatable, Encodable {
    public let message: String
    public let model: String?
    public let effort: String?
    public let mode: CodingMode?

    enum CodingKeys: String, CodingKey {
        case message
        case model
        case effort
        case mode
    }

    public init(
        message: String,
        model: String? = nil,
        effort: String? = nil,
        mode: CodingMode? = nil
    ) {
        self.message = message
        self.model = model
        self.effort = effort
        self.mode = mode
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(message, forKey: .message)
        try container.encodeIfPresent(model, forKey: .model)
        try container.encodeIfPresent(effort, forKey: .effort)
        try container.encodeIfPresent(mode, forKey: .mode)
    }
}

public struct CodingTurnStarted: Sendable, Equatable, Decodable {
    public let turnId: String
    public let chatId: String?
    public let state: String
    public let streamPath: String

    enum CodingKeys: String, CodingKey {
        case turnId = "turn_id"
        case chatId = "chat_id"
        case state
        case streamPath = "stream"
        case streamPathFallback = "stream_path"
    }

    public init(
        turnId: String,
        chatId: String? = nil,
        state: String = "",
        streamPath: String = ""
    ) {
        self.turnId = turnId
        self.chatId = chatId
        self.state = state
        self.streamPath = streamPath
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        turnId = container.lenientString(forKey: .turnId)
        chatId = container.lenientOptionalString(forKey: .chatId)
        state = container.lenientString(forKey: .state)
        let primary = container.lenientOptionalString(forKey: .streamPath)
        if let primary, !primary.isEmpty {
            streamPath = primary
        } else {
            streamPath = container.lenientString(forKey: .streamPathFallback)
        }
    }
}
