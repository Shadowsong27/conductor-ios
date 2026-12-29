import Foundation

public struct TerminalRecord: Sendable, Equatable, Codable {
    public let id: String
    public let tmuxSession: String
    public let label: String?
    public let preset: TerminalPreset
    public let cwd: String
    public let worktreePath: String?
    public let repoID: String?
    public let createdAt: Date
    public let external: Bool
    public let status: SessionStatus
    public let exitStatus: Int?
    public let attachedClients: Int
    public let agentState: AgentState
    public let paneCommand: String?
    public let lastActivityAt: Date?
    public let attentionReason: AttentionReason?

    enum CodingKeys: String, CodingKey {
        case id
        case tmuxSession = "tmux_session"
        case label
        case preset
        case cwd
        case worktreePath = "worktree_path"
        case repoID = "repo_id"
        case createdAt = "created_at"
        case external
        case status
        case exitStatus = "exit_status"
        case attachedClients = "attached_clients"
        case agentState = "agent_state"
        case paneCommand = "pane_command"
        case lastActivityAt = "last_activity_at"
        case attentionReason = "attention_reason"
    }

    public init(
        id: String,
        tmuxSession: String,
        label: String?,
        preset: TerminalPreset,
        cwd: String,
        worktreePath: String?,
        repoID: String?,
        createdAt: Date,
        external: Bool,
        status: SessionStatus,
        exitStatus: Int?,
        attachedClients: Int,
        agentState: AgentState,
        paneCommand: String?,
        lastActivityAt: Date?,
        attentionReason: AttentionReason?
    ) {
        self.id = id
        self.tmuxSession = tmuxSession
        self.label = label
        self.preset = preset
        self.cwd = cwd
        self.worktreePath = worktreePath
        self.repoID = repoID
        self.createdAt = createdAt
        self.external = external
        self.status = status
        self.exitStatus = exitStatus
        self.attachedClients = attachedClients
        self.agentState = agentState
        self.paneCommand = paneCommand
        self.lastActivityAt = lastActivityAt
        self.attentionReason = attentionReason
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        tmuxSession = try container.decode(String.self, forKey: .tmuxSession)
        label = try Self.decodeRequiredNullable(String.self, forKey: .label, in: container)
        preset = try container.decode(TerminalPreset.self, forKey: .preset)
        cwd = try container.decode(String.self, forKey: .cwd)
        worktreePath = try Self.decodeRequiredNullable(String.self, forKey: .worktreePath, in: container)
        repoID = try Self.decodeRequiredNullable(String.self, forKey: .repoID, in: container)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        external = try container.decodeIfPresent(Bool.self, forKey: .external) ?? false
        status = try container.decode(SessionStatus.self, forKey: .status)
        exitStatus = try Self.decodeRequiredNullable(Int.self, forKey: .exitStatus, in: container)
        attachedClients = try container.decode(Int.self, forKey: .attachedClients)
        agentState = try container.decodeIfPresent(AgentState.self, forKey: .agentState) ?? .unknown
        paneCommand = try container.decodeIfPresent(String.self, forKey: .paneCommand)
        lastActivityAt = try container.decodeIfPresent(Date.self, forKey: .lastActivityAt)
        attentionReason = try container.decodeIfPresent(AttentionReason.self, forKey: .attentionReason)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(tmuxSession, forKey: .tmuxSession)
        if let label {
            try container.encode(label, forKey: .label)
        } else {
            try container.encodeNil(forKey: .label)
        }
        try container.encode(preset, forKey: .preset)
        try container.encode(cwd, forKey: .cwd)
        if let worktreePath {
            try container.encode(worktreePath, forKey: .worktreePath)
        } else {
            try container.encodeNil(forKey: .worktreePath)
        }
        if let repoID {
            try container.encode(repoID, forKey: .repoID)
        } else {
            try container.encodeNil(forKey: .repoID)
        }
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(external, forKey: .external)
        try container.encode(status, forKey: .status)
        if let exitStatus {
            try container.encode(exitStatus, forKey: .exitStatus)
        } else {
            try container.encodeNil(forKey: .exitStatus)
        }
        try container.encode(attachedClients, forKey: .attachedClients)
        try container.encode(agentState, forKey: .agentState)
        try container.encodeIfPresent(paneCommand, forKey: .paneCommand)
        try container.encodeIfPresent(lastActivityAt, forKey: .lastActivityAt)
        try container.encodeIfPresent(attentionReason, forKey: .attentionReason)
    }

    private static func decodeRequiredNullable<T: Decodable>(
        _ type: T.Type,
        forKey key: CodingKeys,
        in container: KeyedDecodingContainer<CodingKeys>
    ) throws -> T? {
        guard container.contains(key) else {
            throw DecodingError.keyNotFound(
                key,
                DecodingError.Context(
                    codingPath: container.codingPath,
                    debugDescription: "Missing required key \(key.rawValue)"
                )
            )
        }
        return try container.decodeIfPresent(T.self, forKey: key)
    }
}

public enum ExternalTerminalSource: Sendable, Equatable, Hashable, Codable {
    case tmux
    case herdr
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "tmux":
            self = .tmux
        case "herdr":
            self = .herdr
        default:
            self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .tmux: return "tmux"
        case .herdr: return "herdr"
        case .unknown(let raw): return raw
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

public enum HerdrAgentStatus: Sendable, Equatable, Hashable, Codable {
    case idle
    case working
    case blocked
    case done
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "idle":
            self = .idle
        case "working":
            self = .working
        case "blocked":
            self = .blocked
        case "done":
            self = .done
        default:
            self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .idle: return "idle"
        case .working: return "working"
        case .blocked: return "blocked"
        case .done: return "done"
        case .unknown(let raw): return raw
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

public struct HerdrAgent: Sendable, Equatable, Codable {
    public let paneId: String
    public let name: String?
    public let agent: String?
    public let agentStatus: HerdrAgentStatus

    enum CodingKeys: String, CodingKey {
        case paneId = "pane_id"
        case name
        case agent
        case agentStatus = "agent_status"
    }

    public init(
        paneId: String,
        name: String? = nil,
        agent: String? = nil,
        agentStatus: HerdrAgentStatus = .unknown("unknown")
    ) {
        self.paneId = paneId
        self.name = name
        self.agent = agent
        self.agentStatus = agentStatus
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paneId = try container.decode(String.self, forKey: .paneId)
        name = container.lenientOptionalString(forKey: .name)
        agent = container.lenientOptionalString(forKey: .agent)
        let rawStatus = container.lenientOptionalString(forKey: .agentStatus) ?? "unknown"
        agentStatus = HerdrAgentStatus(rawValue: rawStatus)
    }
}

public struct HerdrWorkspace: Sendable, Equatable, Codable {
    public let workspaceId: String
    public let number: Int
    public let label: String
    public let focused: Bool
    public let tabCount: Int
    public let paneCount: Int
    public let agentCount: Int?
    public let agentStatus: HerdrAgentStatus
    public let agents: [HerdrAgent]

    enum CodingKeys: String, CodingKey {
        case workspaceId = "workspace_id"
        case number
        case label
        case focused
        case tabCount = "tab_count"
        case paneCount = "pane_count"
        case agentCount = "agent_count"
        case agentStatus = "agent_status"
        case agents
    }

    public init(
        workspaceId: String,
        number: Int = 0,
        label: String = "",
        focused: Bool = false,
        tabCount: Int = 0,
        paneCount: Int = 0,
        agentCount: Int? = nil,
        agentStatus: HerdrAgentStatus = .unknown("unknown"),
        agents: [HerdrAgent] = []
    ) {
        self.workspaceId = workspaceId
        self.number = number
        self.label = label
        self.focused = focused
        self.tabCount = tabCount
        self.paneCount = paneCount
        self.agentCount = agentCount
        self.agentStatus = agentStatus
        self.agents = agents
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        workspaceId = try container.decode(String.self, forKey: .workspaceId)
        number = container.lenientInt(forKey: .number)
        label = container.lenientString(forKey: .label)
        focused = container.lenientBool(forKey: .focused)
        tabCount = container.lenientInt(forKey: .tabCount)
        paneCount = container.lenientInt(forKey: .paneCount)
        agentCount = lenientDecode(Int.self, from: container, forKey: .agentCount)
        let rawStatus = container.lenientOptionalString(forKey: .agentStatus) ?? "unknown"
        agentStatus = HerdrAgentStatus(rawValue: rawStatus)
        let wrappers = lenientDecode(
            [FailableDecodable<HerdrAgent>].self,
            from: container,
            forKey: .agents
        ) ?? []
        agents = wrappers.compactMap(\.value)
    }
}

public struct ExternalTerminal: Sendable, Equatable, Codable {
    public let name: String
    public let createdAt: Date
    public let windows: Int
    public let attachedClients: Int
    public let agentState: AgentState
    public let paneCommand: String?
    public let lastActivityAt: Date?
    public let attentionReason: AttentionReason?
    public let source: ExternalTerminalSource
    public let workspaces: [HerdrWorkspace]
    public let agentCount: Int?

    enum CodingKeys: String, CodingKey {
        case name
        case createdAt = "created_at"
        case windows
        case attachedClients = "attached_clients"
        case agentState = "agent_state"
        case paneCommand = "pane_command"
        case lastActivityAt = "last_activity_at"
        case attentionReason = "attention_reason"
        case source
        case workspaces
        case agentCount = "agent_count"
    }

    public init(
        name: String,
        createdAt: Date,
        windows: Int,
        attachedClients: Int,
        agentState: AgentState,
        paneCommand: String?,
        lastActivityAt: Date?,
        attentionReason: AttentionReason?,
        source: ExternalTerminalSource = .tmux,
        workspaces: [HerdrWorkspace] = [],
        agentCount: Int? = nil
    ) {
        self.name = name
        self.createdAt = createdAt
        self.windows = windows
        self.attachedClients = attachedClients
        self.agentState = agentState
        self.paneCommand = paneCommand
        self.lastActivityAt = lastActivityAt
        self.attentionReason = attentionReason
        self.source = source
        self.workspaces = workspaces
        self.agentCount = agentCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        windows = try container.decode(Int.self, forKey: .windows)
        attachedClients = try container.decode(Int.self, forKey: .attachedClients)
        agentState = try container.decodeIfPresent(AgentState.self, forKey: .agentState) ?? .unknown
        paneCommand = try container.decodeIfPresent(String.self, forKey: .paneCommand)
        lastActivityAt = try container.decodeIfPresent(Date.self, forKey: .lastActivityAt)
        attentionReason = try container.decodeIfPresent(AttentionReason.self, forKey: .attentionReason)
        if let rawSource = container.lenientOptionalString(forKey: .source) {
            source = ExternalTerminalSource(rawValue: rawSource)
        } else {
            source = .tmux
        }
        workspaces = lenientDecode(
            LossyArray<HerdrWorkspace>.self,
            from: container,
            forKey: .workspaces
        )?.values ?? []
        agentCount = lenientDecode(Int.self, from: container, forKey: .agentCount)
    }
}

public struct TerminalCreateRequest: Sendable, Equatable, Codable {
    public let preset: TerminalPreset
    public let repoID: String?
    public let cwd: String?
    public let worktree: Bool?
    public let bypassPermissions: Bool?
    public let label: String?

    enum CodingKeys: String, CodingKey {
        case preset
        case repoID = "repo_id"
        case cwd
        case worktree
        case bypassPermissions = "bypass_permissions"
        case label
    }

    public init(
        preset: TerminalPreset,
        repoID: String? = nil,
        cwd: String? = nil,
        worktree: Bool? = nil,
        bypassPermissions: Bool? = nil,
        label: String? = nil
    ) {
        self.preset = preset
        self.repoID = repoID
        self.cwd = cwd
        self.worktree = worktree
        self.bypassPermissions = bypassPermissions
        self.label = label
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        preset = try container.decode(TerminalPreset.self, forKey: .preset)
        repoID = try container.decodeIfPresent(String.self, forKey: .repoID)
        cwd = try container.decodeIfPresent(String.self, forKey: .cwd)
        worktree = try container.decodeIfPresent(Bool.self, forKey: .worktree)
        bypassPermissions = try container.decodeIfPresent(Bool.self, forKey: .bypassPermissions)
        label = try container.decodeIfPresent(String.self, forKey: .label)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(preset, forKey: .preset)
        try container.encodeIfPresent(repoID, forKey: .repoID)
        try container.encodeIfPresent(cwd, forKey: .cwd)
        try container.encodeIfPresent(worktree, forKey: .worktree)
        try container.encodeIfPresent(bypassPermissions, forKey: .bypassPermissions)
        try container.encodeIfPresent(label, forKey: .label)
    }
}
