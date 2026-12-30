import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private enum EpicTestFixtures {
    static let epicID = "epic-1"

    static func success(_ json: String, status: Int = 200) -> Result<HTTPResponse, any Error> {
        .success(jsonResponse(status, json))
    }

    static func serverError(_ status: Int, code: String, message: String) -> HTTPResponse {
        jsonResponse(status, "{\"detail\": {\"code\": \"\(code)\", \"message\": \"\(message)\"}}")
    }

    static func failure(_ status: Int, code: String, message: String) -> Result<HTTPResponse, any Error> {
        .success(serverError(status, code: code, message: message))
    }

    static func user(_ text: String) -> String {
        "{\"role\": \"user\", \"text\": \"\(text)\"}"
    }

    static func assistant(_ text: String) -> String {
        "{\"role\": \"assistant\", \"parts\": [{\"type\": \"text\", \"text\": \"\(text)\"}]}"
    }

    static func queuedMessage(_ id: String, _ text: String) -> String {
        "{\"id\": \"\(id)\", \"text\": \"\(text)\"}"
    }

    static func snapshot(
        agentReady: Bool = true,
        sessionId: String? = nil,
        status: String = "open",
        turns: Int = 0,
        turnInProgress: Bool = false,
        messages: [String] = [],
        queued: [String] = []
    ) -> String {
        let session: String
        if let sessionId {
            session = """
            {
              "id": "\(sessionId)",
              "number": 1,
              "harness": "claude",
              "model": "m-claude",
              "effort": "medium",
              "status": "\(status)",
              "turns": \(turns),
              "usage": null,
              "opened_at": "2026-12-29T10:00:00Z",
              "messages": [\(messages.joined(separator: ","))],
              "queued_messages": [\(queued.joined(separator: ","))]
            }
            """
        } else {
            session = "null"
        }
        return """
        {
          "epic_id": "\(epicID)",
          "agent_ready": \(agentReady),
          "session": \(session),
          "turn_in_progress": \(turnInProgress)
        }
        """
    }

    static func policy(epicMode: String = "paused", brief: String? = nil) -> String {
        let briefJSON = brief.map { "\"\($0)\"" } ?? "null"
        return """
        {
          "epic_id": "\(epicID)",
          "epic_mode": "\(epicMode)",
          "revision": 1,
          "delivery_mode": "standard",
          "auto_drive_policy": {
            "north_star_brief": \(briefJSON),
            "guardrails": ["Never waive boards."],
            "ui_design_board": "required",
            "release_closeout": "manual",
            "low_stakes_defaults": "ask"
          }
        }
        """
    }

    static let options = """
    {
      "harnesses": [
        {
          "harness": "claude",
          "chat_ready": true,
          "models": [
            {"model": "m-claude", "efforts": ["low", "medium", "high"]},
            {"model": "m-claude-high", "efforts": ["high"]}
          ]
        }
      ],
      "default_harness": "claude",
      "default_model": "m-claude",
      "default_effort": "medium"
    }
    """

    static func sessionEntry(
        id: String,
        status: String = "open",
        turns: Int = 0,
        title: String? = nil
    ) -> String {
        let titleJSON = title.map { "\"\($0)\"" } ?? "null"
        return """
        {"id": "\(id)", "status": "\(status)", "turns": \(turns), "title": \(titleJSON), "opened_at": "2026-12-29T10:00:00Z"}
        """
    }

    static func pastSession(
        id: String,
        status: String = "closed",
        messages: [String] = [],
        turnInProgress: Bool = false
    ) -> String {
        """
        {
          "id": "\(id)",
          "status": "\(status)",
          "turns": \(messages.count),
          "harness": "claude",
          "model": "m-claude",
          "effort": "medium",
          "opened_at": "2026-12-29T09:00:00Z",
          "closed_at": "2026-12-29T09:30:00Z",
          "messages": [\(messages.joined(separator: ","))],
          "queued_messages": [],
          "turn_in_progress": \(turnInProgress)
        }
        """
    }

    static func action(
        id: String,
        kind: String = "answer",
        at: String = "2026-12-29T10:00:00Z",
        decisionStatus: String = "active"
    ) -> String {
        """
        {"id": "\(id)", "kind": "\(kind)", "at": "\(at)", "item_key": "HARN-1", "decision": {"id": "d-\(id)", "question": "Q", "decision": "D", "rationale": "R", "status": "\(decisionStatus)"}}
        """
    }

    static func actions(
        sessionId: String? = nil,
        turns: Int = 0,
        turnInProgress: Bool = false,
        truncated: Bool = false,
        actionJSON: [String] = []
    ) -> String {
        let sessionJSON = sessionId.map { "{\"id\": \"\($0)\", \"turns\": \(turns)}" } ?? "null"
        return """
        {"session": \(sessionJSON), "turn_in_progress": \(turnInProgress), "truncated": \(truncated), "actions": [\(actionJSON.joined(separator: ","))]}
        """
    }

    static func activateResponses(
        snapshot: String = EpicTestFixtures.snapshot(sessionId: "s1", turns: 1),
        mode: String = "paused",
        brief: String? = nil,
        sessions: String = "[]",
        options: String = EpicTestFixtures.options,
        actions: String = EpicTestFixtures.actions(sessionId: "s1", turns: 1)
    ) -> [Result<HTTPResponse, any Error>] {
        [
            success(snapshot),
            success(policy(epicMode: mode, brief: brief)),
            success(sessions),
            success(options),
            success(actions),
        ]
    }
}

private final class EpicStreamStubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [Result<HTTPResponse, any Error>]
    private var recorded: [URLRequest] = []
    private let streamStatus: Int
    private let streamBody: String
    private var continuation: AsyncThrowingStream<String, any Error>.Continuation?
    private var streamFinished = false

    init(
        responses: [Result<HTTPResponse, any Error>],
        streamStatus: Int = 200,
        streamBody: String = ""
    ) {
        self.responses = responses
        self.streamStatus = streamStatus
        self.streamBody = streamBody
    }

    var requests: [URLRequest] {
        lock.withLock { recorded }
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let next: Result<HTTPResponse, any Error>? = lock.withLock {
            recorded.append(request)
            guard !responses.isEmpty else {
                return nil
            }
            return responses.removeFirst()
        }
        guard let next else {
            throw StubError.exhausted
        }
        switch next {
        case .success(let response):
            return response
        case .failure(let error):
            throw error
        }
    }

    func lines(_ request: URLRequest) async throws -> HTTPLineStream {
        let (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        let (status, body, finished, previous): (Int, String, Bool, AsyncThrowingStream<String, any Error>.Continuation?) = lock.withLock {
            recorded.append(request)
            let status = streamStatus
            let body = streamBody
            let finished = streamFinished
            let previous = self.continuation
            if status == 200, !finished {
                self.continuation = continuation
            } else {
                self.continuation = nil
            }
            return (status, body, finished, previous)
        }
        previous?.finish()
        if status != 200 {
            if !body.isEmpty {
                continuation.yield(body)
            }
            continuation.finish()
        } else if finished {
            continuation.finish()
        }
        return HTTPLineStream(statusCode: status, headers: [:], lines: stream)
    }

    func waitForStream(timeout: Int = 4000) async -> Bool {
        for _ in 0..<timeout {
            let ready = lock.withLock { continuation != nil }
            if ready {
                return true
            }
            await Task.yield()
        }
        return false
    }

    func yieldLine(_ line: String) {
        lock.lock()
        let current = continuation
        lock.unlock()
        current?.yield(line)
    }

    func finishStream() {
        lock.lock()
        streamFinished = true
        let current = continuation
        continuation = nil
        lock.unlock()
        current?.finish()
    }
}

final class EpicChatCoreTests: XCTestCase {
    @MainActor
    private func waitUntil(
        timeout: Int = 4000,
        _ condition: @MainActor () -> Bool
    ) async {
        for _ in 0..<timeout {
            if condition() {
                return
            }
            await Task.yield()
        }
        XCTFail("condition not met before timeout")
    }

    @MainActor
    private func makeCore(
        responses: [Result<HTTPResponse, any Error>],
        now: @escaping @MainActor () -> Date = { Date() },
        sleep: @escaping @MainActor (TimeInterval) async -> Void = { _ in
            await Task.yield()
        }
    ) throws -> (EpicChatCore, StubTransport) {
        let transport = StubTransport(responses: responses)
        let client = try testClient(transport: transport)
        let core = EpicChatCore(
            epicId: EpicTestFixtures.epicID,
            client: client,
            now: now,
            sleep: sleep
        )
        return (core, transport)
    }

    @MainActor
    private func makeStreamCore(
        responses: [Result<HTTPResponse, any Error>],
        streamStatus: Int = 200,
        streamBody: String = ""
    ) throws -> (EpicChatCore, EpicStreamStubTransport) {
        let transport = EpicStreamStubTransport(
            responses: responses,
            streamStatus: streamStatus,
            streamBody: streamBody
        )
        let client = try testClient(transport: transport)
        let core = EpicChatCore(
            epicId: EpicTestFixtures.epicID,
            client: client,
            sleep: { _ in await Task.yield() }
        )
        return (core, transport)
    }

    @MainActor
    private func activateControlled(
        _ core: EpicChatCore,
        _ transport: ControlledTransport,
        mode: String,
        brief: String? = nil
    ) async {
        let task = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            EpicTestFixtures.snapshot(sessionId: "s1", turns: 1)
        ))
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(transport.respondJSON(at: 1, EpicTestFixtures.policy(epicMode: mode, brief: brief)))
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(at: 2, "[]"))
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(at: 3, EpicTestFixtures.options))
        _ = await transport.waitForRequestCount(5)
        XCTAssertTrue(
            transport.respondJSON(at: 4, EpicTestFixtures.actions(sessionId: "s1", turns: 1))
        )
        await task.value
    }

    // MARK: - 3.1

    @MainActor
    func testTC1SendWithNoSessionStreamsLiveTextThenStoredReply() async throws {
        let storedSnapshot = EpicTestFixtures.snapshot(
            sessionId: "s1",
            turns: 1,
            turnInProgress: false,
            messages: [EpicTestFixtures.user("hello"), EpicTestFixtures.assistant("Done.")]
        )
        let responses = EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(),
            mode: "paused",
            actions: EpicTestFixtures.actions()
        ) + [
            .success(HTTPResponse(statusCode: 200, body: Data())),
            EpicTestFixtures.success(storedSnapshot),
        ]
        let (core, transport) = try makeStreamCore(responses: responses)

        await core.activate()
        XCTAssertEqual(core.state.mode, .paused)
        XCTAssertNil(core.state.session)

        core.setComposerText("hello")
        let sendTask = Task { @MainActor in await core.send() }
        await sendTask.value

        let streamStarted = await transport.waitForStream()
        XCTAssertTrue(streamStarted)
        XCTAssertTrue(core.state.turnInProgress)
        XCTAssertNotNil(core.state.liveTurn)
        transport.yieldLine("{\"type\":\"text\",\"text\":\"Working\"}")
        await waitUntil { core.state.liveTurn?.message.text == "Working" }

        transport.finishStream()
        await waitUntil {
            !core.state.turnInProgress && core.state.messages.count == 2
        }
        XCTAssertNil(core.state.liveTurn)
        XCTAssertNil(core.state.pendingText)
        XCTAssertEqual(core.state.messages.map(\.text), ["hello", "Done."])
        XCTAssertTrue(core.state.queuedMessages.isEmpty)
        XCTAssertNil(core.state.error)
        core.deactivate()
    }

    @MainActor
    func testTC2SendWhileTurnRunsQueuesAndShowsNoPendingBubble() async throws {
        let (core, transport) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 2, turnInProgress: true)
            ),
            EpicTestFixtures.success(
                """
                {
                  "queued_message": {"id": "q1", "text": "follow-up"},
                  "queued_messages": [
                    {"id": "q0", "text": "first"},
                    {"id": "q1", "text": "follow-up"}
                  ]
                }
                """,
                status: 202
            ),
        ])

        await core.load()
        XCTAssertTrue(core.state.turnInProgress)
        core.setComposerText("follow-up")
        await core.send()

        XCTAssertEqual(core.state.queuedMessages.map(\.id), ["q0", "q1"])
        XCTAssertNil(core.state.pendingText)
        XCTAssertNil(core.state.liveTurn)
        XCTAssertFalse(core.state.isSending)
        XCTAssertEqual(transport.requests.count, 2)
    }

    @MainActor
    func testTC3SendFailureRestoresComposerTextAndSetsError() async throws {
        let (core, _) = try makeCore(responses: [
            EpicTestFixtures.failure(503, code: "hostd_unavailable", message: "host down"),
        ])

        core.setComposerText("hello")
        await core.send()

        XCTAssertEqual(core.state.composerText, "hello")
        XCTAssertEqual(
            core.state.error,
            AppSessionCore.message(
                for: ConductorAPIError.server(
                    status: 503,
                    code: "hostd_unavailable",
                    message: "host down"
                )
            )
        )
        XCTAssertFalse(core.state.isSending)
        XCTAssertNil(core.state.pendingText)
        XCTAssertTrue(core.state.messages.isEmpty)
    }

    @MainActor
    func testTC4SendPickIsSentOnlyAfterChange() async throws {
        let responses = EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(),
            mode: "paused",
            actions: EpicTestFixtures.actions()
        ) + [
            .success(HTTPResponse(statusCode: 200, body: Data())),
            .success(HTTPResponse(statusCode: 200, body: Data())),
            EpicTestFixtures.success(EpicTestFixtures.snapshot(sessionId: "s1", turns: 1)),
        ]
        let (core, transport) = try makeStreamCore(responses: responses)

        await core.activate()
        await core.send("first")
        core.selectModel("m-claude-high")
        await core.send("second")

        let posts = transport.requests.filter { request in
            request.httpMethod == "POST"
                && request.url?.path.hasSuffix("/autopilot-chat") == true
        }
        XCTAssertEqual(posts.count, 2)

        let firstBody = try XCTUnwrap(posts[0].httpBody)
        let firstObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: firstBody) as? [String: Any]
        )
        XCTAssertEqual(Set(firstObject.keys), ["message"])

        let secondBody = try XCTUnwrap(posts[1].httpBody)
        let secondObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: secondBody) as? [String: Any]
        )
        XCTAssertEqual(Set(secondObject.keys), ["message", "harness", "model", "effort"])
        XCTAssertEqual(secondObject["harness"] as? String, "claude")
        XCTAssertEqual(secondObject["model"] as? String, "m-claude-high")
        XCTAssertEqual(secondObject["effort"] as? String, "high")

        let streamStarted = await transport.waitForStream()
        XCTAssertTrue(streamStarted)
        transport.finishStream()
        await waitUntil { !core.state.turnInProgress }
        core.deactivate()
    }

    @MainActor
    func testTC5Stream409ReadsChatAgainWithoutError() async throws {
        let storedSnapshot = EpicTestFixtures.snapshot(
            sessionId: "s1",
            turns: 1,
            turnInProgress: false,
            messages: [EpicTestFixtures.user("hello"), EpicTestFixtures.assistant("Done.")]
        )
        let responses: [Result<HTTPResponse, any Error>] = [
            EpicTestFixtures.success(EpicTestFixtures.snapshot()),
            .success(HTTPResponse(statusCode: 200, body: Data())),
            EpicTestFixtures.success(storedSnapshot),
        ]
        let (core, transport) = try makeStreamCore(
            responses: responses,
            streamStatus: 409,
            streamBody: "{\"detail\":{\"code\":\"no_turn_in_progress\",\"message\":\"none\"}}"
        )

        await core.load()
        core.setComposerText("hello")
        await core.send()

        await waitUntil { core.state.messages.count == 2 }
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.liveTurn)

        let streamRequests = transport.requests.filter { request in
            request.url?.path.hasSuffix("/autopilot-chat/stream") == true
        }
        XCTAssertEqual(streamRequests.count, 1)
        let chatReads = transport.requests.filter { request in
            request.httpMethod == "GET"
                && request.url?.path.hasSuffix("/autopilot-chat") == true
        }
        XCTAssertEqual(chatReads.count, 2)
    }

    @MainActor
    func testStopBeforeFirstSessionExistsStillSendsStopRequest() async throws {
        let (core, transport) = try makeCore(responses: [
            EpicTestFixtures.success(EpicTestFixtures.snapshot(turnInProgress: true)),
            EpicTestFixtures.success("{\"stopped\": true, \"queued_messages\": []}"),
            EpicTestFixtures.success(EpicTestFixtures.snapshot(turnInProgress: false)),
        ])

        await core.load()
        XCTAssertNil(core.state.session)
        XCTAssertTrue(core.state.turnInProgress)

        await core.stop()

        let stopRequests = transport.requests.filter {
            $0.url?.absoluteString.contains("stop") == true
        }
        XCTAssertEqual(stopRequests.count, 1)
    }

    @MainActor
    func testTC6StopMergesQueueAboveComposerText() async throws {
        let queued = [
            EpicTestFixtures.queuedMessage("q1", "first"),
            EpicTestFixtures.queuedMessage("q2", "second"),
        ]
        let (core, _) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 1,
                    turnInProgress: true,
                    queued: queued
                )
            ),
            EpicTestFixtures.success(
                """
                {
                  "stopped": true,
                  "queued_messages": [
                    {"id": "q1", "text": "first"},
                    {"id": "q2", "text": "second"}
                  ]
                }
                """
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, turnInProgress: false)
            ),
        ])

        await core.load()
        core.setComposerText("follow up")
        await core.stop()

        XCTAssertEqual(core.state.composerText, "first\nsecond\nfollow up")
        XCTAssertTrue(core.state.queuedMessages.isEmpty)
        XCTAssertFalse(core.state.isStopping)
    }

    @MainActor
    func testTC7OldChatReadArrivingLateIsDropped() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        let olderSnapshot = EpicTestFixtures.snapshot(
            sessionId: "s1",
            turns: 1,
            messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
        )
        let newerSnapshot = EpicTestFixtures.snapshot(
            sessionId: "s1",
            turns: 2,
            messages: [EpicTestFixtures.user("new"), EpicTestFixtures.assistant("new reply")]
        )

        let firstTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        let secondTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(2)

        XCTAssertTrue(transport.respondJSON(at: 1, newerSnapshot))
        await secondTask.value
        XCTAssertEqual(core.state.messages.map(\.text), ["new", "new reply"])

        XCTAssertTrue(transport.respondJSON(at: 0, olderSnapshot))
        await firstTask.value
        XCTAssertEqual(core.state.messages.map(\.text), ["new", "new reply"])
        XCTAssertEqual(core.state.session?.turns, 2)
    }

    @MainActor
    func testTC8RemoveQueuedRemovesLocalRowAndTreats404AsRemoved() async throws {
        let queued = [
            EpicTestFixtures.queuedMessage("q1", "first"),
            EpicTestFixtures.queuedMessage("q2", "second"),
        ]
        let (core, transport) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, queued: queued)
            ),
            .success(HTTPResponse(statusCode: 204, body: Data())),
            EpicTestFixtures.failure(404, code: "queued_message_not_found", message: "gone"),
        ])

        await core.load()
        await core.removeQueued(id: "q1")
        XCTAssertEqual(core.state.queuedMessages.map(\.id), ["q2"])

        await core.removeQueued(id: "q2")
        XCTAssertTrue(core.state.queuedMessages.isEmpty)
        XCTAssertNil(core.state.error)

        let deletes = transport.requests.filter { $0.httpMethod == "DELETE" }
        XCTAssertEqual(deletes.count, 2)
        XCTAssertEqual(
            deletes[0].url?.path,
            "/api/v1/conductor/sessions/s1/queue/q1"
        )
        XCTAssertEqual(
            deletes[1].url?.path,
            "/api/v1/conductor/sessions/s1/queue/q2"
        )
    }

    @MainActor
    func testEditQueuedDeletesThenPutsTextAboveDraftAndRereadsOn404() async throws {
        let queued = [EpicTestFixtures.queuedMessage("q1", "also capture")]
        let (core, transport) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, queued: queued)
            ),
            .success(HTTPResponse(statusCode: 204, body: Data())),
        ])
        await core.load()
        core.setComposerText("draft")
        let edited = await core.editQueued(id: "q1")
        XCTAssertTrue(edited)
        XCTAssertTrue(core.state.queuedMessages.isEmpty)
        XCTAssertEqual(core.state.composerText, "also capture\ndraft")
        XCTAssertEqual(
            transport.requests.last?.url?.path,
            "/api/v1/conductor/sessions/s1/queue/q1"
        )

        let (notFoundCore, notFoundTransport) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, queued: queued)
            ),
            EpicTestFixtures.failure(404, code: "queued_message_not_found", message: "gone"),
            EpicTestFixtures.success("{\"queued_messages\": []}"),
        ])
        await notFoundCore.load()
        notFoundCore.setComposerText("draft")
        let notFoundResult = await notFoundCore.editQueued(id: "q1")
        XCTAssertFalse(notFoundResult)
        XCTAssertTrue(notFoundCore.state.queuedMessages.isEmpty)
        XCTAssertEqual(notFoundCore.state.composerText, "draft")
        XCTAssertNil(notFoundCore.state.error)
        XCTAssertEqual(notFoundTransport.requests.last?.httpMethod, "GET")
        XCTAssertEqual(
            notFoundTransport.requests.last?.url?.path,
            "/api/v1/conductor/sessions/s1/queue"
        )

        let (failedCore, _) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, queued: queued)
            ),
            EpicTestFixtures.failure(500, code: "boom", message: "bad"),
        ])
        await failedCore.load()
        let failedResult = await failedCore.editQueued(id: "q1")
        XCTAssertFalse(failedResult)
        XCTAssertEqual(failedCore.state.queuedMessages.map(\.id), ["q1"])
        XCTAssertNotNil(failedCore.state.error)

        // A follow-up POST lands while the 404 re-read is in flight: it survives, the stale row goes.
        let inFlightTransport = ControlledTransport()
        let inFlightCore = EpicChatCore(
            epicId: EpicTestFixtures.epicID,
            client: try testClient(transport: inFlightTransport)
        )
        let inFlightLoad = Task { @MainActor in await inFlightCore.load() }
        _ = await inFlightTransport.waitForRequestCount(1)
        // A turn in progress makes the follow-up queue through send().
        XCTAssertTrue(inFlightTransport.respondJSON(
            at: 0,
            EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, turnInProgress: true, queued: [queued[0]])
        ))
        await inFlightLoad.value
        let inFlightEdit = Task { @MainActor in await inFlightCore.editQueued(id: "q1") }
        _ = await inFlightTransport.waitForRequestCount(2)
        XCTAssertTrue(inFlightTransport.respondJSON(
            at: 1,
            status: 404,
            "{\"detail\": {\"code\": \"queued_message_not_found\", \"message\": \"gone\"}}"
        ))
        // The queue re-read (request 2) is now pending.
        _ = await inFlightTransport.waitForRequestCount(3)
        inFlightCore.setComposerText("later")
        let inFlightSend = Task { @MainActor in await inFlightCore.send() }
        _ = await inFlightTransport.waitForRequestCount(4)
        XCTAssertEqual(inFlightTransport.requests[3].httpMethod, "POST")
        XCTAssertTrue(inFlightTransport.respondJSON(
            at: 3,
            status: 202,
            "{\"queued_messages\": [\(EpicTestFixtures.queuedMessage("q2", "later"))]}"
        ))
        await inFlightSend.value
        XCTAssertTrue(inFlightTransport.respondJSON(at: 2, "{\"queued_messages\": []}"))
        let inFlightResult = await inFlightEdit.value
        XCTAssertFalse(inFlightResult)
        XCTAssertEqual(inFlightCore.state.queuedMessages.map(\.id), ["q2"])
        XCTAssertEqual(inFlightCore.state.composerText, "")
    }

    @MainActor
    func testSelectChoicePicksHarnessAndModelAndKeepsEffortWhenOffered() async throws {
        let options = """
        {
          "harnesses": [
            {"harness": "claude", "chat_ready": true,
             "models": [{"model": "m-claude", "efforts": ["low", "medium", "high"]}]},
            {"harness": "codex", "chat_ready": true,
             "models": [
               {"model": "gpt-fixture", "efforts": ["low", "medium", "high"]},
               {"model": "gpt-mid", "efforts": ["low", "medium"]},
               {"model": "gpt-small", "efforts": ["low"]}
             ]}
          ],
          "default_harness": "claude",
          "default_model": "m-claude",
          "default_effort": "medium"
        }
        """
        let (core, _) = try makeCore(responses: EpicTestFixtures.activateResponses(options: options))
        await core.activate()

        core.selectChoice(harness: .claude, model: "m-claude")
        core.selectEffort("high")
        XCTAssertTrue(core.state.hasChangedPick)

        core.selectChoice(harness: .codex, model: "gpt-fixture")
        XCTAssertEqual(core.state.pick, EpicChatPick(harness: "codex", model: "gpt-fixture", effort: "high"))

        core.selectChoice(harness: .codex, model: "gpt-mid")
        XCTAssertEqual(core.state.pick, EpicChatPick(harness: "codex", model: "gpt-mid", effort: "medium"))

        core.selectChoice(harness: .codex, model: "gpt-small")
        XCTAssertEqual(core.state.pick, EpicChatPick(harness: "codex", model: "gpt-small", effort: "low"))
    }

    // MARK: - 3.2

    @MainActor
    func testTC1PollNewSessionAndRunningTurnFollowsStream() async throws {
        let storedSnapshot = EpicTestFixtures.snapshot(
            sessionId: "s2",
            turns: 1,
            turnInProgress: false,
            messages: [EpicTestFixtures.user("wake"), EpicTestFixtures.assistant("Done.")]
        )
        let responses = EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(sessionId: "s1", turns: 1),
            mode: "standard",
            sessions: "[\(EpicTestFixtures.sessionEntry(id: "s1", turns: 1))]",
            actions: EpicTestFixtures.actions(sessionId: "s1", turns: 1)
        ) + [
            EpicTestFixtures.success(EpicTestFixtures.actions(sessionId: "s2", turns: 0)),
            EpicTestFixtures.success("[\(EpicTestFixtures.sessionEntry(id: "s2"))]"),
            EpicTestFixtures.success(EpicTestFixtures.snapshot(sessionId: "s2", turns: 0)),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(sessionId: "s2", turns: 0, turnInProgress: true)
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(
                    sessionId: "s2",
                    turns: 0,
                    turnInProgress: true,
                    messages: [EpicTestFixtures.user("wake")]
                )
            ),
            EpicTestFixtures.success(storedSnapshot),
        ]
        let (core, transport) = try makeStreamCore(responses: responses)

        await core.activate()
        XCTAssertEqual(core.state.session?.id, "s1")

        await core.pollActions()
        XCTAssertEqual(core.state.session?.id, "s2")
        XCTAssertEqual(core.state.sessions.map(\.id), ["s2"])

        await core.pollActions()
        let streamStarted = await transport.waitForStream()
        XCTAssertTrue(streamStarted)
        XCTAssertTrue(core.state.turnInProgress)
        transport.yieldLine("{\"type\":\"text\",\"text\":\"Replying\"}")
        await waitUntil { core.state.liveTurn?.message.text == "Replying" }

        transport.finishStream()
        await waitUntil {
            !core.state.turnInProgress && core.state.messages.count == 2
        }
        XCTAssertEqual(core.state.session?.id, "s2")
        XCTAssertEqual(core.state.messages.map(\.text), ["wake", "Done."])
        core.deactivate()
    }

    @MainActor
    func testTC2PollFailureKeepsActionsAndSetsActionsError() async throws {
        let (core, _) = try makeCore(responses: EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(sessionId: "s1", turns: 1),
            mode: "autopilot",
            brief: "Brief",
            actions: EpicTestFixtures.actions(
                sessionId: "s1",
                turns: 1,
                actionJSON: [EpicTestFixtures.action(id: "a1")]
            )
        ) + [
            EpicTestFixtures.failure(500, code: "boom", message: "bad"),
        ])

        await core.activate()
        XCTAssertEqual(core.state.actions.map(\.id), ["a1"])

        await core.pollActions()
        XCTAssertEqual(core.state.actions.map(\.id), ["a1"])
        XCTAssertEqual(
            core.state.actionsError,
            AppSessionCore.message(
                for: ConductorAPIError.server(status: 500, code: "boom", message: "bad")
            )
        )
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testFirstSuccessfulPollWithoutBaselineReloadsWhenTurnStateDiffers() async throws {
        let (core, transport) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, turnInProgress: false)
            ),
            EpicTestFixtures.failure(500, code: "boom", message: "bad"),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(sessionId: "s1", turns: 1, turnInProgress: true)
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, turnInProgress: true)
            ),
        ])

        await core.load()
        XCTAssertFalse(core.state.turnInProgress)

        await core.pollActions()
        XCTAssertNotNil(core.state.actionsError)
        XCTAssertFalse(core.state.turnInProgress)

        await core.pollActions()
        XCTAssertTrue(core.state.turnInProgress)
        XCTAssertNil(core.state.actionsError)
        XCTAssertEqual(transport.requests.count, 4)
        XCTAssertEqual(
            transport.requests.last?.url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
    }

    @MainActor
    func testFirstSuccessfulPollWithoutBaselineRefreshesSessionsWhenSessionIdDiffers() async throws {
        let (core, transport) = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1, turnInProgress: false)
            ),
            EpicTestFixtures.failure(500, code: "boom", message: "bad"),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(sessionId: "s2", turns: 0)
            ),
            EpicTestFixtures.success(
                "[\(EpicTestFixtures.sessionEntry(id: "s2"))]"
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s2", turns: 0, turnInProgress: false)
            ),
        ])

        await core.load()
        XCTAssertEqual(core.state.session?.id, "s1")

        await core.pollActions()
        XCTAssertNotNil(core.state.actionsError)

        await core.pollActions()
        XCTAssertEqual(core.state.session?.id, "s2")
        XCTAssertEqual(core.state.sessions.map(\.id), ["s2"])
        XCTAssertNil(core.state.actionsError)
        XCTAssertEqual(
            transport.requests.map { $0.url?.path },
            [
                "/api/v1/conductor/epics/epic-1/autopilot-chat",
                "/api/v1/conductor/epics/epic-1/autopilot-chat/actions",
                "/api/v1/conductor/epics/epic-1/autopilot-chat/actions",
                "/api/v1/conductor/epics/epic-1/autopilot-chat/sessions",
                "/api/v1/conductor/epics/epic-1/autopilot-chat",
            ]
        )
    }

    @MainActor
    func testOlderSessionsReadDoesNotOverwriteNewChatSessions() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        let sessionsPath = "/api/v1/conductor/epics/epic-1/autopilot-chat/sessions"

        let loadTask = Task { @MainActor in await core.load() }
        var requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(
            requests[0].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 0,
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 1)
            )
        )
        await loadTask.value
        XCTAssertEqual(core.state.session?.id, "s1")

        let firstPoll = Task { @MainActor in await core.pollActions() }
        requests = await transport.waitForRequestCount(2)
        let firstActions = try XCTUnwrap(
            requests.lastIndex { $0.url?.path.hasSuffix("/autopilot-chat/actions") == true }
        )
        XCTAssertTrue(
            transport.respond(
                at: firstActions,
                with: EpicTestFixtures.serverError(500, code: "boom", message: "bad")
            )
        )
        await firstPoll.value
        XCTAssertNotNil(core.state.actionsError)

        let secondPoll = Task { @MainActor in await core.pollActions() }
        requests = await transport.waitForRequestCount(3)
        let secondActions = try XCTUnwrap(
            requests.lastIndex { $0.url?.path.hasSuffix("/autopilot-chat/actions") == true }
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: secondActions,
                EpicTestFixtures.actions(sessionId: "s2", turns: 0)
            )
        )
        requests = await transport.waitForRequestCount(4)
        let heldSessions = try XCTUnwrap(
            requests.lastIndex { $0.url?.path == sessionsPath }
        )
        XCTAssertEqual(requests[heldSessions].httpMethod, "GET")

        let newChat = Task { @MainActor in await core.startNewChat() }
        requests = await transport.waitForRequestCount(5)
        let newChatRequest = try XCTUnwrap(
            requests.lastIndex { $0.url?.path.hasSuffix("/autopilot-chat/new") == true }
        )
        XCTAssertEqual(requests[newChatRequest].httpMethod, "POST")
        XCTAssertTrue(
            transport.respondJSON(
                at: newChatRequest,
                status: 201,
                EpicTestFixtures.snapshot(sessionId: "s3", turns: 0)
            )
        )
        requests = await transport.waitForRequestCount(6)
        let newChatSessions = try XCTUnwrap(
            requests.lastIndex { $0.url?.path == sessionsPath }
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: newChatSessions,
                "[\(EpicTestFixtures.sessionEntry(id: "s3"))]"
            )
        )
        await newChat.value
        XCTAssertEqual(core.state.session?.id, "s3")
        XCTAssertEqual(core.state.sessions.map(\.id), ["s3"])

        XCTAssertTrue(
            transport.respondJSON(
                at: heldSessions,
                "[\(EpicTestFixtures.sessionEntry(id: "s1")),\(EpicTestFixtures.sessionEntry(id: "s2"))]"
            )
        )
        requests = await transport.waitForRequestCount(7)
        let reload = try XCTUnwrap(
            requests.lastIndex {
                $0.url?.path == "/api/v1/conductor/epics/epic-1/autopilot-chat"
            }
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: reload,
                EpicTestFixtures.snapshot(sessionId: "s3", turns: 0)
            )
        )
        await secondPoll.value
        XCTAssertEqual(core.state.sessions.map(\.id), ["s3"])
        XCTAssertEqual(core.state.session?.id, "s3")
    }

    @MainActor
    func testTC3OpenPastSessionThenOpenActive() async throws {
        let responses = EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(sessionId: "open-1", turns: 1),
            mode: "standard",
            sessions: "[\(EpicTestFixtures.sessionEntry(id: "open-1", turns: 1))]",
            actions: EpicTestFixtures.actions(
                sessionId: "open-1",
                turns: 1,
                actionJSON: [EpicTestFixtures.action(id: "live")]
            )
        ) + [
            EpicTestFixtures.success(
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
                )
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(
                    sessionId: "past-1",
                    turns: 2,
                    actionJSON: [EpicTestFixtures.action(id: "past", kind: "handoff")]
                )
            ),
            EpicTestFixtures.success(EpicTestFixtures.snapshot(sessionId: "open-1", turns: 1)),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(
                    sessionId: "open-1",
                    turns: 1,
                    actionJSON: [EpicTestFixtures.action(id: "live")]
                )
            ),
        ]
        let (core, transport) = try makeCore(responses: responses)

        await core.activate()
        await core.openSession(id: "past-1")

        XCTAssertTrue(core.state.isPast)
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertEqual(core.state.pastSession?.messages.map(\.text), ["old", "old reply"])
        XCTAssertEqual(core.state.actions.map(\.id), ["past"])
        XCTAssertFalse(core.state.turnInProgress)

        core.setComposerText("hello")
        XCTAssertFalse(core.state.canSend)
        XCTAssertFalse(core.state.canCompact)

        await core.openActive()
        XCTAssertFalse(core.state.isPast)
        XCTAssertNil(core.state.pastSession)
        XCTAssertEqual(core.state.session?.id, "open-1")
        XCTAssertEqual(core.state.actions.map(\.id), ["live"])
        XCTAssertTrue(core.state.canSend)

        let pastActionsRequest = transport.requests.first { request in
            request.url?.absoluteString.contains("actions?session_id=past-1") == true
        }
        XCTAssertNotNil(pastActionsRequest)
    }

    @MainActor
    func testStartNewChatClearsPreviousActionCards() async throws {
        let (core, _) = try makeCore(responses: EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(sessionId: "s1", turns: 1),
            mode: "standard",
            sessions: "[\(EpicTestFixtures.sessionEntry(id: "s1", turns: 1))]",
            actions: EpicTestFixtures.actions(sessionId: "s1", turns: 1, actionJSON: [EpicTestFixtures.action(id: "a1")])
        ) + [
            EpicTestFixtures.success(EpicTestFixtures.snapshot(sessionId: "s2", turns: 0), status: 201),
            EpicTestFixtures.success("[\(EpicTestFixtures.sessionEntry(id: "s2"))]"),
        ])

        await core.activate()
        XCTAssertFalse(core.state.actions.isEmpty)

        await core.startNewChat()
        XCTAssertEqual(core.state.session?.id, "s2")
        XCTAssertTrue(core.state.actions.isEmpty)
        XCTAssertFalse(core.state.actionsTruncated)
    }

    @MainActor
    func testLateActionPollForPreviousSessionIsDroppedAfterStartNewChat() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(
            transport.respondJSON(at: 0, EpicTestFixtures.snapshot(sessionId: "s1", turns: 1))
        )
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(
            transport.respondJSON(at: 1, EpicTestFixtures.policy(epicMode: "standard"))
        )
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(at: 2, "[]"))
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(at: 3, EpicTestFixtures.options))
        _ = await transport.waitForRequestCount(5)
        XCTAssertTrue(
            transport.respondJSON(
                at: 4,
                EpicTestFixtures.actions(
                    sessionId: "s1",
                    turns: 1,
                    actionJSON: [EpicTestFixtures.action(id: "a1")]
                )
            )
        )
        await activateTask.value
        XCTAssertEqual(core.state.actions.map(\.id), ["a1"])

        let pollTask = Task { @MainActor in await core.pollActions() }
        let heldRequests = await transport.waitForRequestCount(6)
        XCTAssertTrue(
            heldRequests[5].url?.absoluteString.contains("autopilot-chat/actions") == true
        )

        let newChatTask = Task { @MainActor in await core.startNewChat() }
        let newChatRequests = await transport.waitForRequestCount(7)
        XCTAssertEqual(newChatRequests[6].httpMethod, "POST")
        XCTAssertTrue(
            newChatRequests[6].url?.absoluteString.hasSuffix("/autopilot-chat/new") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 6,
                status: 201,
                EpicTestFixtures.snapshot(sessionId: "s2", turns: 0)
            )
        )
        _ = await transport.waitForRequestCount(8)
        XCTAssertTrue(
            transport.respondJSON(at: 7, "[\(EpicTestFixtures.sessionEntry(id: "s2"))]")
        )
        await newChatTask.value
        XCTAssertEqual(core.state.session?.id, "s2")

        XCTAssertTrue(
            transport.respondJSON(
                at: 5,
                EpicTestFixtures.actions(
                    sessionId: "s1",
                    turns: 1,
                    truncated: true,
                    actionJSON: [EpicTestFixtures.action(id: "a1")]
                )
            )
        )
        await pollTask.value
        XCTAssertEqual(core.state.session?.id, "s2")
        XCTAssertTrue(core.state.actions.isEmpty)
        XCTAssertFalse(core.state.actionsTruncated)

        let nextPollTask = Task { @MainActor in await core.pollActions() }
        let nextPollRequests = await transport.waitForRequestCount(9)
        XCTAssertTrue(
            nextPollRequests[8].url?.absoluteString.contains("autopilot-chat/actions") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 8,
                EpicTestFixtures.actions(sessionId: "s2", turns: 0)
            )
        )
        _ = await transport.waitForRequestCount(10)
        XCTAssertTrue(
            transport.respondJSON(at: 9, "[\(EpicTestFixtures.sessionEntry(id: "s2"))]")
        )
        _ = await transport.waitForRequestCount(11)
        XCTAssertTrue(
            transport.respondJSON(
                at: 10,
                EpicTestFixtures.snapshot(
                    sessionId: "s2",
                    turns: 0,
                    messages: [EpicTestFixtures.user("fresh"), EpicTestFixtures.assistant("reply")]
                )
            )
        )
        await nextPollTask.value
        XCTAssertEqual(core.state.messages.map(\.text), ["fresh", "reply"])
        XCTAssertTrue(core.state.actions.isEmpty)
    }

    @MainActor
    func testOpenPastSessionClearsActiveCardsWhenPastActionsFail() async throws {
        let (core, _) = try makeCore(responses: EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(sessionId: "open-1", turns: 1),
            mode: "standard",
            sessions: "[\(EpicTestFixtures.sessionEntry(id: "open-1", turns: 1))]",
            actions: EpicTestFixtures.actions(
                sessionId: "open-1",
                turns: 1,
                actionJSON: [EpicTestFixtures.action(id: "live")]
            )
        ) + [
            EpicTestFixtures.success(
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old")]
                )
            ),
            EpicTestFixtures.failure(500, code: "boom", message: "bad"),
        ])

        await core.activate()
        XCTAssertEqual(core.state.actions.map(\.id), ["live"])

        await core.openSession(id: "past-1")
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertTrue(core.state.actions.isEmpty)
        XCTAssertFalse(core.state.actionsTruncated)
        XCTAssertEqual(
            core.state.actionsError,
            AppSessionCore.message(
                for: ConductorAPIError.server(status: 500, code: "boom", message: "bad")
            )
        )
    }

    @MainActor
    func testLateActionPollDoesNotOverwriteNewerRefreshDecisionStatus() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(
            transport.respondJSON(at: 0, EpicTestFixtures.snapshot(sessionId: "s1", turns: 1))
        )
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(
            transport.respondJSON(at: 1, EpicTestFixtures.policy(epicMode: "standard"))
        )
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(at: 2, "[]"))
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(at: 3, EpicTestFixtures.options))
        _ = await transport.waitForRequestCount(5)
        XCTAssertTrue(
            transport.respondJSON(
                at: 4,
                EpicTestFixtures.actions(
                    sessionId: "s1",
                    turns: 1,
                    actionJSON: [
                        EpicTestFixtures.action(id: "a1", decisionStatus: "active")
                    ]
                )
            )
        )
        await activateTask.value
        XCTAssertEqual(core.state.actions.first?.decision?.status, "active")

        let pollTask = Task { @MainActor in await core.pollActions() }
        let heldRequests = await transport.waitForRequestCount(6)
        XCTAssertTrue(
            heldRequests[5].url?.absoluteString.contains("autopilot-chat/actions") == true
        )

        let refreshTask = Task { @MainActor in await core.refreshActions() }
        let refreshRequests = await transport.waitForRequestCount(7)
        XCTAssertTrue(
            refreshRequests[6].url?.absoluteString.contains("autopilot-chat/actions") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 6,
                EpicTestFixtures.actions(
                    sessionId: "s1",
                    turns: 1,
                    actionJSON: [
                        EpicTestFixtures.action(id: "a1", decisionStatus: "overridden")
                    ]
                )
            )
        )
        await refreshTask.value
        XCTAssertEqual(core.state.actions.first?.decision?.status, "overridden")
        XCTAssertNil(core.state.actionsError)

        XCTAssertTrue(
            transport.respondJSON(
                at: 5,
                EpicTestFixtures.actions(
                    sessionId: "s1",
                    turns: 1,
                    actionJSON: [
                        EpicTestFixtures.action(id: "a1", decisionStatus: "active")
                    ]
                )
            )
        )
        await pollTask.value
        XCTAssertEqual(core.state.actions.first?.decision?.status, "overridden")
    }

    @MainActor
    func testActivateRefreshActionsReloadsChatWhenActionsAreAhead() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(
            transport.respondJSON(
                at: 0,
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 1,
                    messages: [
                        EpicTestFixtures.user("one"),
                        EpicTestFixtures.assistant("reply one"),
                    ]
                )
            )
        )
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(
            transport.respondJSON(
                at: 1,
                EpicTestFixtures.policy(epicMode: "autopilot", brief: "Brief")
            )
        )
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(at: 2, "[]"))
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(at: 3, EpicTestFixtures.options))
        _ = await transport.waitForRequestCount(5)
        XCTAssertTrue(
            transport.respondJSON(
                at: 4,
                EpicTestFixtures.actions(sessionId: "s1", turns: 2)
            )
        )

        for _ in 0..<4000 where transport.requests.count < 6 {
            await Task.yield()
        }
        XCTAssertEqual(transport.requests.count, 6)
        XCTAssertEqual(
            transport.requests.last?.url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 5,
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 2,
                    messages: [
                        EpicTestFixtures.user("one"),
                        EpicTestFixtures.assistant("reply one"),
                        EpicTestFixtures.user("two"),
                        EpicTestFixtures.assistant("reply two"),
                    ]
                )
            )
        )
        await activateTask.value

        XCTAssertEqual(core.state.session?.turns, 2)
        XCTAssertEqual(
            core.state.messages.map(\.text),
            ["one", "reply one", "two", "reply two"]
        )
        XCTAssertNil(core.state.actionsError)
    }

    @MainActor
    func testOpenActiveClearsPastSessionCardsWhenActiveActionsFail() async throws {
        let (core, _) = try makeCore(responses: EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(sessionId: "open-1", turns: 1),
            mode: "standard",
            sessions: "[\(EpicTestFixtures.sessionEntry(id: "open-1", turns: 1))]",
            actions: EpicTestFixtures.actions(sessionId: "open-1", turns: 1)
        ) + [
            EpicTestFixtures.success(
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old")]
                )
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(
                    sessionId: "past-1",
                    turns: 1,
                    truncated: true,
                    actionJSON: [EpicTestFixtures.action(id: "past", kind: "handoff")]
                )
            ),
            EpicTestFixtures.success(EpicTestFixtures.snapshot(sessionId: "open-1", turns: 1)),
            EpicTestFixtures.failure(500, code: "boom", message: "bad"),
        ])

        await core.activate()
        await core.openSession(id: "past-1")
        XCTAssertEqual(core.state.actions.map(\.id), ["past"])
        XCTAssertTrue(core.state.actionsTruncated)

        await core.openActive()
        XCTAssertNil(core.state.pastSession)
        XCTAssertTrue(core.state.actions.isEmpty)
        XCTAssertFalse(core.state.actionsTruncated)
        XCTAssertNotNil(core.state.actionsError)
    }

    @MainActor
    func testOpeningAnotherPastSessionDropsLateSessionResponse() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        let firstTask = Task { @MainActor in await core.openSession(id: "past-a") }
        _ = await transport.waitForRequestCount(1)
        let secondTask = Task { @MainActor in await core.openSession(id: "past-b") }
        let sessionRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(sessionRequests[0].url?.path, "/api/v1/conductor/sessions/past-a")
        XCTAssertEqual(sessionRequests[1].url?.path, "/api/v1/conductor/sessions/past-b")

        XCTAssertTrue(
            transport.respondJSON(
                at: 1,
                EpicTestFixtures.pastSession(
                    id: "past-b",
                    messages: [EpicTestFixtures.user("b"), EpicTestFixtures.assistant("b reply")]
                )
            )
        )
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(
            transport.respondJSON(
                at: 2,
                EpicTestFixtures.actions(
                    sessionId: "past-b",
                    turns: 2,
                    actionJSON: [EpicTestFixtures.action(id: "b")]
                )
            )
        )
        await secondTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-b")
        XCTAssertEqual(core.state.actions.map(\.id), ["b"])

        XCTAssertTrue(
            transport.respondJSON(
                at: 0,
                EpicTestFixtures.pastSession(
                    id: "past-a",
                    messages: [EpicTestFixtures.user("a")]
                )
            )
        )
        for _ in 0..<200 {
            await Task.yield()
        }
        XCTAssertEqual(core.state.pastSession?.id, "past-b")
        XCTAssertEqual(core.state.pastSession?.messages.map(\.text), ["b", "b reply"])
        XCTAssertEqual(transport.requests.count, 3)
        if transport.requests.count >= 4 {
            XCTAssertTrue(
                transport.respondJSON(
                    at: 3,
                    EpicTestFixtures.actions(
                        sessionId: "past-a",
                        turns: 1,
                        actionJSON: [EpicTestFixtures.action(id: "a")]
                    )
                )
            )
        }
        await firstTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-b")
        XCTAssertEqual(core.state.actions.map(\.id), ["b"])
    }

    @MainActor
    func testWakeWithPastSessionOpenOnlyRefreshesActions() async throws {
        let responses = EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(
                sessionId: "open-1",
                turns: 1,
                messages: [EpicTestFixtures.user("live"), EpicTestFixtures.assistant("live reply")]
            ),
            mode: "standard",
            sessions: "[\(EpicTestFixtures.sessionEntry(id: "open-1", turns: 1))]",
            actions: EpicTestFixtures.actions(
                sessionId: "open-1",
                turns: 1,
                actionJSON: [EpicTestFixtures.action(id: "live")]
            )
        ) + [
            EpicTestFixtures.success(
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
                )
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(
                    sessionId: "past-1",
                    turns: 2,
                    actionJSON: [EpicTestFixtures.action(id: "past")]
                )
            ),
            EpicTestFixtures.success(
                EpicTestFixtures.actions(
                    sessionId: "past-1",
                    turns: 2,
                    actionJSON: [EpicTestFixtures.action(id: "past")]
                )
            ),
        ]
        let (core, transport) = try makeCore(responses: responses)

        await core.activate()
        await core.openSession(id: "past-1")
        XCTAssertEqual(core.state.actions.map(\.id), ["past"])
        let requestsBeforeWake = transport.requests.count

        await core.wake()

        XCTAssertEqual(transport.requests.count, requestsBeforeWake + 1)
        XCTAssertTrue(
            transport.requests.last?.url?.absoluteString
                .contains("autopilot-chat/actions?session_id=past-1") == true
        )
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertEqual(core.state.session?.id, "open-1")
        XCTAssertEqual(core.state.actions.map(\.id), ["past"])
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.error)
        XCTAssertNil(core.state.actionsError)
    }

    @MainActor
    func testLateActiveLoadAfterPastSessionOpensIsDropped() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "standard")

        let refreshTask = Task { @MainActor in await core.refreshActions() }
        let refreshRequests = await transport.waitForRequestCount(6)
        XCTAssertTrue(
            refreshRequests[5].url?.absoluteString.contains("autopilot-chat/actions") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 5,
                EpicTestFixtures.actions(sessionId: "s1", turns: 2, turnInProgress: true)
            )
        )
        let heldActiveLoad = await transport.waitForRequestCount(7)
        XCTAssertTrue(
            heldActiveLoad[6].url?.path
                == "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )

        let openTask = Task { @MainActor in await core.openSession(id: "past-1") }
        let sessionRequests = await transport.waitForRequestCount(8)
        XCTAssertEqual(sessionRequests[7].url?.path, "/api/v1/conductor/sessions/past-1")
        XCTAssertTrue(
            transport.respondJSON(
                at: 7,
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
                )
            )
        )
        let pastActionRequests = await transport.waitForRequestCount(9)
        XCTAssertTrue(
            pastActionRequests[8].url?.absoluteString
                .contains("autopilot-chat/actions?session_id=past-1") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 8,
                EpicTestFixtures.actions(sessionId: "past-1", turns: 2)
            )
        )
        await openTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.liveTurn)

        XCTAssertTrue(
            transport.respondJSON(
                at: 6,
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 2,
                    turnInProgress: true,
                    messages: [EpicTestFixtures.user("live"), EpicTestFixtures.assistant("live reply")]
                )
            )
        )
        await refreshTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertEqual(core.state.pastSession?.messages.map(\.text), ["old", "old reply"])
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.liveTurn)
    }

    @MainActor
    func testFailedPastSessionOpenKeepsActiveLoad() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        let loadTask = Task { @MainActor in await core.load() }
        let activeRequests = await transport.waitForRequestCount(1)
        XCTAssertEqual(
            activeRequests[0].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(core.state.isLoading)

        let openTask = Task { @MainActor in await core.openSession(id: "past-1") }
        let sessionRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(sessionRequests[1].url?.path, "/api/v1/conductor/sessions/past-1")
        XCTAssertTrue(
            transport.respond(
                at: 1,
                with: EpicTestFixtures.serverError(503, code: "unavailable", message: "try later")
            )
        )
        await openTask.value
        XCTAssertNil(core.state.pastSession)
        XCTAssertNotNil(core.state.error)

        XCTAssertTrue(
            transport.respondJSON(
                at: 0,
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 1,
                    messages: [
                        EpicTestFixtures.user("hello"),
                        EpicTestFixtures.assistant("hi"),
                    ]
                )
            )
        )
        await loadTask.value

        XCTAssertEqual(core.state.session?.id, "s1")
        XCTAssertEqual(core.state.messages.map(\.text), ["hello", "hi"])
        XCTAssertFalse(core.state.isLoading)
        XCTAssertNil(core.state.pastSession)
    }

    @MainActor
    func testPollAfterPastSessionOpensDoesNotMarkLoading() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        let baselineTask = Task { @MainActor in await core.refreshActions() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(
            transport.respondJSON(at: 0, EpicTestFixtures.actions(sessionId: nil))
        )
        await baselineTask.value

        let pollTask = Task { @MainActor in await core.pollActions() }
        let actionRequests = await transport.waitForRequestCount(2)
        XCTAssertTrue(
            actionRequests[1].url?.absoluteString.contains("autopilot-chat/actions") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 1,
                EpicTestFixtures.actions(sessionId: "s1", turns: 1)
            )
        )
        let sessionListRequests = await transport.waitForRequestCount(3)
        XCTAssertEqual(
            sessionListRequests[2].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat/sessions"
        )

        let openTask = Task { @MainActor in await core.openSession(id: "past-1") }
        let openRequests = await transport.waitForRequestCount(4)
        XCTAssertEqual(openRequests[3].url?.path, "/api/v1/conductor/sessions/past-1")
        XCTAssertTrue(
            transport.respondJSON(
                at: 3,
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
                )
            )
        )
        let pastActionRequests = await transport.waitForRequestCount(5)
        XCTAssertTrue(
            pastActionRequests[4].url?.absoluteString
                .contains("autopilot-chat/actions?session_id=past-1") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 4,
                EpicTestFixtures.actions(sessionId: "past-1", turns: 2)
            )
        )
        await openTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-1")

        XCTAssertTrue(
            transport.respondJSON(
                at: 2,
                "[\(EpicTestFixtures.sessionEntry(id: "past-1", status: "closed", turns: 2))]"
            )
        )
        for _ in 0..<200 {
            if transport.requests.count > 5 {
                break
            }
            await Task.yield()
        }
        if transport.requests.count > 5 {
            XCTAssertTrue(
                transport.respondJSON(
                    at: 5,
                    EpicTestFixtures.snapshot(
                        sessionId: "s1",
                        turns: 1,
                        messages: [EpicTestFixtures.user("live")]
                    )
                )
            )
        }
        await pollTask.value

        XCTAssertFalse(core.state.isLoading)
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertEqual(core.state.pastSession?.messages.map(\.text), ["old", "old reply"])
        XCTAssertEqual(
            transport.requests.count,
            5,
            "poll must not start an active chat load while a past session is open"
        )
    }

    @MainActor
    func testTC4StartNewChatSuccessAndConflict() async throws {
        let (core, _) = try makeCore(responses: EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(
                sessionId: "s1",
                turns: 1,
                messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
            ),
            mode: "standard",
            sessions: "[\(EpicTestFixtures.sessionEntry(id: "s1", turns: 1))]",
            actions: EpicTestFixtures.actions(sessionId: "s1", turns: 1)
        ) + [
            EpicTestFixtures.failure(409, code: "turn_in_progress", message: "still running"),
            EpicTestFixtures.success(EpicTestFixtures.snapshot(sessionId: "s2", turns: 0), status: 201),
            EpicTestFixtures.success("[\(EpicTestFixtures.sessionEntry(id: "s2"))]"),
        ])

        await core.activate()
        XCTAssertEqual(core.state.messages.count, 2)

        await core.startNewChat()
        XCTAssertEqual(core.state.session?.id, "s1")
        XCTAssertEqual(core.state.messages.count, 2)
        XCTAssertEqual(
            core.state.error,
            "Conductor is still answering. Try again when it finishes."
        )

        await core.startNewChat()
        XCTAssertEqual(core.state.session?.id, "s2")
        XCTAssertTrue(core.state.messages.isEmpty)
        XCTAssertNil(core.state.error)
        XCTAssertEqual(core.state.sessions.map(\.id), ["s2"])
    }

    @MainActor
    func testTC5CompactGuardsAndFollowsTurn() async throws {
        let idlePair = try makeCore(responses: [
            EpicTestFixtures.success(EpicTestFixtures.snapshot()),
        ])
        await idlePair.0.load()
        XCTAssertFalse(idlePair.0.state.canCompact)

        let runningPair = try makeCore(responses: [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 2, turnInProgress: true)
            ),
        ])
        await runningPair.0.load()
        XCTAssertFalse(runningPair.0.state.canCompact)

        let storedSnapshot = EpicTestFixtures.snapshot(
            sessionId: "s1",
            turns: 3,
            turnInProgress: false,
            messages: [EpicTestFixtures.user("c"), EpicTestFixtures.assistant("compacted")]
        )
        let responses: [Result<HTTPResponse, any Error>] = [
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(sessionId: "s1", turns: 2, turnInProgress: false)
            ),
            .success(HTTPResponse(statusCode: 200, body: Data())),
            EpicTestFixtures.success(storedSnapshot),
        ]
        let (core, transport) = try makeStreamCore(responses: responses)

        await core.load()
        XCTAssertTrue(core.state.canCompact)
        await core.compact()

        let streamStarted = await transport.waitForStream()
        XCTAssertTrue(streamStarted)
        XCTAssertTrue(core.state.turnInProgress)
        transport.yieldLine("{\"type\":\"text\",\"text\":\"Compacting\"}")
        await waitUntil { core.state.liveTurn?.message.text == "Compacting" }

        transport.finishStream()
        await waitUntil {
            !core.state.turnInProgress && core.state.messages.count == 2
        }
        XCTAssertEqual(core.state.messages.map(\.text), ["c", "compacted"])
        let compactRequest = transport.requests.first { request in
            request.httpMethod == "POST"
                && request.url?.path.hasSuffix("/autopilot-chat/compact") == true
        }
        XCTAssertNotNil(compactRequest)
        core.deactivate()
    }

    @MainActor
    func testSupersededFollowFailureAfterWakeDoesNotSetError() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(
            epicId: EpicTestFixtures.epicID,
            client: client,
            sleep: { _ in await Task.yield() }
        )

        let wakeTask = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(
            transport.respondJSON(
                at: 0,
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 1,
                    turnInProgress: true,
                    messages: [
                        EpicTestFixtures.user("old"),
                        EpicTestFixtures.assistant("old reply"),
                    ]
                )
            )
        )
        let firstRequests = await transport.waitForRequestCount(3)
        let actionsIndex = try XCTUnwrap(
            firstRequests.firstIndex { request in
                request.url?.absoluteString.contains("autopilot-chat/actions") == true
            }
        )
        let streamIndex = try XCTUnwrap(
            firstRequests.firstIndex { request in
                request.url?.path.hasSuffix("/autopilot-chat/stream") == true
            }
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: actionsIndex,
                EpicTestFixtures.actions(sessionId: "s1", turns: 1, turnInProgress: true)
            )
        )
        XCTAssertTrue(
            transport.respond(
                at: streamIndex,
                with: HTTPResponse(statusCode: 200, headers: [:], body: Data())
            )
        )
        await wakeTask.value

        let firstFailure = await transport.waitForRequestCount(4)
        XCTAssertEqual(
            firstFailure[3].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(
            transport.respond(
                at: 3,
                with: EpicTestFixtures.serverError(500, code: "boom", message: "bad")
            )
        )

        let secondFailure = await transport.waitForRequestCount(5)
        XCTAssertEqual(
            secondFailure[4].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(
            transport.respond(
                at: 4,
                with: EpicTestFixtures.serverError(500, code: "boom", message: "bad")
            )
        )

        let heldRequests = await transport.waitForRequestCount(6)
        XCTAssertEqual(
            heldRequests[5].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )

        let newerSnapshot = EpicTestFixtures.snapshot(
            sessionId: "s1",
            turns: 1,
            turnInProgress: false,
            messages: [
                EpicTestFixtures.user("new"),
                EpicTestFixtures.assistant("new reply"),
            ]
        )
        let secondWakeTask = Task { @MainActor in await core.wake() }
        let loadRequests = await transport.waitForRequestCount(7)
        XCTAssertEqual(
            loadRequests[6].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(transport.respondJSON(at: 6, newerSnapshot))
        let actionRequests = await transport.waitForRequestCount(8)
        XCTAssertTrue(
            actionRequests[7].url?.absoluteString.contains("autopilot-chat/actions") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 7,
                EpicTestFixtures.actions(sessionId: "s1", turns: 1, turnInProgress: false)
            )
        )
        await secondWakeTask.value

        XCTAssertTrue(
            transport.respond(
                at: 5,
                with: EpicTestFixtures.serverError(500, code: "boom", message: "bad")
            )
        )

        let firstFreshFailure = await transport.waitForRequestCount(9)
        XCTAssertEqual(
            firstFreshFailure[8].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(
            transport.respond(
                at: 8,
                with: EpicTestFixtures.serverError(500, code: "boom", message: "bad")
            )
        )

        for _ in 0..<4000 where transport.requests.count < 10 {
            await Task.yield()
        }
        XCTAssertEqual(
            transport.requests.count,
            10,
            "one fresh failure after the superseded read must keep following"
        )
        XCTAssertNil(core.state.error)

        guard transport.requests.count == 10 else {
            core.deactivate()
            return
        }
        XCTAssertEqual(
            transport.requests[9].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(transport.respondJSON(at: 9, newerSnapshot))
        await waitUntil { !core.state.turnInProgress }
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.liveTurn)
        XCTAssertEqual(core.state.messages.map(\.text), ["new", "new reply"])
        core.deactivate()
    }

    // MARK: - 5.1 (re-plan)

    @MainActor
    func testLateSendSuccessAfterPastSessionOpensDoesNotFollow() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "standard")

        core.setComposerText("hello")
        let sendTask = Task { @MainActor in await core.send() }
        let sendRequests = await transport.waitForRequestCount(6)
        XCTAssertEqual(sendRequests[5].httpMethod, "POST")
        XCTAssertEqual(
            sendRequests[5].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )

        let openTask = Task { @MainActor in await core.openSession(id: "past-1") }
        let sessionRequests = await transport.waitForRequestCount(7)
        XCTAssertEqual(sessionRequests[6].url?.path, "/api/v1/conductor/sessions/past-1")
        XCTAssertTrue(
            transport.respondJSON(
                at: 6,
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
                )
            )
        )
        let pastActionRequests = await transport.waitForRequestCount(8)
        XCTAssertTrue(
            pastActionRequests[7].url?.absoluteString
                .contains("autopilot-chat/actions?session_id=past-1") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 7,
                EpicTestFixtures.actions(sessionId: "past-1", turns: 2)
            )
        )
        await openTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-1")

        XCTAssertTrue(
            transport.respond(
                at: 5,
                with: HTTPResponse(statusCode: 200, headers: [:], body: Data())
            )
        )
        await sendTask.value

        for _ in 0..<100 {
            await Task.yield()
        }
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.liveTurn)
        XCTAssertFalse(core.state.isSending)
        XCTAssertTrue(
            transport.requests.allSatisfy {
                $0.url?.path.hasSuffix("/autopilot-chat/stream") != true
            }
        )

        let activeTask = Task { @MainActor in await core.openActive() }
        let activeLoad = await transport.waitForRequestCount(9)
        XCTAssertEqual(
            activeLoad[8].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 8,
                EpicTestFixtures.snapshot(sessionId: "open-1", turns: 2, turnInProgress: true)
            )
        )

        var streamIndex: Int?
        for _ in 0..<4000 where streamIndex == nil {
            for (index, request) in transport.requests.enumerated() where index >= 9 {
                let path = request.url?.path ?? ""
                if path.hasSuffix("/autopilot-chat/stream") {
                    streamIndex = index
                } else if path.hasSuffix("/autopilot-chat/actions") {
                    _ = transport.respondJSON(
                        at: index,
                        EpicTestFixtures.actions(sessionId: "open-1", turns: 2)
                    )
                }
            }
            if streamIndex == nil {
                await Task.yield()
            }
        }
        let foundStream = try XCTUnwrap(streamIndex)
        XCTAssertTrue(core.state.turnInProgress)
        XCTAssertTrue(
            transport.respond(
                at: foundStream,
                with: HTTPResponse(statusCode: 200, headers: [:], body: Data())
            )
        )

        var followReadIndex: Int?
        for _ in 0..<4000 where followReadIndex == nil {
            for (index, request) in transport.requests.enumerated()
                where index >= 9 && index != foundStream
            {
                let path = request.url?.path ?? ""
                if path.hasSuffix("/autopilot-chat/actions") {
                    _ = transport.respondJSON(
                        at: index,
                        EpicTestFixtures.actions(sessionId: "open-1", turns: 2)
                    )
                } else if path == "/api/v1/conductor/epics/epic-1/autopilot-chat",
                          followReadIndex == nil {
                    if transport.respondJSON(
                        at: index,
                        EpicTestFixtures.snapshot(
                            sessionId: "open-1",
                            turns: 2,
                            turnInProgress: false
                        )
                    ) {
                        followReadIndex = index
                    }
                }
            }
            if followReadIndex == nil {
                await Task.yield()
            }
        }
        XCTAssertNotNil(followReadIndex)
        await activeTask.value
        await waitUntil { !core.state.turnInProgress }
        XCTAssertNil(core.state.pastSession)
        XCTAssertFalse(core.state.turnInProgress)
    }

    @MainActor
    func testLateCompactSuccessAfterPastSessionOpensDoesNotFollow() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "standard")
        XCTAssertTrue(core.state.canCompact)

        let compactTask = Task { @MainActor in await core.compact() }
        let compactRequests = await transport.waitForRequestCount(6)
        XCTAssertEqual(compactRequests[5].httpMethod, "POST")
        XCTAssertEqual(
            compactRequests[5].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat/compact"
        )

        let openTask = Task { @MainActor in await core.openSession(id: "past-1") }
        let sessionRequests = await transport.waitForRequestCount(7)
        XCTAssertEqual(sessionRequests[6].url?.path, "/api/v1/conductor/sessions/past-1")
        XCTAssertTrue(
            transport.respondJSON(
                at: 6,
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old"), EpicTestFixtures.assistant("old reply")]
                )
            )
        )
        let pastActionRequests = await transport.waitForRequestCount(8)
        XCTAssertTrue(
            pastActionRequests[7].url?.absoluteString
                .contains("autopilot-chat/actions?session_id=past-1") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 7,
                EpicTestFixtures.actions(sessionId: "past-1", turns: 2)
            )
        )
        await openTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-1")

        XCTAssertTrue(
            transport.respond(
                at: 5,
                with: HTTPResponse(statusCode: 200, headers: [:], body: Data())
            )
        )
        await compactTask.value

        for _ in 0..<100 {
            await Task.yield()
        }
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.liveTurn)
        XCTAssertFalse(core.state.isCompacting)
        XCTAssertTrue(
            transport.requests.allSatisfy {
                $0.url?.path.hasSuffix("/autopilot-chat/stream") != true
            }
        )
    }

    // MARK: - 3.3

    @MainActor
    func testTC1RequestModeOptimisticThenFailedSaveRestoresOldMode() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "autopilot", brief: "Brief")
        XCTAssertEqual(core.state.mode, .autopilot)

        let saveTask = Task { @MainActor in await core.requestMode(.standard) }
        let requests = await transport.waitForRequestCount(6)
        XCTAssertEqual(requests[5].httpMethod, "PUT")
        XCTAssertEqual(
            requests[5].url?.absoluteString,
            "https://conductor.example.test/api/tracker/v1/items/epic-1/mode"
        )
        let body = try XCTUnwrap(requests[5].httpBody)
        let bodyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(bodyObject["mode"] as? String, "standard")
        XCTAssertEqual(core.state.mode, .standard)

        XCTAssertTrue(
            transport.respond(
                at: 5,
                with: EpicTestFixtures.serverError(500, code: "boom", message: "bad")
            )
        )
        await saveTask.value

        XCTAssertEqual(core.state.mode, .autopilot)
        XCTAssertEqual(
            core.state.modeError,
            AppSessionCore.message(
                for: ConductorAPIError.server(status: 500, code: "boom", message: "bad")
            )
        )
        XCTAssertFalse(core.state.needsBrief)
    }

    @MainActor
    func testTC2LeavingPausedWaitsForConfirmMode() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "paused")
        XCTAssertEqual(core.state.mode, .paused)

        await core.requestMode(.standard)
        XCTAssertEqual(core.state.pendingMode, .standard)
        XCTAssertEqual(core.state.mode, .paused)
        XCTAssertEqual(transport.requests.count, 5)

        core.cancelMode()
        XCTAssertNil(core.state.pendingMode)
        XCTAssertEqual(core.state.mode, .paused)

        await core.requestMode(.standard)
        XCTAssertEqual(core.state.pendingMode, .standard)
        XCTAssertEqual(transport.requests.count, 5)

        let confirmTask = Task { @MainActor in await core.confirmMode() }
        _ = await transport.waitForRequestCount(6)
        XCTAssertEqual(core.state.mode, .standard)
        XCTAssertTrue(transport.respondJSON(at: 5, EpicTestFixtures.policy(epicMode: "standard")))
        await confirmTask.value

        XCTAssertEqual(core.state.mode, .standard)
        XCTAssertNil(core.state.pendingMode)
        XCTAssertEqual(transport.requests[5].httpMethod, "PUT")
        XCTAssertEqual(transport.requests[5].url?.path, "/api/tracker/v1/items/epic-1/mode")
    }

    @MainActor
    func testTC3RequestAutopilotWithoutBriefAndServerRefusalSetNeedsBrief() async throws {
        let pausedTransport = ControlledTransport()
        let pausedClient = try testClient(transport: pausedTransport)
        let pausedCore = EpicChatCore(epicId: EpicTestFixtures.epicID, client: pausedClient)
        await activateControlled(pausedCore, pausedTransport, mode: "paused", brief: nil)

        await pausedCore.requestMode(.autopilot)
        XCTAssertTrue(pausedCore.state.needsBrief)
        XCTAssertEqual(pausedCore.state.mode, .paused)
        XCTAssertNil(pausedCore.state.pendingMode)
        XCTAssertNil(pausedCore.state.modeError)
        XCTAssertEqual(pausedTransport.requests.count, 5)

        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "standard", brief: "Brief")

        let saveTask = Task { @MainActor in await core.requestMode(.autopilot) }
        _ = await transport.waitForRequestCount(6)
        XCTAssertEqual(core.state.mode, .autopilot)
        XCTAssertTrue(
            transport.respond(
                at: 5,
                with: EpicTestFixtures.serverError(
                    409,
                    code: "north_star_brief_required",
                    message: "a brief is required"
                )
            )
        )
        await saveTask.value

        XCTAssertTrue(core.state.needsBrief)
        XCTAssertEqual(core.state.mode, .standard)
        XCTAssertNil(core.state.modeError)
    }

    @MainActor
    func testTC4StageDraftAppendsBelowUnsentTextOnce() async throws {
        let transport = StubTransport(responses: [])
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        core.stageDraft("First text")
        XCTAssertEqual(core.state.composerText, "First text")

        core.stageDraft("Second text")
        XCTAssertEqual(core.state.composerText, "First text\nSecond text")

        core.stageDraft("Second text")
        XCTAssertEqual(core.state.composerText, "First text\nSecond text")
    }

    @MainActor
    func testComposerDraftKeptWhenTypedWhileStartNewChatIsPending() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        core.setComposerText("before")
        let newChatTask = Task { @MainActor in await core.startNewChat() }
        let newChatRequests = await transport.waitForRequestCount(1)
        XCTAssertEqual(newChatRequests[0].httpMethod, "POST")
        XCTAssertTrue(
            newChatRequests[0].url?.absoluteString.hasSuffix("/autopilot-chat/new") == true
        )

        core.setComposerText("typed while waiting")
        XCTAssertTrue(
            transport.respondJSON(
                at: 0,
                status: 201,
                EpicTestFixtures.snapshot(sessionId: "s2", turns: 0)
            )
        )
        let sessionsRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(
            sessionsRequests[1].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat/sessions"
        )
        XCTAssertTrue(transport.respondJSON(at: 1, "[]"))
        await newChatTask.value

        XCTAssertEqual(core.state.session?.id, "s2")
        XCTAssertEqual(core.state.composerText, "typed while waiting")
    }

    @MainActor
    func testLateActivePollAfterPastSessionOpensKeepsPastCards() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)

        let pollTask = Task { @MainActor in await core.pollActions() }
        let pollRequests = await transport.waitForRequestCount(1)
        XCTAssertEqual(
            pollRequests[0].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat/actions"
        )

        let openTask = Task { @MainActor in await core.openSession(id: "past-1") }
        let sessionRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(sessionRequests[1].url?.path, "/api/v1/conductor/sessions/past-1")
        XCTAssertTrue(
            transport.respondJSON(
                at: 1,
                EpicTestFixtures.pastSession(
                    id: "past-1",
                    messages: [EpicTestFixtures.user("old")]
                )
            )
        )
        let pastActionRequests = await transport.waitForRequestCount(3)
        XCTAssertEqual(
            pastActionRequests[2].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat/actions"
        )
        XCTAssertTrue(
            pastActionRequests[2].url?.absoluteString
                .contains("session_id=past-1") == true
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 2,
                EpicTestFixtures.actions(
                    sessionId: "past-1",
                    turns: 0,
                    actionJSON: [EpicTestFixtures.action(id: "past")]
                )
            )
        )
        await openTask.value
        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertEqual(core.state.actions.map(\.id), ["past"])

        XCTAssertTrue(
            transport.respondJSON(
                at: 0,
                EpicTestFixtures.actions(
                    sessionId: "s1",
                    turns: 0,
                    truncated: true,
                    actionJSON: [EpicTestFixtures.action(id: "live")]
                )
            )
        )
        await pollTask.value

        XCTAssertEqual(core.state.pastSession?.id, "past-1")
        XCTAssertEqual(core.state.actions.map(\.id), ["past"])
        XCTAssertFalse(core.state.actionsTruncated)
    }

    @MainActor
    func testFailedChatReadAfterPollRetriesOnNextIdenticalPoll() async throws {
        let (core, transport) = try makeCore(responses: EpicTestFixtures.activateResponses(
            snapshot: EpicTestFixtures.snapshot(
                sessionId: "s1",
                turns: 1,
                messages: [EpicTestFixtures.user("hello")]
            ),
            mode: "standard",
            actions: EpicTestFixtures.actions(sessionId: "s1", turns: 1)
        ) + [
            EpicTestFixtures.success(EpicTestFixtures.actions(sessionId: "s1", turns: 2)),
            EpicTestFixtures.failure(500, code: "boom", message: "bad"),
            EpicTestFixtures.success(EpicTestFixtures.actions(sessionId: "s1", turns: 2)),
            EpicTestFixtures.success(
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 2,
                    messages: [
                        EpicTestFixtures.user("hello"),
                        EpicTestFixtures.assistant("reply"),
                    ]
                )
            ),
        ])

        await core.activate()
        XCTAssertEqual(core.state.messages.map(\.text), ["hello"])

        await core.pollActions()
        XCTAssertNotNil(core.state.error)
        XCTAssertEqual(core.state.messages.map(\.text), ["hello"])

        await core.pollActions()
        XCTAssertNil(core.state.error)
        XCTAssertEqual(core.state.messages.map(\.text), ["hello", "reply"])
        XCTAssertEqual(transport.requests.count, 9)
    }

    @MainActor
    func testDelayedLoadAfterFollowStoredReplyKeepsReplyAndStopsStreaming() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(
            epicId: EpicTestFixtures.epicID,
            client: client,
            sleep: { _ in await Task.yield() }
        )
        await activateControlled(core, transport, mode: "standard")

        core.setComposerText("go")
        let sendTask = Task { @MainActor in await core.send() }
        let sendRequests = await transport.waitForRequestCount(6)
        XCTAssertEqual(
            sendRequests[5].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertEqual(sendRequests[5].httpMethod, "POST")
        XCTAssertTrue(
            transport.respond(
                at: 5,
                with: HTTPResponse(statusCode: 200, headers: [:], body: Data())
            )
        )
        await sendTask.value

        let streamRequests = await transport.waitForRequestCount(7)
        XCTAssertEqual(
            streamRequests[6].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat/stream"
        )

        let loadTask = Task { @MainActor in await core.load() }
        let loadRequests = await transport.waitForRequestCount(8)
        XCTAssertEqual(
            loadRequests[7].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertEqual(loadRequests[7].httpMethod, "GET")

        XCTAssertTrue(
            transport.respond(
                at: 6,
                with: HTTPResponse(statusCode: 200, headers: [:], body: Data())
            )
        )
        let followRequests = await transport.waitForRequestCount(9)
        XCTAssertEqual(
            followRequests[8].url?.path,
            "/api/v1/conductor/epics/epic-1/autopilot-chat"
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 8,
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 2,
                    turnInProgress: false,
                    messages: [
                        EpicTestFixtures.user("go"),
                        EpicTestFixtures.assistant("reply"),
                    ]
                )
            )
        )
        await waitUntil {
            core.state.messages.map(\.text) == ["go", "reply"]
                && !core.state.turnInProgress
        }

        XCTAssertTrue(
            transport.respondJSON(
                at: 7,
                EpicTestFixtures.snapshot(
                    sessionId: "s1",
                    turns: 1,
                    turnInProgress: true,
                    messages: [
                        EpicTestFixtures.user("old"),
                        EpicTestFixtures.assistant("old reply"),
                    ]
                )
            )
        )
        await loadTask.value

        XCTAssertEqual(core.state.messages.map(\.text), ["go", "reply"])
        XCTAssertFalse(core.state.turnInProgress)
        XCTAssertNil(core.state.liveTurn)
        XCTAssertFalse(core.state.isLoading)
        core.deactivate()
    }

    // MARK: - ios-epic-chat-ui 1.1 (D3)

    @MainActor
    func testLoadPolicyBriefAllowsAutopilotSwitchWithoutExtraPut() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "standard", brief: nil)

        let readTask = Task { @MainActor in await core.loadPolicy() }
        let readRequests = await transport.waitForRequestCount(6)
        XCTAssertEqual(
            readRequests[5].url?.path,
            "/api/tracker/v1/items/epic-1/auto-drive-policy"
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 5,
                EpicTestFixtures.policy(epicMode: "standard", brief: "Brief")
            )
        )
        await readTask.value

        let saveTask = Task { @MainActor in await core.requestMode(.autopilot) }
        let saveRequests = await transport.waitForRequestCount(7)
        XCTAssertEqual(saveRequests[6].httpMethod, "PUT")
        XCTAssertEqual(
            saveRequests[6].url?.path,
            "/api/tracker/v1/items/epic-1/mode"
        )
        XCTAssertTrue(
            transport.respondJSON(
                at: 6,
                EpicTestFixtures.policy(epicMode: "autopilot", brief: "Brief")
            )
        )
        await saveTask.value

        XCTAssertEqual(core.state.mode, .autopilot)
        XCTAssertFalse(core.state.needsBrief)
        XCTAssertEqual(transport.requests.filter { $0.httpMethod == "PUT" }.count, 1)
    }

    @MainActor
    func testStaleLoadPolicyDoesNotOverwriteSavedMode() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatCore(epicId: EpicTestFixtures.epicID, client: client)
        await activateControlled(core, transport, mode: "standard", brief: "Brief")

        let readTask = Task { @MainActor in await core.loadPolicy() }
        _ = await transport.waitForRequestCount(6)

        let saveTask = Task { @MainActor in await core.requestMode(.autopilot) }
        let saveRequests = await transport.waitForRequestCount(7)
        XCTAssertEqual(saveRequests[6].httpMethod, "PUT")
        XCTAssertTrue(
            transport.respondJSON(
                at: 6,
                EpicTestFixtures.policy(epicMode: "autopilot", brief: "Brief")
            )
        )
        await saveTask.value
        XCTAssertEqual(core.state.mode, .autopilot)

        XCTAssertTrue(
            transport.respondJSON(
                at: 5,
                EpicTestFixtures.policy(epicMode: "standard", brief: "Brief")
            )
        )
        await readTask.value

        XCTAssertEqual(core.state.mode, .autopilot)
    }
}
