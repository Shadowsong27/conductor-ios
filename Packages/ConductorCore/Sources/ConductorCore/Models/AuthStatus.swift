import Foundation

public struct AuthStatus: Codable, Sendable, Equatable {
    public let authRequired: Bool
    public let authenticated: Bool

    enum CodingKeys: String, CodingKey {
        case authRequired = "auth_required"
        case authenticated
    }

    public init(authRequired: Bool, authenticated: Bool) {
        self.authRequired = authRequired
        self.authenticated = authenticated
    }
}
