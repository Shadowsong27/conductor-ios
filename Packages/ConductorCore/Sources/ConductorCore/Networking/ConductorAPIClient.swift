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
        transport: HTTPTransport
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

    public func repos() async throws -> [RepoRef] {
        let list: LossyArray<RepoRef> = try await get("/api/tracker/v1/repos")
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

    public func deskDecisions() async throws -> DeskDecisionList {
        try await get("/api/v1/conductor/desk/decisions")
    }

    public func deskForeground() async throws -> [DeskDecision] {
        let list: DeskForegroundList = try await get("/api/v1/conductor/desk/foreground")
        return list.foreground
    }

    public func answerDecision(
        id: String,
        text: String,
        optionId: String?
    ) async throws {
        let segment = try Self.percentEncodedSegment(id)
        let body = try Self.encodeBody(
            DecisionAnswerRequest(text: text, optionId: optionId)
        )
        _ = try await post(
            "/api/v1/conductor/desk/decisions/\(segment)/answer",
            body: body,
            as: DiscardResponse.self
        )
    }

    public func decisionChat(id: String) async throws -> ConductorSessionEntry? {
        let segment = try Self.percentEncodedSegment(id)
        let response: DecisionChatResponse = try await get(
            "/api/v1/conductor/desk/decisions/\(segment)/chat"
        )
        return response.session
    }

    public func openDecisionChat(id: String) async throws -> ConductorSessionEntry {
        let segment = try Self.percentEncodedSegment(id)
        let response: DecisionChatResponse = try await post(
            "/api/v1/conductor/desk/decisions/\(segment)/chat",
            body: nil,
            as: DecisionChatResponse.self
        )
        guard let session = response.session else {
            throw ConductorAPIError.decoding("session: key not found")
        }
        return session
    }

    public func continueDecisionChat(id: String) async throws -> ConductorSessionEntry {
        let segment = try Self.percentEncodedSegment(id)
        let response: DecisionChatResponse = try await post(
            "/api/v1/conductor/desk/decisions/\(segment)/chat/continue",
            body: nil,
            as: DecisionChatResponse.self
        )
        guard let session = response.session else {
            throw ConductorAPIError.decoding("session: key not found")
        }
        return session
    }

    public func conductorChats() async throws -> [ConductorChatRef] {
        let response: ConductorChatList = try await get("/api/v1/conductor/chats")
        return response.chats
    }

    public func conductorSession(id: String) async throws -> ConductorSessionView {
        let segment = try Self.percentEncodedSegment(id)
        return try await get("/api/v1/conductor/sessions/\(segment)")
    }

    public func sendConductorMessage(
        sessionId: String,
        message: String,
        sendId: UUID? = nil
    ) async throws -> SendOutcome {
        let segment = try Self.percentEncodedSegment(sessionId)
        let body = try Self.encodeBody(
            SendMessageRequest(message: message, sendId: sendId)
        )
        var request = try makeRequest(
            method: "POST",
            path: "/api/v1/conductor/sessions/\(segment)/messages"
        )
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let response = try await sendTransport(request, untilStream: true)
        switch response.statusCode {
        case 200:
            return .started
        case 202:
            do {
                let decoded = try ConductorJSON.decoder().decode(
                    QueuedMessagesResponse.self,
                    from: response.body
                )
                return .queued(decoded.messages)
            } catch {
                throw ConductorAPIError.decoding(Self.describeDecodingFailure(error))
            }
        default:
            try verifyStatus(response)
            throw ConductorAPIError.unexpectedResponse(status: response.statusCode)
        }
    }

    public func stopConductorTurn(sessionId: String) async throws {
        let segment = try Self.percentEncodedSegment(sessionId)
        _ = try await post(
            "/api/v1/conductor/sessions/\(segment)/stop",
            body: nil,
            as: StopTurnResponse.self
        )
    }

    public func startMainConductorChat() async throws -> ConductorSessionEntry {
        try await post(
            "/api/v1/conductor/all/sessions",
            body: nil,
            as: ConductorSessionEntry.self
        )
    }

    public func codingChats() async throws -> [CodingChatSummary] {
        let response: CodingChatListResponse = try await get("/api/v1/coding-chats")
        return response.chats
    }

    public func externalCodingSessions(limit: Int = 200) async throws -> [ExternalCodingSession] {
        let response: ExternalCodingSessionListResponse = try await get(
            "/api/v1/coding-chats/external",
            query: [URLQueryItem(name: "limit", value: String(limit))]
        )
        return response.sessions
    }

    public func codingChatOptions(chatId: String) async throws -> CodingChatOptions? {
        do {
            return try await codingChat(id: chatId).options
        } catch let error as ConductorAPIError {
            if case .server(let status, _, _) = error, status == 404 {
                return nil
            }
            throw error
        }
    }

    public func codingOptions() async throws -> CodingChatOptions {
        try await get("/api/v1/coding-chats/options")
    }

    public func createCodingChat(_ request: CodingChatCreate) async throws -> CodingChatSummary {
        try await postJSON(path: "/api/v1/coding-chats", body: request, timeout: 60)
    }

    public func codingChat(id: String) async throws -> CodingChatView {
        let segment = try Self.percentEncodedSegment(id)
        return try await get("/api/v1/coding-chats/\(segment)")
    }

    public func startCodingTurn(
        chatId: String,
        _ request: CodingTurnRequest
    ) async throws -> CodingTurnSendResult {
        let segment = try Self.percentEncodedSegment(chatId)
        return try await postJSON(
            path: "/api/v1/coding-chats/\(segment)/turns",
            body: request
        )
    }

    public func compactCodingChat(chatId: String) async throws -> CodingTurnStarted {
        let segment = try Self.percentEncodedSegment(chatId)
        return try await post(
            "/api/v1/coding-chats/\(segment)/compact",
            body: nil,
            as: CodingTurnStarted.self
        )
    }

    public func codingChatQueue(chatId: String) async throws -> [CodingQueuedMessage] {
        let segment = try Self.percentEncodedSegment(chatId)
        let response: CodingQueueResponse = try await get(
            "/api/v1/coding-chats/\(segment)/queue"
        )
        return response.queuedMessages
    }

    public func removeQueuedCodingMessage(
        chatId: String,
        messageId: String
    ) async throws {
        let chatSegment = try Self.percentEncodedSegment(chatId)
        let messageSegment = try Self.percentEncodedSegment(messageId)
        let request = try makeRequest(
            method: "DELETE",
            path: "/api/v1/coding-chats/\(chatSegment)/queue/\(messageSegment)"
        )
        try await performNoContent(request)
    }

    public func codingTurnStream(path: String) async throws -> AsyncThrowingStream<CodingTurnEvent, any Error> {
        guard path.hasPrefix("/api/v1/coding-chats/") else {
            throw ConductorAPIError.unexpectedResponse(status: 0)
        }
        return try await turnEvents(path: path)
    }

    func turnEvents(path: String) async throws -> AsyncThrowingStream<CodingTurnEvent, any Error> {
        var request = try makeRequest(method: "GET", path: path)
        request.timeoutInterval = 300
        let lineStream: HTTPLineStream
        do {
            lineStream = try await transport.lines(request)
        } catch {
            throw Self.streamError(from: error)
        }
        if !(200..<300).contains(lineStream.statusCode) {
            var body = ""
            do {
                for try await line in lineStream.lines {
                    if !body.isEmpty {
                        body.append("\n")
                    }
                    body.append(line)
                }
            } catch {
                throw Self.streamError(from: error)
            }
            try verifyStatus(
                HTTPResponse(
                    statusCode: lineStream.statusCode,
                    headers: lineStream.headers,
                    body: Data(body.utf8)
                )
            )
            throw ConductorAPIError.unexpectedResponse(status: lineStream.statusCode)
        }
        let source = UncheckedSendable(lineStream.lines)
        return AsyncThrowingStream<CodingTurnEvent, any Error> { continuation in
            let task = Task {
                do {
                    for try await line in source.value {
                        if Task.isCancelled {
                            break
                        }
                        continuation.yield(CodingTurnEvent.decode(line: line))
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish(throwing: CancellationError())
                } catch {
                    continuation.finish(throwing: Self.streamError(from: error))
                }
            }
            continuation.onTermination = { @Sendable _ in
                task.cancel()
            }
        }
    }

    public func stopCodingTurn(chatId: String) async throws -> [CodingQueuedMessage] {
        let segment = try Self.percentEncodedSegment(chatId)
        do {
            let response: CodingStopResponse = try await post(
                "/api/v1/coding-chats/\(segment)/stop",
                body: nil,
                as: CodingStopResponse.self
            )
            return response.queuedMessages
        } catch let error as ConductorAPIError {
            if case .server(let status, let code, _) = error,
               status == 409,
               code == "no_turn_in_progress"
            {
                return []
            }
            throw error
        }
    }

    public func openCodingChatTerminal(chatId: String) async throws -> TerminalRecord {
        let segment = try Self.percentEncodedSegment(chatId)
        return try await post(
            "/api/v1/coding-chats/\(segment)/open-terminal",
            body: nil,
            as: TerminalRecord.self
        )
    }

    public func closeCodingChat(id: String) async throws -> CodingChatSummary {
        let segment = try Self.percentEncodedSegment(id)
        let request = try makeRequest(
            method: "DELETE",
            path: "/api/v1/coding-chats/\(segment)"
        )
        return try await perform(request, as: CodingChatSummary.self)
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
        var externalSource: ExternalTerminalSource?
        var workspaceId: String?
        switch target {
        case .conductor(let id):
            let segment = try Self.percentEncodedSegment(id)
            path = "/api/v1/terminals/\(segment)/ws"
        case .external(let name, let source, let workspace):
            let segment = try Self.percentEncodedSegment(name)
            path = "/api/v1/terminals/external/\(segment)/ws"
            externalSource = source
            workspaceId = workspace
        }
        var request = try makeRequest(method: "GET", path: path)
        guard let currentURL = request.url,
              var components = URLComponents(url: currentURL, resolvingAgainstBaseURL: false)
        else {
            throw ConductorAPIError.transport(.badURL)
        }
        components.scheme = "wss"
        var query = "cols=\(cols)&rows=\(rows)&observe=\(observe ? 1 : 0)"
        if externalSource == .herdr {
            query += "&source=herdr"
            if let workspaceId, !workspaceId.isEmpty {
                guard let encoded = workspaceId.addingPercentEncoding(
                    withAllowedCharacters: Self.queryValueAllowed
                ) else {
                    throw ConductorAPIError.transport(.badURL)
                }
                query += "&workspace_id=\(encoded)"
            }
        }
        components.percentEncodedQuery = query
        guard let streamURL = components.url else {
            throw ConductorAPIError.transport(.badURL)
        }
        request.url = streamURL
        request.timeoutInterval = 30
        return request
    }

    func get<T: Decodable>(
        _ path: String,
        query: [URLQueryItem] = []
    ) async throws -> T {
        let request = try makeRequest(method: "GET", path: path, query: query)
        return try await perform(request, as: T.self)
    }

    func post<Response: Decodable>(
        _ path: String,
        body: Data?,
        as type: Response.Type
    ) async throws -> Response {
        var request = try makeRequest(method: "POST", path: path)
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await perform(request, as: type)
    }

    func postJSON<Body: Encodable, Response: Decodable>(
        path: String,
        body: Body,
        timeout: TimeInterval? = nil
    ) async throws -> Response {
        let encoded: Data
        do {
            encoded = try ConductorJSON.encoder().encode(body)
        } catch {
            throw ConductorAPIError.decoding("request body encoding failed")
        }
        var urlRequest = try makeRequest(method: "POST", path: path)
        if let timeout {
            urlRequest.timeoutInterval = timeout
        }
        urlRequest.httpBody = encoded
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await perform(urlRequest, as: Response.self)
    }

    static func encodeBody<T: Encodable>(_ value: T) throws -> Data {
        do {
            return try ConductorJSON.encoder().encode(value)
        } catch {
            throw ConductorAPIError.decoding("request body encoding failed")
        }
    }

    func makeRequest(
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
    private static let queryValueAllowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    static func percentEncodedSegment(_ text: String) throws -> String {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed),
              !encoded.isEmpty
        else {
            throw ConductorAPIError.transport(.badURL)
        }
        return encoded
    }

    func perform<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let response = try await sendTransport(request, untilStream: false)
        try verifyStatus(response)
        guard (try? JSONSerialization.jsonObject(with: response.body)) != nil else {
            throw ConductorAPIError.unexpectedResponse(status: response.statusCode)
        }
        do {
            return try ConductorJSON.decoder().decode(T.self, from: response.body)
        } catch {
            throw ConductorAPIError.decoding(Self.describeDecodingFailure(error))
        }
    }

    /// Sends a request whose success answer is a 2xx with no body (for example a 204).
    func performNoContent(_ request: URLRequest) async throws {
        let response = try await sendTransport(request, untilStream: false)
        try verifyStatus(response)
    }

    private static func streamError(from error: Error) -> any Error {
        if error is CancellationError {
            return CancellationError()
        }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled {
                return CancellationError()
            }
            return ConductorAPIError.transport(urlError.code)
        }
        if error is ConductorAPIError {
            return error
        }
        return ConductorAPIError.transport(.unknown)
    }

    func sendTransport(
        _ request: URLRequest,
        untilStream: Bool
    ) async throws -> HTTPResponse {
        do {
            if untilStream {
                return try await transport.sendUntilStream(request)
            }
            return try await transport.send(request)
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
    }

    func verifyStatus(_ response: HTTPResponse) throws {
        switch response.statusCode {
        case 200..<300:
            return
        case 401:
            throw ConductorAPIError.unauthorized
        case 429:
            throw ConductorAPIError.rateLimited(retryAfter: Self.retryAfter(from: response.headers))
        case 300..<400:
            throw ConductorAPIError.unexpectedResponse(status: response.statusCode)
        case 400..<600:
            let info = Self.errorInfo(from: response.body)
            throw ConductorAPIError.server(
                status: response.statusCode,
                code: info.code,
                message: info.message
            )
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

private struct DecisionAnswerRequest: Encodable, Sendable {
    let text: String
    let optionId: String?

    enum CodingKeys: String, CodingKey {
        case text
        case optionId = "option_id"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        try container.encode(optionId, forKey: .optionId)
    }
}

private struct SendMessageRequest: Encodable, Sendable {
    let message: String
    let sendId: UUID?

    enum CodingKeys: String, CodingKey {
        case message
        case sendId = "send_id"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(message, forKey: .message)
        if let sendId {
            try container.encode(sendId.uuidString, forKey: .sendId)
        }
    }
}

private struct DiscardResponse: Decodable, Sendable {
    init(from decoder: Decoder) throws {}
}

private struct CodingChatListResponse: Decodable, Sendable {
    let chats: [CodingChatSummary]

    enum CodingKeys: String, CodingKey {
        case chats
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let wrappers = lenientDecode(
            [FailableDecodable<CodingChatSummary>].self,
            from: container,
            forKey: .chats
        ) ?? []
        chats = wrappers.compactMap(\.value)
    }
}

private struct ExternalCodingSessionListResponse: Decodable, Sendable {
    let sessions: [ExternalCodingSession]

    enum CodingKeys: String, CodingKey {
        case sessions
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessions = lenientDecode(
            LossyArray<ExternalCodingSession>.self,
            from: container,
            forKey: .sessions
        )?.values ?? []
    }
}

private struct CodingStopResponse: Decodable, Sendable {
    let stopped: Bool
    let queuedMessages: [CodingQueuedMessage]

    enum CodingKeys: String, CodingKey {
        case stopped
        case queuedMessages = "queued_messages"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stopped = container.lenientBool(forKey: .stopped)
        let wrappers = lenientDecode(
            [FailableDecodable<CodingQueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) ?? []
        queuedMessages = wrappers.compactMap(\.value)
    }
}

struct CodingQueueResponse: Decodable, Sendable {
    let queuedMessages: [CodingQueuedMessage]

    enum CodingKeys: String, CodingKey {
        case queuedMessages = "queued_messages"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let wrappers = lenientDecode(
            [FailableDecodable<CodingQueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) ?? []
        queuedMessages = wrappers.compactMap(\.value)
    }
}

private struct DecisionChatResponse: Decodable, Sendable {
    let session: ConductorSessionEntry?
}

private struct QueuedMessagesResponse: Decodable, Sendable {
    let messages: [QueuedMessage]

    enum CodingKeys: String, CodingKey {
        case queuedMessage = "queued_message"
        case queuedMessages = "queued_messages"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let wrappers = lenientDecode(
            [FailableDecodable<QueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) {
            messages = wrappers.compactMap(\.value)
        } else if let single = lenientDecode(QueuedMessage.self, from: container, forKey: .queuedMessage) {
            messages = [single]
        } else {
            messages = []
        }
    }
}

private struct StopTurnResponse: Decodable, Sendable {
    let stopped: Bool
    let queuedMessages: [QueuedMessage]

    enum CodingKeys: String, CodingKey {
        case stopped
        case queuedMessages = "queued_messages"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        stopped = container.lenientBool(forKey: .stopped)
        let wrappers = lenientDecode(
            [FailableDecodable<QueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        ) ?? []
        queuedMessages = wrappers.compactMap(\.value)
    }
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
