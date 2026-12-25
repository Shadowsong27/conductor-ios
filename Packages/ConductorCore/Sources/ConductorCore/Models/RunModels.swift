import Foundation

public enum RunsWindow: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case day = "24h"
    case week = "7d"
}

public enum RunActivity: Sendable, Equatable, Codable {
    case working
    case idle
    case unknown

    public init(rawValue: String) {
        switch rawValue {
        case "working":
            self = .working
        case "idle":
            self = .idle
        default:
            self = .unknown
        }
    }

    public var rawValue: String {
        switch self {
        case .working: return "working"
        case .idle: return "idle"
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

public struct RunNeedsInput: Codable, Sendable, Equatable {
    public let count: Int
    public let reason: String?

    enum CodingKeys: String, CodingKey {
        case count
        case reason
    }

    public init(count: Int, reason: String?) {
        self.count = count
        self.reason = reason
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        count = try container.decodeIfPresent(Int.self, forKey: .count) ?? 0
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
    }
}

public struct RunRow: Codable, Sendable, Equatable, Identifiable {
    public let issueIdentifier: String
    public let title: String?
    public let workflow: String?
    public let agent: String?
    public let running: Bool
    public let status: String?
    public let phase: String?
    public let startedAt: Date?
    public let finishedAt: Date?
    public let durationSeconds: Double?
    public let heartbeatSeconds: Double?
    public let tokens: Int?
    public let host: String?
    public let prURL: String?
    public let escalated: Bool
    public let activity: RunActivity
    public let needsInput: RunNeedsInput?
    public let prWait: Bool

    enum CodingKeys: String, CodingKey {
        case issueIdentifier = "issue_identifier"
        case title
        case workflow
        case agent
        case running
        case status
        case phase
        case startedAt = "started_at"
        case finishedAt = "finished_at"
        case durationSeconds = "duration_seconds"
        case heartbeatSeconds = "heartbeat_seconds"
        case tokens
        case host
        case prURL = "pr_url"
        case escalated
        case activity
        case needsInput = "needs_input"
        case prWait = "pr_wait"
    }

    public init(
        issueIdentifier: String,
        title: String? = nil,
        workflow: String? = nil,
        agent: String? = nil,
        running: Bool = false,
        status: String? = nil,
        phase: String? = nil,
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        durationSeconds: Double? = nil,
        heartbeatSeconds: Double? = nil,
        tokens: Int? = nil,
        host: String? = nil,
        prURL: String? = nil,
        escalated: Bool = false,
        activity: RunActivity = .unknown,
        needsInput: RunNeedsInput? = nil,
        prWait: Bool = false
    ) {
        self.issueIdentifier = issueIdentifier
        self.title = title
        self.workflow = workflow
        self.agent = agent
        self.running = running
        self.status = status
        self.phase = phase
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.durationSeconds = durationSeconds
        self.heartbeatSeconds = heartbeatSeconds
        self.tokens = tokens
        self.host = host
        self.prURL = prURL
        self.escalated = escalated
        self.activity = activity
        self.needsInput = needsInput
        self.prWait = prWait
    }

    public var id: String {
        issueIdentifier
    }

    public var isNeedsYou: Bool {
        escalated || needsInput != nil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        issueIdentifier = try container.decode(String.self, forKey: .issueIdentifier)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        workflow = try container.decodeIfPresent(String.self, forKey: .workflow)
        agent = try container.decodeIfPresent(String.self, forKey: .agent)
        running = try container.decodeIfPresent(Bool.self, forKey: .running) ?? false
        status = try container.decodeIfPresent(String.self, forKey: .status)
        phase = try container.decodeIfPresent(String.self, forKey: .phase)
        startedAt = try container.decodeIfPresent(Date.self, forKey: .startedAt)
        finishedAt = try container.decodeIfPresent(Date.self, forKey: .finishedAt)
        durationSeconds = try container.decodeIfPresent(Double.self, forKey: .durationSeconds)
        heartbeatSeconds = try container.decodeIfPresent(Double.self, forKey: .heartbeatSeconds)
        tokens = try container.decodeIfPresent(Int.self, forKey: .tokens)
        host = try container.decodeIfPresent(String.self, forKey: .host)
        prURL = try container.decodeIfPresent(String.self, forKey: .prURL)
        escalated = try container.decodeIfPresent(Bool.self, forKey: .escalated) ?? false
        activity = try container.decodeIfPresent(RunActivity.self, forKey: .activity) ?? .unknown
        needsInput = try container.decodeIfPresent(RunNeedsInput.self, forKey: .needsInput)
        prWait = try container.decodeIfPresent(Bool.self, forKey: .prWait) ?? false
    }
}

public struct RunsDocument: Codable, Sendable, Equatable {
    public let window: String?
    public let generatedAt: Date?
    public let runs: [RunRow]

    enum CodingKeys: String, CodingKey {
        case window
        case generatedAt = "generated_at"
        case runs
    }

    public init(window: String? = nil, generatedAt: Date? = nil, runs: [RunRow]) {
        self.window = window
        self.generatedAt = generatedAt
        self.runs = runs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        window = try container.decodeIfPresent(String.self, forKey: .window)
        generatedAt = try container.decodeIfPresent(Date.self, forKey: .generatedAt)
        let lossy = try container.decodeIfPresent(LossyArray<RunRow>.self, forKey: .runs)
        runs = lossy?.values ?? []
    }
}

public struct RunStopResult: Codable, Sendable, Equatable {
    public let stopped: Bool
    public let escalated: Bool

    enum CodingKeys: String, CodingKey {
        case stopped
        case escalated
    }

    public init(stopped: Bool, escalated: Bool = false) {
        self.stopped = stopped
        self.escalated = escalated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stopped = try container.decodeIfPresent(Bool.self, forKey: .stopped) ?? false
        escalated = try container.decodeIfPresent(Bool.self, forKey: .escalated) ?? false
    }
}

public struct RunHandOverResult: Codable, Sendable, Equatable {
    public let handedOver: Bool

    enum CodingKeys: String, CodingKey {
        case handedOver = "handed_over"
    }

    public init(handedOver: Bool) {
        self.handedOver = handedOver
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        handedOver = try container.decodeIfPresent(Bool.self, forKey: .handedOver) ?? false
    }
}
