import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct NotificationTestResult: Codable, Sendable, Equatable {
    public let sent: Bool
    public let kind: String

    public init(sent: Bool, kind: String) {
        self.sent = sent
        self.kind = kind
    }
}

public struct ConductorAPIClient: Sendable {
    public let baseURL: ServerURL
    public let token: String
    private let transport: HTTPTransport

    public init(
        baseURL: ServerURL,
        token: String,
        transport: HTTPTransport = URLSessionTransport()
    ) {
        self.baseURL = baseURL
        self.token = token
        self.transport = transport
    }

    public func authStatus() async throws -> AuthStatus {
        try await get("/api/v1/auth/status")
    }

    public func mobileSummary() async throws -> MobileSummary {
        try await get("/api/v1/mobile/summary")
    }

    public func terminals() async throws -> [TerminalRecord] {
        let response: TerminalListResponse = try await get("/api/v1/terminals")
        return response.terminals
    }

    public func externalTerminals() async throws -> [ExternalTerminal] {
        let response: ExternalTerminalListResponse = try await get("/api/v1/terminals/external")
        return response.sessions
    }

    public func createTerminal(_ request: TerminalCreateRequest) async throws -> TerminalRecord {
        try await postJSON(path: "/api/v1/terminals", body: request)
    }

    public func runs(window: RunsWindow = .day, limit: Int = 100) async throws -> RunsDocument {
        try await get("/api/v1/runs", query: [
            URLQueryItem(name: "status", value: "all"),
            URLQueryItem(name: "window", value: window.rawValue),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
    }

    public func daemonState() async throws -> DaemonStateSummary {
        try await get("/api/v1/state")
    }

    public func projects() async throws -> [TrackerItem] {
        let list: LossyArray<TrackerItem> = try await get("/api/tracker/v1/projects")
        return list.values
    }

    public func projectEpics(projectID: String) async throws -> TrackerItemList {
        let segment = try Self.percentEncodedSegment(projectID)
        return try await get("/api/tracker/v1/projects/\(segment)/items", query: [
            URLQueryItem(name: "level", value: "epic"),
            URLQueryItem(name: "limit", value: "200"),
            URLQueryItem(name: "include_goal", value: "false"),
        ])
    }

    public func stopRun(identifier: String) async throws -> RunStopResult {
        let segment = try Self.percentEncodedSegment(identifier)
        let urlRequest = try makeRequest(method: "POST", path: "/api/v1/runs/\(segment)/stop")
        return try await perform(urlRequest, as: RunStopResult.self)
    }

    public func handOverRun(identifier: String) async throws -> RunHandOverResult {
        let segment = try Self.percentEncodedSegment(identifier)
        return try await postJSON(
            path: "/api/v1/runs/\(segment)/hand-over",
            body: HandOverRequestBody()
        )
    }

    public func stopTerminal(id: String) async throws -> Bool {
        let segment = try Self.percentEncodedSegment(id)
        let urlRequest = try makeRequest(method: "DELETE", path: "/api/v1/terminals/\(segment)")
        let response: StopTerminalResponse = try await perform(urlRequest, as: StopTerminalResponse.self)
        return response.stopped
    }

    public func stopTerminalOrGone(id: String) async throws {
        do {
            _ = try await stopTerminal(id: id)
        } catch ConductorAPIError.server(let status, _, _) where status == 404 {
            // A missing terminal is already stopped.
        }
    }

    public func sendTestNotification() async throws -> NotificationTestResult {
        let urlRequest = try makeRequest(method: "POST", path: "/api/v1/notifications/test")
        return try await perform(urlRequest, as: NotificationTestResult.self)
    }

    public func terminalStreamRequest(
        target: TerminalTarget,
        cols: Int,
        rows: Int,
        observe: Bool
    ) throws -> URLRequest {
        let path: String
        switch target {
        case .conductor(let id):
            let segment = try Self.percentEncodedSegment(id)
            path = "/api/v1/terminals/\(segment)/ws"
        case .external(let name):
            let segment = try Self.percentEncodedSegment(name)
            path = "/api/v1/terminals/external/\(segment)/ws"
        }
        var request = try makeRequest(method: "GET", path: path)
        guard let currentURL = request.url,
              var components = URLComponents(url: currentURL, resolvingAgainstBaseURL: false)
        else {
            throw ConductorAPIError.transport(.badURL)
        }
        components.scheme = "wss"
        components.percentEncodedQuery = "cols=\(cols)&rows=\(rows)&observe=\(observe ? 1 : 0)"
        guard let streamURL = components.url else {
            throw ConductorAPIError.transport(.badURL)
        }
        request.url = streamURL
        request.timeoutInterval = 30
        return request
    }

    private func get<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = []
    ) async throws -> T {
        let request = try makeRequest(method: "GET", path: path, query: query)
        return try await perform(request, as: T.self)
    }

    private func postJSON<Body: Encodable, Response: Decodable>(
        path: String,
        body: Body
    ) async throws -> Response {
        let encoded: Data
        do {
            encoded = try ConductorJSON.encoder().encode(body)
        } catch {
            throw ConductorAPIError.decoding("request body encoding failed")
        }
        var urlRequest = try makeRequest(method: "POST", path: path)
        urlRequest.httpBody = encoded
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await perform(urlRequest, as: Response.self)
    }

    private func makeRequest(
        method: String,
        path: String,
        query: [URLQueryItem] = []
    ) throws -> URLRequest {
        guard var components = URLComponents(string: baseURL.origin) else {
            throw ConductorAPIError.transport(.badURL)
        }
        components.percentEncodedPath = path
        if query.isEmpty {
            components.query = nil
        } else {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw ConductorAPIError.transport(.badURL)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("human", forHTTPHeaderField: "X-Actor-Kind")
        request.setValue("ios-operator", forHTTPHeaderField: "X-Actor-Id")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static let pathSegmentAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func percentEncodedSegment(_ text: String) throws -> String {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed),
              !encoded.isEmpty
        else {
            throw ConductorAPIError.transport(.badURL)
        }
        return encoded
    }

    private func perform<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let response: HTTPResponse
        do {
            response = try await transport.send(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled {
                throw CancellationError()
            }
            throw ConductorAPIError.transport(error.code)
        } catch {
            throw ConductorAPIError.transport(.unknown)
        }

        switch response.statusCode {
        case 200..<300:
            guard (try? JSONSerialization.jsonObject(with: response.body)) != nil else {
                throw ConductorAPIError.unexpectedResponse(status: response.statusCode)
            }
            do {
                return try ConductorJSON.decoder().decode(T.self, from: response.body)
            } catch {
                throw ConductorAPIError.decoding(Self.describeDecodingFailure(error))
            }
        case 401:
            throw ConductorAPIError.unauthorized
        case 429:
            throw ConductorAPIError.rateLimited(retryAfter: Self.retryAfter(from: response.headers))
        case 300..<400:
            throw ConductorAPIError.unexpectedResponse(status: response.statusCode)
        case 400..<600:
            let info = Self.errorInfo(from: response.body)
            throw ConductorAPIError.server(status: response.statusCode, code: info.code, message: info.message)
        default:
            throw ConductorAPIError.unexpectedResponse(status: response.statusCode)
        }
    }

    private static func headerValue(matching name: String, in headers: [String: String]) -> String? {
        if let value = headers[name] {
            return value
        }
        for (key, value) in headers where key.caseInsensitiveCompare(name) == .orderedSame {
            return value
        }
        return nil
    }

    private static func retryAfter(from headers: [String: String]) -> TimeInterval? {
        guard let raw = headerValue(matching: "Retry-After", in: headers)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else {
            return nil
        }
        if let seconds = TimeInterval(raw) {
            return seconds
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let date = formatter.date(from: raw) {
            return max(0, date.timeIntervalSinceNow)
        }
        return nil
    }

    private static func errorInfo(from body: Data) -> (code: String?, message: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return (nil, nil)
        }
        if let detail = root["detail"] {
            if let dictionary = detail as? [String: Any] {
                let code = dictionary["code"] as? String
                let message = (dictionary["message"] as? String) ?? (dictionary["reason"] as? String)
                return (code, message)
            }
            if let array = detail as? [[String: Any]] {
                let messages = array.compactMap { $0["msg"] as? String }
                let joined = messages.isEmpty ? nil : messages.joined(separator: "; ")
                return (nil, joined)
            }
            if let text = detail as? String {
                return (nil, text)
            }
        }
        let code = root["code"] as? String
        let message = (root["error"] as? String) ?? (root["message"] as? String)
        return (code, message)
    }

    private static func describeDecodingFailure(_ error: Error) -> String {
        guard let decodingError = error as? DecodingError else {
            return "decoding failed"
        }
        func describePath(_ path: [CodingKey]) -> String {
            let parts: [String] = path.map { key in
                if let index = key.intValue {
                    return "[\(index)]"
                }
                return key.stringValue
            }
            let joined = parts.joined(separator: ".")
            return joined.isEmpty ? "<root>" : joined
        }
        switch decodingError {
        case .keyNotFound(let key, let context):
            let path = describePath(context.codingPath + [key])
            return "\(path): key not found"
        case .typeMismatch(_, let context):
            return "\(describePath(context.codingPath)): type mismatch"
        case .valueNotFound(_, let context):
            return "\(describePath(context.codingPath)): null value"
        case .dataCorrupted(let context):
            return "\(describePath(context.codingPath)): data corrupted"
        @unknown default:
            return "decoding failed"
        }
    }
}

private struct TerminalListResponse: Codable, Sendable {
    let terminals: [TerminalRecord]
}

private struct ExternalTerminalListResponse: Codable, Sendable {
    let sessions: [ExternalTerminal]
}

private struct StopTerminalResponse: Codable, Sendable {
    let stopped: Bool
}

private struct HandOverRequestBody: Encodable, Sendable {
    enum CodingKeys: String, CodingKey {
        case targetHost = "target_host"
        case reason
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeNil(forKey: .targetHost)
        try container.encodeNil(forKey: .reason)
    }
}
