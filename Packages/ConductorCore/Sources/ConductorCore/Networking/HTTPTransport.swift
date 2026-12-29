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

public struct HTTPLineStream: @unchecked Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let lines: AsyncThrowingStream<String, any Error>

    public init(
        statusCode: Int,
        headers: [String: String] = [:],
        lines: AsyncThrowingStream<String, any Error>
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.lines = lines
    }
}

struct UncheckedSendable<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}

func makeHTTPLineStream(statusCode: Int, headers: [String: String], body: Data) -> HTTPLineStream {
    let text = String(decoding: body, as: UTF8.self)
    let scalars = Array(text.unicodeScalars)
    let newline: Unicode.Scalar = "\n"
    let stream = AsyncThrowingStream<String, any Error> { continuation in
        for rawLine in scalars.split(separator: newline, omittingEmptySubsequences: false) {
            var lineScalars = rawLine
            if let last = lineScalars.last, last == "\r" {
                lineScalars = lineScalars.dropLast()
            }
            let line = String(String.UnicodeScalarView(lineScalars))
            if line.isEmpty {
                continue
            }
            continuation.yield(line)
        }
        continuation.finish()
    }
    return HTTPLineStream(statusCode: statusCode, headers: headers, lines: stream)
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
    func sendUntilStream(_ request: URLRequest) async throws -> HTTPResponse
    func lines(_ request: URLRequest) async throws -> HTTPLineStream
}

public extension HTTPTransport {
    func sendUntilStream(_ request: URLRequest) async throws -> HTTPResponse {
        try await send(request)
    }

    func lines(_ request: URLRequest) async throws -> HTTPLineStream {
        let response = try await send(request)
        return makeHTTPLineStream(
            statusCode: response.statusCode,
            headers: response.headers,
            body: response.body
        )
    }
}

public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession
    private let lineSession: URLSession
    let redirectDelegate: NoRedirectDelegate
    let lineRedirectDelegate: NoRedirectDelegate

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

        // NDJSON turn streams can stay silent for minutes during a long tool call, so the
        // line session uses a long idle timeout and a delegate of its own.
        let lineConfiguration = URLSessionConfiguration.ephemeral
        lineConfiguration.httpCookieAcceptPolicy = .never
        lineConfiguration.httpShouldSetCookies = false
        lineConfiguration.httpCookieStorage = nil
        lineConfiguration.urlCache = nil
        lineConfiguration.requestCachePolicy = .reloadIgnoringLocalCacheData
        lineConfiguration.timeoutIntervalForRequest = 300
        let lineDelegate = NoRedirectDelegate()
        self.lineRedirectDelegate = lineDelegate
        self.lineSession = URLSession(
            configuration: lineConfiguration,
            delegate: lineDelegate,
            delegateQueue: nil
        )
    }

    deinit {
        // Finish in-flight streams before invalidating, so a `lines(_:)` consumer can drain.
        session.finishTasksAndInvalidate()
        lineSession.finishTasksAndInvalidate()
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

    public func lines(_ request: URLRequest) async throws -> HTTPLineStream {
#if canImport(FoundationNetworking)
        let response = try await send(request)
        return makeHTTPLineStream(
            statusCode: response.statusCode,
            headers: response.headers,
            body: response.body
        )
#else
        let (bytes, response) = try await lineSession.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        let headers = Self.headers(from: http)
        if !(200..<300).contains(http.statusCode) {
            var body = Data()
            for try await byte in bytes {
                body.append(byte)
            }
            return makeHTTPLineStream(
                statusCode: http.statusCode,
                headers: headers,
                body: body
            )
        }
        let bytesBox = UncheckedSendable(bytes)
        let stream = AsyncThrowingStream<String, any Error> { continuation in
            let reader = Task {
                do {
                    for try await line in bytesBox.value.lines {
                        if Task.isCancelled {
                            break
                        }
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in
                reader.cancel()
                bytesBox.value.task.cancel()
            }
        }
        return HTTPLineStream(statusCode: http.statusCode, headers: headers, lines: stream)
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
