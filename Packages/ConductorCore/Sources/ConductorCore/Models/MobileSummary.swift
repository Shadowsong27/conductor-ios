import Foundation

public struct MobileServer: Codable, Sendable, Equatable {
    public let daemonVersion: String
    public let authRequired: Bool
    public let chatEngineConnected: Bool
    public let chatEngineName: String?

    enum CodingKeys: String, CodingKey {
        case daemonVersion = "daemon_version"
        case authRequired = "auth_required"
        case chatEngineConnected = "chat_engine_connected"
        case chatEngineName = "chat_engine_name"
    }

    public init(
        daemonVersion: String,
        authRequired: Bool,
        chatEngineConnected: Bool,
        chatEngineName: String?
    ) {
        self.daemonVersion = daemonVersion
        self.authRequired = authRequired
        self.chatEngineConnected = chatEngineConnected
        self.chatEngineName = chatEngineName
    }
}

public struct MobileCounts: Codable, Sendable, Equatable {
    public let deskWaiting: Int
    public let runningRuns: Int
    public let terminalsRunning: Int
    public let terminalsNeedsYou: Int
    public let terminalsWorking: Int

    enum CodingKeys: String, CodingKey {
        case deskWaiting = "desk_waiting"
        case runningRuns = "running_runs"
        case terminalsRunning = "terminals_running"
        case terminalsNeedsYou = "terminals_needs_you"
        case terminalsWorking = "terminals_working"
    }

    public init(
        deskWaiting: Int,
        runningRuns: Int,
        terminalsRunning: Int,
        terminalsNeedsYou: Int,
        terminalsWorking: Int
    ) {
        self.deskWaiting = deskWaiting
        self.runningRuns = runningRuns
        self.terminalsRunning = terminalsRunning
        self.terminalsNeedsYou = terminalsNeedsYou
        self.terminalsWorking = terminalsWorking
    }
}

public struct MobileDeskDecision: Codable, Sendable, Equatable {
    public let id: String
    public let kind: String
    public let cardKind: String
    public let title: String
    public let epicKey: String?
    public let projectKey: String?
    public let score: Double
    public let oldestFiledAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case cardKind = "card_kind"
        case title
        case epicKey = "epic_key"
        case projectKey = "project_key"
        case score
        case oldestFiledAt = "oldest_filed_at"
    }

    public init(
        id: String,
        kind: String,
        cardKind: String,
        title: String,
        epicKey: String?,
        projectKey: String?,
        score: Double,
        oldestFiledAt: Date?
    ) {
        self.id = id
        self.kind = kind
        self.cardKind = cardKind
        self.title = title
        self.epicKey = epicKey
        self.projectKey = projectKey
        self.score = score
        self.oldestFiledAt = oldestFiledAt
    }
}

public struct MobileProject: Codable, Sendable, Equatable {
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
}

public struct MobileCapabilities: Sendable, Equatable, Codable {
    public let terminalObserve: Bool
    public let terminalReadyFrame: Bool
    public let terminalAgentState: Bool
    public let codingChats: Bool

    enum CodingKeys: String, CodingKey {
        case terminalObserve = "terminal_observe"
        case terminalReadyFrame = "terminal_ready_frame"
        case terminalAgentState = "terminal_agent_state"
        case codingChats = "coding_chats"
    }

    public init(
        terminalObserve: Bool,
        terminalReadyFrame: Bool,
        terminalAgentState: Bool,
        codingChats: Bool = false
    ) {
        self.terminalObserve = terminalObserve
        self.terminalReadyFrame = terminalReadyFrame
        self.terminalAgentState = terminalAgentState
        self.codingChats = codingChats
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        terminalObserve = try container.decodeIfPresent(Bool.self, forKey: .terminalObserve) ?? false
        terminalReadyFrame = try container.decodeIfPresent(Bool.self, forKey: .terminalReadyFrame) ?? false
        terminalAgentState = try container.decodeIfPresent(Bool.self, forKey: .terminalAgentState) ?? false
        codingChats = try container.decodeIfPresent(Bool.self, forKey: .codingChats) ?? false
    }
}

public struct MobileSummary: Codable, Sendable, Equatable {
    public let server: MobileServer
    public let counts: MobileCounts
    public let deskPreview: [MobileDeskDecision]
    public let projects: [MobileProject]
    public let capabilities: MobileCapabilities

    enum CodingKeys: String, CodingKey {
        case server
        case counts
        case deskPreview = "desk_preview"
        case projects
        case capabilities
    }

    public init(
        server: MobileServer,
        counts: MobileCounts,
        deskPreview: [MobileDeskDecision],
        projects: [MobileProject],
        capabilities: MobileCapabilities
    ) {
        self.server = server
        self.counts = counts
        self.deskPreview = deskPreview
        self.projects = projects
        self.capabilities = capabilities
    }
}
