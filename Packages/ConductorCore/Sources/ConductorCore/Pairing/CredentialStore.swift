import Foundation

public struct ServerCredentials: Sendable, Equatable, Hashable, Codable {
    public let serverURL: ServerURL
    public let token: String

    enum CodingKeys: String, CodingKey {
        case serverURL = "server_url"
        case token
    }

    public init(serverURL: ServerURL, token: String) {
        self.serverURL = serverURL
        self.token = token
    }
}

extension ServerCredentials: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        "ServerCredentials(serverURL: \(serverURL.origin), token: <redacted>)"
    }

    public var debugDescription: String {
        "ServerCredentials(serverURL: \(serverURL.origin), token: <redacted>)"
    }
}

public protocol CredentialStore: Sendable {
    func load() throws -> ServerCredentials?
    func save(_ credentials: ServerCredentials) throws
    func clear() throws
}

public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: ServerCredentials?

    public init(credentials: ServerCredentials? = nil) {
        self.credentials = credentials
    }

    public func load() throws -> ServerCredentials? {
        lock.lock()
        defer { lock.unlock() }
        return credentials
    }

    public func save(_ credentials: ServerCredentials) throws {
        lock.lock()
        defer { lock.unlock() }
        self.credentials = credentials
    }

    public func clear() throws {
        lock.lock()
        defer { lock.unlock() }
        credentials = nil
    }
}
