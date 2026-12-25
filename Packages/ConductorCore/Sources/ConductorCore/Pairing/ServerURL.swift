import Foundation

public enum ServerURLError: Error, Equatable, Sendable {
    case invalidURL
}

public struct ServerURL: Sendable, Equatable, Hashable {
    public let url: URL
    public let host: String
    public let port: Int?

    public init(_ text: String) throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ServerURLError.invalidURL
        }
        let candidate: String
        if trimmed.contains("://") {
            candidate = trimmed
        } else {
            candidate = "https://" + trimmed
        }
        guard let components = URLComponents(string: candidate) else {
            throw ServerURLError.invalidURL
        }
        guard let scheme = components.scheme?.lowercased(), scheme == "https" else {
            throw ServerURLError.invalidURL
        }
        guard components.user == nil, components.password == nil else {
            throw ServerURLError.invalidURL
        }
        guard let rawHost = components.host, !rawHost.isEmpty else {
            throw ServerURLError.invalidURL
        }
        let normalizedHost = rawHost.lowercased()
        var originComponents = URLComponents()
        originComponents.scheme = "https"
        originComponents.host = normalizedHost
        originComponents.port = components.port
        guard let url = originComponents.url else {
            throw ServerURLError.invalidURL
        }
        self.url = url
        self.host = normalizedHost
        self.port = components.port
    }

    public var origin: String {
        if let port {
            return "https://\(host):\(port)"
        }
        return "https://\(host)"
    }
}

extension ServerURL: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        self = try ServerURL(text)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(origin)
    }
}
