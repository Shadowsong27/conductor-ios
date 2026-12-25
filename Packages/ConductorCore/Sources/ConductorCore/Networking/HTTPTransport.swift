import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
    func sendUntilStream(_ request: URLRequest) async throws -> HTTPResponse
}

public extension HTTPTransport {
    func sendUntilStream(_ request: URLRequest) async throws -> HTTPResponse {
        try await send(request)
    }
}

public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession
    private let redirectDelegate: NoRedirectDelegate

    public init(timeout: TimeInterval = 15) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = timeout
        let delegate = NoRedirectDelegate()
        self.redirectDelegate = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return HTTPResponse(
            statusCode: http.statusCode,
            headers: Self.headers(from: http),
            body: data
        )
    }

    public func sendUntilStream(_ request: URLRequest) async throws -> HTTPResponse {
#if canImport(FoundationNetworking)
        return try await send(request)
#else
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        let headers = Self.headers(from: http)
        if http.statusCode == 200,
           let contentType = http.value(forHTTPHeaderField: "Content-Type"),
           contentType.lowercased().hasPrefix("application/x-ndjson")
        {
            bytes.task.cancel()
            return HTTPResponse(statusCode: http.statusCode, headers: headers, body: Data())
        }
        var body = Data()
        for try await byte in bytes {
            body.append(byte)
        }
        return HTTPResponse(statusCode: http.statusCode, headers: headers, body: body)
#endif
    }

    private static func headers(from response: HTTPURLResponse) -> [String: String] {
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let name = key as? String, let text = value as? String {
                headers[name] = text
            } else {
                headers[String(describing: key)] = String(describing: value)
            }
        }
        return headers
    }
}

final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
