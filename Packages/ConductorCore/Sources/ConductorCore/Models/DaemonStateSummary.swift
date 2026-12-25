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

public struct DaemonStateSummary: Codable, Sendable, Equatable {
    public let paused: Bool
    public let pausedReason: String?
    public let pausedAt: Date?
    public let serviceHealth: [ServiceHealthEntry]

    enum CodingKeys: String, CodingKey {
        case paused
        case pausedReason = "paused_reason"
        case pausedAt = "paused_at"
        case serviceHealth = "service_health"
    }

    public init(
        paused: Bool = false,
        pausedReason: String? = nil,
        pausedAt: Date? = nil,
        serviceHealth: [ServiceHealthEntry] = []
    ) {
        self.paused = paused
        self.pausedReason = pausedReason
        self.pausedAt = pausedAt
        self.serviceHealth = serviceHealth
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        pausedReason = try container.decodeIfPresent(String.self, forKey: .pausedReason)
        pausedAt = try container.decodeIfPresent(Date.self, forKey: .pausedAt)
        let lossy = try container.decodeIfPresent(LossyArray<ServiceHealthEntry>.self, forKey: .serviceHealth)
        serviceHealth = lossy?.values ?? []
    }
}
