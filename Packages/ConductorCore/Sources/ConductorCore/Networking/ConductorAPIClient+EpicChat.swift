import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct EpicDecisionPage: Equatable, Sendable {
    public let decisions: [EpicDecision]
    public let rawCount: Int

    public init(decisions: [EpicDecision], rawCount: Int) {
        self.decisions = decisions
        self.rawCount = rawCount
    }
}

extension ConductorAPIClient {
    // MARK: - Epic chat

    public func epicChat(epicId: String) async throws -> EpicChatSnapshot {
        let segment = try Self.percentEncodedSegment(epicId)
        return try await get("/api/v1/conductor/epics/\(segment)/autopilot-chat")
    }

    public func sendEpicMessage(
        epicId: String,
        message: String,
        harness: String? = nil,
        model: String? = nil,
        effort: String? = nil
    ) async throws -> EpicSendOutcome {
        let segment = try Self.percentEncodedSegment(epicId)
        let body = try Self.encodeBody(
            EpicSendRequest(
                message: message,
                harness: harness,
                model: model,
                effort: effort
            )
        )
        var request = try makeRequest(
            method: "POST",
            path: "/api/v1/conductor/epics/\(segment)/autopilot-chat"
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
                    EpicQueuedResponse.self,
                    from: response.body
                )
                return .queued(decoded.queuedMessages)
            } catch {
                throw ConductorAPIError.decoding("queued messages decode failed")
            }
        default:
            try verifyStatus(response)
            throw ConductorAPIError.unexpectedResponse(status: response.statusCode)
        }
    }

    public func epicTurnStream(
        epicId: String
    ) async throws -> AsyncThrowingStream<CodingTurnEvent, any Error> {
        let segment = try Self.percentEncodedSegment(epicId)
        return try await turnEvents(
            path: "/api/v1/conductor/epics/\(segment)/autopilot-chat/stream"
        )
    }

    public func stopEpicTurn(epicId: String) async throws -> [CodingQueuedMessage] {
        let segment = try Self.percentEncodedSegment(epicId)
        do {
            let response: EpicStopResponse = try await post(
                "/api/v1/conductor/epics/\(segment)/autopilot-chat/stop",
                body: nil,
                as: EpicStopResponse.self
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

    public func newEpicChat(epicId: String) async throws -> EpicChatSnapshot {
        let segment = try Self.percentEncodedSegment(epicId)
        return try await post(
            "/api/v1/conductor/epics/\(segment)/autopilot-chat/new",
            body: nil,
            as: EpicChatSnapshot.self
        )
    }

    public func compactEpicChat(epicId: String) async throws {
        let segment = try Self.percentEncodedSegment(epicId)
        let request = try makeRequest(
            method: "POST",
            path: "/api/v1/conductor/epics/\(segment)/autopilot-chat/compact"
        )
        let response = try await sendTransport(request, untilStream: true)
        try verifyStatus(response)
    }

    public func epicSessions(epicId: String) async throws -> [ConductorSessionEntry] {
        let segment = try Self.percentEncodedSegment(epicId)
        let list: LossyArray<ConductorSessionEntry> = try await get(
            "/api/v1/conductor/epics/\(segment)/autopilot-chat/sessions"
        )
        return list.values
    }

    public func epicActions(
        epicId: String,
        sessionId: String? = nil
    ) async throws -> EpicActionList {
        let segment = try Self.percentEncodedSegment(epicId)
        var query: [URLQueryItem] = []
        if let sessionId {
            query.append(URLQueryItem(name: "session_id", value: sessionId))
        }
        return try await get(
            "/api/v1/conductor/epics/\(segment)/autopilot-chat/actions",
            query: query
        )
    }

    // MARK: - Sessions, queue, options

    public func epicSession(id: String) async throws -> EpicChatSession {
        let segment = try Self.percentEncodedSegment(id)
        return try await get("/api/v1/conductor/sessions/\(segment)")
    }

    public func conductorSessionQueue(sessionId: String) async throws -> [CodingQueuedMessage] {
        let segment = try Self.percentEncodedSegment(sessionId)
        let response: CodingQueueResponse = try await get(
            "/api/v1/conductor/sessions/\(segment)/queue"
        )
        return response.queuedMessages
    }

    public func removeQueuedConductorMessage(
        sessionId: String,
        messageId: String
    ) async throws {
        let sessionSegment = try Self.percentEncodedSegment(sessionId)
        let messageSegment = try Self.percentEncodedSegment(messageId)
        let request = try makeRequest(
            method: "DELETE",
            path: "/api/v1/conductor/sessions/\(sessionSegment)/queue/\(messageSegment)"
        )
        try await performNoContent(request)
    }

    public func conductorOptions(role: String) async throws -> CodingChatOptions {
        try await get(
            "/api/v1/conductor/options",
            query: [URLQueryItem(name: "role", value: role)]
        )
    }

    // MARK: - Epic mode, policy and decisions

    public func epicPolicy(epicId: String) async throws -> EpicPolicy {
        let segment = try Self.percentEncodedSegment(epicId)
        return try await get("/api/tracker/v1/items/\(segment)/auto-drive-policy")
    }

    public func setEpicMode(epicId: String, mode: EpicMode) async throws -> EpicPolicy {
        let segment = try Self.percentEncodedSegment(epicId)
        let body = try Self.encodeBody(EpicModeRequest(mode: mode.rawValue))
        var request = try makeRequest(
            method: "PUT",
            path: "/api/tracker/v1/items/\(segment)/mode"
        )
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await perform(request, as: EpicPolicy.self)
    }

    public func epicDecisionPage(
        epicId: String,
        limit: Int = 200,
        offset: Int = 0
    ) async throws -> EpicDecisionPage {
        let segment = try Self.percentEncodedSegment(epicId)
        let list: LossyArray<EpicDecision> = try await get(
            "/api/tracker/v1/items/\(segment)/decisions",
            query: [
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "offset", value: String(offset)),
            ]
        )
        return EpicDecisionPage(decisions: list.values, rawCount: list.rawCount)
    }

    public func epicDecisions(
        epicId: String,
        limit: Int = 200,
        offset: Int = 0
    ) async throws -> [EpicDecision] {
        try await epicDecisionPage(epicId: epicId, limit: limit, offset: offset).decisions
    }

    public func overrideEpicDecision(
        epicId: String,
        decisionId: String,
        decision: String,
        reopen: Bool
    ) async throws -> EpicDecision {
        let epicSegment = try Self.percentEncodedSegment(epicId)
        let decisionSegment = try Self.percentEncodedSegment(decisionId)
        let body = try Self.encodeBody(
            EpicDecisionOverrideRequest(decision: decision, reopen: reopen)
        )
        return try await post(
            "/api/tracker/v1/items/\(epicSegment)/decisions/\(decisionSegment)/override",
            body: body,
            as: EpicDecision.self
        )
    }

    public func promoteEpicDecision(
        decisionId: String,
        text: String? = nil
    ) async throws -> EpicPromotion {
        let body = try Self.encodeBody(
            EpicPromoteRequest(decisionId: decisionId, text: text)
        )
        return try await post(
            "/api/v1/judgments/orders/promote",
            body: body,
            as: EpicPromotion.self
        )
    }

    // MARK: - Tracker items

    /// One tracker item with its links, by id (Ticket Quick-View, HARN-5397 D5).
    public func trackerItem(id: String) async throws -> TicketItem {
        let segment = try Self.percentEncodedSegment(id)
        return try await get("/api/tracker/v1/items/\(segment)")
    }

    /// One tracker item with its links, by ticket key (Ticket Quick-View, HARN-5397 D5).
    public func trackerItem(key: String) async throws -> TicketItem {
        let segment = try Self.percentEncodedSegment(key)
        return try await get("/api/tracker/v1/items/by-key/\(segment)")
    }

    // MARK: - Roadmap

    public func projectRoadmap(
        projectID: String,
        includeClosed: Bool = false
    ) async throws -> [RoadmapEpic] {
        let segment = try Self.percentEncodedSegment(projectID)
        let response: RoadmapResponse = try await get(
            "/api/tracker/v1/projects/\(segment)/roadmap",
            query: [
                URLQueryItem(name: "include_closed", value: includeClosed ? "true" : "false")
            ]
        )
        return response.epics
    }

    /// Every task of the project, read in pages of 1000 until the server's `total` is reached.
    /// An empty page also ends the read, so a server that under-reports `total` cannot loop.
    public func projectTasks(projectID: String) async throws -> [RoadmapTask] {
        let segment = try Self.percentEncodedSegment(projectID)
        var tasks: [RoadmapTask] = []
        var offset = 0
        while true {
            let page: RoadmapTaskPage = try await get(
                "/api/tracker/v1/projects/\(segment)/items",
                query: [
                    URLQueryItem(name: "level", value: "task"),
                    URLQueryItem(name: "include_goal", value: "false"),
                    URLQueryItem(name: "limit", value: "1000"),
                    URLQueryItem(name: "offset", value: String(offset)),
                ]
            )
            tasks.append(contentsOf: page.items)
            offset += page.items.count
            if page.items.isEmpty || offset >= page.total {
                break
            }
        }
        return tasks
    }
}

private struct RoadmapResponse: Decodable, Sendable {
    let epics: [RoadmapEpic]

    enum CodingKeys: String, CodingKey {
        case epics
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let wrappers = lenientDecode(
            [FailableDecodable<RoadmapEpic>].self,
            from: container,
            forKey: .epics
        ) ?? []
        epics = wrappers.compactMap(\.value)
    }
}

private struct EpicSendRequest: Encodable, Sendable {
    let message: String
    let harness: String?
    let model: String?
    let effort: String?

    enum CodingKeys: String, CodingKey {
        case message
        case harness
        case model
        case effort
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(message, forKey: .message)
        try container.encodeIfPresent(harness, forKey: .harness)
        try container.encodeIfPresent(model, forKey: .model)
        try container.encodeIfPresent(effort, forKey: .effort)
    }
}

private struct EpicQueuedResponse: Decodable, Sendable {
    let queuedMessages: [CodingQueuedMessage]

    enum CodingKeys: String, CodingKey {
        case queuedMessage = "queued_message"
        case queuedMessages = "queued_messages"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let wrappers = lenientDecode(
            [FailableDecodable<CodingQueuedMessage>].self,
            from: container,
            forKey: .queuedMessages
        )
        if let wrappers {
            queuedMessages = wrappers.compactMap(\.value)
        } else if let single = lenientDecode(
            CodingQueuedMessage.self,
            from: container,
            forKey: .queuedMessage
        ) {
            queuedMessages = [single]
        } else {
            queuedMessages = []
        }
    }
}

private struct EpicStopResponse: Decodable, Sendable {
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

private struct EpicModeRequest: Encodable, Sendable {
    let mode: String
}

private struct EpicDecisionOverrideRequest: Encodable, Sendable {
    let decision: String
    let reopen: Bool
}

private struct EpicPromoteRequest: Encodable, Sendable {
    let decisionId: String
    let text: String?

    enum CodingKeys: String, CodingKey {
        case decisionId = "decision_id"
        case text
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(decisionId, forKey: .decisionId)
        try container.encodeIfPresent(text, forKey: .text)
    }
}
