import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ConductorAPIError: Error, Equatable, Sendable {
    case unauthorized
    case rateLimited(retryAfter: TimeInterval?)
    case server(status: Int, code: String?, message: String?)
    case unexpectedResponse(status: Int)
    case decoding(String)
    case transport(URLError.Code)
}
