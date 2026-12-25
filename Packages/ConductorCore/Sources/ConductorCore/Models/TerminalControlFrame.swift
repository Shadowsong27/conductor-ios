import Foundation

public enum TerminalControlFrameError: Error, Equatable, Sendable {
    case missingType
    case unknownType(String)
    case missingField(String)
}

public enum TerminalControlFrame: Sendable, Equatable {
    case resize(cols: Int, rows: Int)
    case claim(cols: Int, rows: Int)
    case mode(observe: Bool)
    case ping
    case pong
    case meta(session: String, cols: Int, rows: Int)
    case ready(cols: Int, rows: Int)
    case closed(reason: ClosedReason)
    case error(code: String, reason: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case cols
        case rows
        case observe
        case session
        case reason
        case code
    }

    private enum FrameType: String {
        case resize
        case claim
        case mode
        case ping
        case pong
        case meta
        case ready
        case closed
        case error
    }
}

extension TerminalControlFrame: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard container.contains(.type) else {
            throw TerminalControlFrameError.missingType
        }
        let rawType = try container.decode(String.self, forKey: .type)
        guard let type = FrameType(rawValue: rawType) else {
            throw TerminalControlFrameError.unknownType(rawType)
        }
        switch type {
        case .resize:
            let cols = try Self.require(Int.self, .cols, in: container)
            let rows = try Self.require(Int.self, .rows, in: container)
            self = .resize(cols: cols, rows: rows)
        case .claim:
            let cols = try Self.require(Int.self, .cols, in: container)
            let rows = try Self.require(Int.self, .rows, in: container)
            self = .claim(cols: cols, rows: rows)
        case .mode:
            let observe = try Self.require(Bool.self, .observe, in: container)
            self = .mode(observe: observe)
        case .ping:
            self = .ping
        case .pong:
            self = .pong
        case .meta:
            let session = try Self.require(String.self, .session, in: container)
            let cols = try Self.require(Int.self, .cols, in: container)
            let rows = try Self.require(Int.self, .rows, in: container)
            self = .meta(session: session, cols: cols, rows: rows)
        case .ready:
            let cols = try Self.require(Int.self, .cols, in: container)
            let rows = try Self.require(Int.self, .rows, in: container)
            self = .ready(cols: cols, rows: rows)
        case .closed:
            let rawReason = try Self.require(String.self, .reason, in: container)
            self = .closed(reason: ClosedReason(rawValue: rawReason))
        case .error:
            let code = try Self.require(String.self, .code, in: container)
            let reason = try Self.require(String.self, .reason, in: container)
            self = .error(code: code, reason: reason)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .resize(let cols, let rows):
            try container.encode(FrameType.resize.rawValue, forKey: .type)
            try container.encode(cols, forKey: .cols)
            try container.encode(rows, forKey: .rows)
        case .claim(let cols, let rows):
            try container.encode(FrameType.claim.rawValue, forKey: .type)
            try container.encode(cols, forKey: .cols)
            try container.encode(rows, forKey: .rows)
        case .mode(let observe):
            try container.encode(FrameType.mode.rawValue, forKey: .type)
            try container.encode(observe, forKey: .observe)
        case .ping:
            try container.encode(FrameType.ping.rawValue, forKey: .type)
        case .pong:
            try container.encode(FrameType.pong.rawValue, forKey: .type)
        case .meta(let session, let cols, let rows):
            try container.encode(FrameType.meta.rawValue, forKey: .type)
            try container.encode(session, forKey: .session)
            try container.encode(cols, forKey: .cols)
            try container.encode(rows, forKey: .rows)
        case .ready(let cols, let rows):
            try container.encode(FrameType.ready.rawValue, forKey: .type)
            try container.encode(cols, forKey: .cols)
            try container.encode(rows, forKey: .rows)
        case .closed(let reason):
            try container.encode(FrameType.closed.rawValue, forKey: .type)
            try container.encode(reason.rawValue, forKey: .reason)
        case .error(let code, let reason):
            try container.encode(FrameType.error.rawValue, forKey: .type)
            try container.encode(code, forKey: .code)
            try container.encode(reason, forKey: .reason)
        }
    }

    private static func require<T: Decodable>(
        _ type: T.Type,
        _ key: CodingKeys,
        in container: KeyedDecodingContainer<CodingKeys>
    ) throws -> T {
        guard container.contains(key) else {
            throw TerminalControlFrameError.missingField(key.rawValue)
        }
        return try container.decode(T.self, forKey: key)
    }
}
