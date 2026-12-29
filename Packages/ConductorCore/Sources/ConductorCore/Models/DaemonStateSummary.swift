import Foundation

public enum ServiceHealthStatus: Sendable, Equatable, Codable {
    case ok
    case degraded
    case offline
    case unconfigured
    case unknown

    public init(rawValue: String) {
        switch rawValue {
        case "ok":
            self = .ok
        case "degraded":
            self = .degraded
        case "offline":
            self = .offline
        case "unconfigured":
            self = .unconfigured
        default:
            self = .unknown
        }
    }

    public var rawValue: String {
        switch self {
        case .ok: return "ok"
        case .degraded: return "degraded"
        case .offline: return "offline"
        case .unconfigured: return "unconfigured"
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

public struct ServiceHealthEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String?
    public let required: Bool
    public let configured: Bool
    public let status: ServiceHealthStatus
    public let reason: String?
    public let impact: String?
    public let since: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case label
        case required
        case configured
        case status
        case reason
        case impact
        case since
    }

    public init(
        id: String,
        label: String? = nil,
        required: Bool = false,
        configured: Bool = true,
        status: ServiceHealthStatus = .unknown,
        reason: String? = nil,
        impact: String? = nil,
        since: Date? = nil
    ) {
        self.id = id
        self.label = label
        self.required = required
        self.configured = configured
        self.status = status
        self.reason = reason
        self.impact = impact
        self.since = since
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        label = try container.decodeIfPresent(String.self, forKey: .label)
        required = try container.decodeIfPresent(Bool.self, forKey: .required) ?? false
        configured = try container.decodeIfPresent(Bool.self, forKey: .configured) ?? true
        status = try container.decodeIfPresent(ServiceHealthStatus.self, forKey: .status) ?? .unknown
        reason = try container.decodeIfPresent(String.self, forKey: .reason)
        impact = try container.decodeIfPresent(String.self, forKey: .impact)
        since = try container.decodeIfPresent(Date.self, forKey: .since)
    }
}

public struct AutopilotEpic: Decodable, Equatable, Sendable, Identifiable {
    public let id: String
    public let key: String?
    public let projectKey: String
    public let title: String
    public let running: Int
    public let decisions: Int

    enum CodingKeys: String, CodingKey {
        case id
        case key
        case projectKey = "project_key"
        case title
        case running
        case decisions
    }

    public init(
        id: String,
        key: String? = nil,
        projectKey: String = "",
        title: String = "",
        running: Int = 0,
        decisions: Int = 0
    ) {
        self.id = id
        self.key = key
        self.projectKey = projectKey
        self.title = title
        self.running = running
        self.decisions = decisions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        key = trimmedNonEmpty(container.lenientOptionalString(forKey: .key))
        projectKey = container.lenientString(forKey: .projectKey)
        title = container.lenientString(forKey: .title)
        running = container.lenientInt(forKey: .running)
        decisions = container.lenientInt(forKey: .decisions)
    }
}

public struct AutopilotBlock: Decodable, Equatable, Sendable {
    public let gateMode: String
    public let epics: [AutopilotEpic]

    enum CodingKeys: String, CodingKey {
        case gateMode = "gate_mode"
        case epics
    }

    public init(gateMode: String = "", epics: [AutopilotEpic] = []) {
        self.gateMode = gateMode
        self.epics = epics
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        gateMode = container.lenientString(forKey: .gateMode)
        let wrappers = lenientDecode(
            [FailableDecodable<AutopilotEpic>].self,
            from: container,
            forKey: .epics
        ) ?? []
        epics = wrappers.compactMap(\.value)
    }

    /// The Desk strip title: the gate's first two epics, then "+N more".
    public var stripTitle: String {
        let named = epics.prefix(2).map { $0.key ?? $0.id }
        let more = epics.count - named.count
        return "Autopilot: " + named.joined(separator: ", ") + (more > 0 ? " +\(more) more" : "")
    }

    /// The Desk strip meta line: the first epic's numbers, because the strip opens the first epic.
    public var stripMeta: String {
        guard let first = epics.first else {
            return ""
        }
        let decisionWord = first.decisions == 1 ? "decision" : "decisions"
        let gate = gateMode.isEmpty ? "" : "Gate: \(gateMode.prefix(1).uppercased())\(gateMode.dropFirst())"
        let parts = [
            "\(first.running) running",
            "\(first.decisions) \(decisionWord)",
            gate,
        ].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }
}

public struct DaemonStateSummary: Codable, Sendable, Equatable {
    public let paused: Bool
    public let pausedReason: String?
    public let pausedAt: Date?
    public let serviceHealth: [ServiceHealthEntry]
    public let autopilot: AutopilotBlock?

    enum CodingKeys: String, CodingKey {
        case paused
        case pausedReason = "paused_reason"
        case pausedAt = "paused_at"
        case serviceHealth = "service_health"
        case autopilot
    }

    public init(
        paused: Bool = false,
        pausedReason: String? = nil,
        pausedAt: Date? = nil,
        serviceHealth: [ServiceHealthEntry] = [],
        autopilot: AutopilotBlock? = nil
    ) {
        self.paused = paused
        self.pausedReason = pausedReason
        self.pausedAt = pausedAt
        self.serviceHealth = serviceHealth
        self.autopilot = autopilot
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        pausedReason = try container.decodeIfPresent(String.self, forKey: .pausedReason)
        pausedAt = try container.decodeIfPresent(Date.self, forKey: .pausedAt)
        let lossy = try container.decodeIfPresent(LossyArray<ServiceHealthEntry>.self, forKey: .serviceHealth)
        serviceHealth = lossy?.values ?? []
        autopilot = lenientDecode(AutopilotBlock.self, from: container, forKey: .autopilot)
    }
}
