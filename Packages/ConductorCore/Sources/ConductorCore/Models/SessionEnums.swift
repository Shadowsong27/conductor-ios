import Foundation

public enum AgentState: Sendable, Equatable, Hashable, Codable {
    case working
    case needsYou
    case idle
    case shell
    case unknown

    public init(rawValue: String) {
        switch rawValue {
        case "working":
            self = .working
        case "needs_you":
            self = .needsYou
        case "idle":
            self = .idle
        case "shell":
            self = .shell
        default:
            self = .unknown
        }
    }

    public var rawValue: String {
        switch self {
        case .working: return "working"
        case .needsYou: return "needs_you"
        case .idle: return "idle"
        case .shell: return "shell"
        case .unknown: return "unknown"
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

public enum AttentionReason: Sendable, Equatable, Hashable, Codable {
    case permission
    case question
    case yesNo
    case turnFinished
    case unrecognized(String)

    public init(rawValue: String) {
        switch rawValue {
        case "permission":
            self = .permission
        case "question":
            self = .question
        case "yes_no":
            self = .yesNo
        case "turn_finished":
            self = .turnFinished
        default:
            self = .unrecognized(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .permission: return "permission"
        case .question: return "question"
        case .yesNo: return "yes_no"
        case .turnFinished: return "turn_finished"
        case .unrecognized(let raw): return raw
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

public enum TerminalPreset: Sendable, Equatable, Hashable, Codable {
    case claude
    case agy
    case codex
    case pi
    case shell
    case unrecognized(String)

    public static let creatable: [TerminalPreset] = [.claude, .agy, .codex, .pi, .shell]

    public init(rawValue: String) {
        switch rawValue {
        case "claude":
            self = .claude
        case "agy":
            self = .agy
        case "codex":
            self = .codex
        case "pi":
            self = .pi
        case "shell":
            self = .shell
        default:
            self = .unrecognized(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .claude: return "claude"
        case .agy: return "agy"
        case .codex: return "codex"
        case .pi: return "pi"
        case .shell: return "shell"
        case .unrecognized(let raw): return raw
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

public enum SessionStatus: Sendable, Equatable, Hashable, Codable {
    case running
    case exited
    case unrecognized(String)

    public init(rawValue: String) {
        switch rawValue {
        case "running":
            self = .running
        case "exited":
            self = .exited
        default:
            self = .unrecognized(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .running: return "running"
        case .exited: return "exited"
        case .unrecognized(let raw): return raw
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

public enum ClosedReason: Sendable, Equatable, Hashable, Codable {
    case exited
    case detached
    case engineLost
    case idle
    case unrecognized(String)

    public init(rawValue: String) {
        switch rawValue {
        case "exited":
            self = .exited
        case "detached":
            self = .detached
        case "engine_lost":
            self = .engineLost
        case "idle":
            self = .idle
        default:
            self = .unrecognized(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .exited: return "exited"
        case .detached: return "detached"
        case .engineLost: return "engine_lost"
        case .idle: return "idle"
        case .unrecognized(let raw): return raw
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
