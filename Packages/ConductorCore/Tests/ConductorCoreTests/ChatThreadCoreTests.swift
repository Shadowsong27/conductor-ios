import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class ChatThreadCoreTests: XCTestCase {
    private func userMessage(_ text: String) -> String {
        "{\"role\": \"user\", \"text\": \"\(text)\"}"
    }

    private func assistantMessage(_ text: String) -> String {
        "{\"role\": \"assistant\", \"parts\": [{\"type\": \"text\", \"text\": \"\(text)\"}]}"
    }

    private func queuedMessage(id: String, text: String) -> String {
        "{\"id\": \"\(id)\", \"text\": \"\(text)\", \"created_at\": \"2026-10-28T13:45:00Z\"}"
    }

    private func sessionJSON(
        id: String = "S1",
        status: String = "open",
        turns: Int = 0,
        turnInProgress: Bool = false,
        messages: [String] = [],
        queued: [String] = []
    ) -> String {
        """
        {
          "id": "\(id)",
          "status": "\(status)",
          "turns": \(turns),
          "turn_in_progress": \(turnInProgress ? "true" : "false"),
          "messages": [\(messages.joined(separator: ", "))],
          "queued_messages": [\(queued.joined(separator: ", "))]
        }
        """
    }

    private func decisionChatJSON(session: String?) -> String {
        "{\"session\": \(session ?? "null")}"
    }

    private func serverError(_ status: Int, code: String, message: String) -> HTTPResponse {
        jsonResponse(status, "{\"detail\": {\"code\": \"\(code)\", \"message\": \"\(message)\"}}")
    }

    private func bodyObject(of request: URLRequest) throws -> [String: Any] {
        let body = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @MainActor
    private func makeCore(
        _ source: ChatThreadCore.Source,
        responses: [HTTPResponse]
    ) throws -> (ChatThreadCore, StubTransport) {
        let transport = StubTransport(httpResponses: responses)
        let client = try testClient(transport: transport)
        let core = ChatThreadCore(source: source, client: client)
        return (core, transport)
    }

    @MainActor
    func testLoadStartsPollingWhileTurnRunsAndPollStopsWhenDone() async throws {
        let messages = [userMessage("hello"), assistantMessage("world")]
        let (core, transport) = try makeCore(.session(id: "S1"), responses: [
            jsonResponse(200, sessionJSON(turns: 2, turnInProgress: true, messages: messages)),
            jsonResponse(200, sessionJSON(turns: 2, turnInProgress: false, messages: messages)),
        ])

        await core.load()
        XCTAssertEqual(core.state.messages.count, 2)
        XCTAssertTrue(core.state.isPolling)

        await core.poll()
        XCTAssertFalse(core.state.isPolling)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/sessions/S1"
        )
    }

    @MainActor
    func testOptimisticSendKeepsPendingBubbleUntilReadSeesUserMessage() async throws {
        let (core, transport) = try makeCore(.session(id: "S1"), responses: [
            jsonResponse(200, sessionJSON()),
            HTTPResponse(statusCode: 200, body: Data()),
            jsonResponse(200, sessionJSON(messages: [userMessage("hi")])),
        ])

        await core.load()
        await core.send("hi")
        XCTAssertEqual(core.state.composerText, "")
        XCTAssertEqual(core.state.pendingText, "hi")
        XCTAssertTrue(core.state.isPolling)
        XCTAssertFalse(core.state.isSending)

        await core.poll()
        XCTAssertNil(core.state.pendingText)
        XCTAssertEqual(core.state.messages.map(\.text), ["hi"])
        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertEqual(transport.requests[1].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/sessions/S1/messages"
        )
        XCTAssertEqual(try bodyObject(of: transport.requests[1])["message"] as? String, "hi")
    }

    @MainActor
    func testQueuedSendReplacesPendingBubbleWithQueue() async throws {
        let queuedJSON = """
        {
          "queued_message": \(queuedMessage(id: "q1", text: "hi")),
          "queued_messages": [\(queuedMessage(id: "q1", text: "hi"))]
        }
        """
        let (core, _) = try makeCore(.session(id: "S1"), responses: [
            jsonResponse(202, queuedJSON)
        ])

        await core.send("hi")
        XCTAssertNil(core.state.pendingText)
        XCTAssertEqual(core.state.queuedMessages.map(\.id), ["q1"])
        XCTAssertTrue(core.state.isPolling)
        XCTAssertFalse(core.state.isSending)
    }

    @MainActor
    func testFailedSendRestoresComposerOnlyWhenEmpty() async throws {
        let (core, _) = try makeCore(.session(id: "S1"), responses: [
            serverError(500, code: "boom", message: "bad")
        ])
        await core.send("hi")
        XCTAssertNil(core.state.pendingText)
        XCTAssertEqual(core.state.composerText, "hi")
        XCTAssertEqual(core.state.error, "Server error 500: bad.")
        XCTAssertFalse(core.state.isSending)

        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let controlled = ChatThreadCore(source: .session(id: "S2"), client: client)
        let task = Task { @MainActor in await controlled.send("hi") }
        _ = await transport.waitForRequestCount(1)
        controlled.setComposerText("typed")
        XCTAssertTrue(transport.respond(at: 0, with: serverError(500, code: "boom", message: "bad")))
        await task.value
        XCTAssertEqual(controlled.state.composerText, "typed")
        XCTAssertNil(controlled.state.pendingText)
        XCTAssertEqual(controlled.state.error, "Server error 500: bad.")
    }

    @MainActor
    func testDecisionChatOpensSessionOnFirstSendAndReusesSendIdOnRetry() async throws {
        let (core, transport) = try makeCore(.decision(id: "d1"), responses: [
            jsonResponse(200, decisionChatJSON(session: nil)),
            jsonResponse(
                201,
                "{\"session\": {\"id\": \"S1\", \"status\": \"open\", \"turns\": 0}, \"started\": true}"
            ),
            serverError(500, code: "boom", message: "bad"),
            serverError(500, code: "boom", message: "bad"),
            serverError(500, code: "boom", message: "bad"),
        ])

        await core.load()
        XCTAssertNil(core.state.sessionId)
        XCTAssertTrue(core.state.messages.isEmpty)

        await core.send("why?")
        await core.send("why?")
        await core.send("other")

        let requests = transport.requests
        XCTAssertEqual(requests.count, 5)
        XCTAssertEqual(
            requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/desk/decisions/d1/chat"
        )
        XCTAssertEqual(requests[1].httpMethod, "POST")
        XCTAssertEqual(
            requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/desk/decisions/d1/chat"
        )
        for index in 2..<5 {
            XCTAssertEqual(requests[index].httpMethod, "POST")
            XCTAssertEqual(
                requests[index].url?.absoluteString,
                "https://conductor.example.test/api/v1/conductor/sessions/S1/messages"
            )
        }
        let firstId = try XCTUnwrap(bodyObject(of: requests[2])["send_id"] as? String)
        let retryId = try XCTUnwrap(bodyObject(of: requests[3])["send_id"] as? String)
        let differentId = try XCTUnwrap(bodyObject(of: requests[4])["send_id"] as? String)
        XCTAssertEqual(firstId, retryId)
        XCTAssertNotEqual(firstId, differentId)
        XCTAssertEqual(try bodyObject(of: requests[2])["message"] as? String, "why?")
        XCTAssertEqual(try bodyObject(of: requests[4])["message"] as? String, "other")
    }

    @MainActor
    func testDecisionChatRefusalDisablesComposer() async throws {
        let (core, transport) = try makeCore(.decision(id: "d1"), responses: [
            serverError(409, code: "decision_answered", message: "answered")
        ])

        await core.send("why?")
        XCTAssertEqual(core.state.error, "This decision is answered.")
        XCTAssertFalse(core.state.canSend)
        XCTAssertTrue(core.state.isDecisionAnswered)
        XCTAssertNil(core.state.pendingText)
        XCTAssertEqual(core.state.composerText, "why?")
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests[0].httpMethod, "POST")
    }

    @MainActor
    func testClosedDecisionChatContinuesAndReloadsOpen() async throws {
        let closedEntry = "{\"id\": \"S1\", \"status\": \"closed\", \"turns\": 2}"
        let openEntry = "{\"id\": \"S1\", \"status\": \"open\", \"turns\": 2}"
        let (core, transport) = try makeCore(.decision(id: "d1"), responses: [
            jsonResponse(200, decisionChatJSON(session: closedEntry)),
            jsonResponse(200, sessionJSON(status: "closed", turns: 2, messages: [userMessage("hello")])),
            jsonResponse(200, "{\"session\": \(openEntry), \"reopened\": true}"),
            jsonResponse(200, decisionChatJSON(session: openEntry)),
            jsonResponse(200, sessionJSON(status: "open", turns: 2, messages: [userMessage("hello")])),
        ])

        await core.load()
        XCTAssertTrue(core.state.isReadOnly)
        XCTAssertTrue(core.state.canContinue)
        XCTAssertFalse(core.state.canSend)
        XCTAssertEqual(core.state.status, "closed")

        await core.continueChat()
        XCTAssertFalse(core.state.isReadOnly)
        XCTAssertFalse(core.state.canContinue)
        XCTAssertEqual(core.state.status, "open")
        XCTAssertTrue(core.state.canSend)
        XCTAssertEqual(transport.requests.count, 5)
        XCTAssertEqual(transport.requests[2].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[2].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/desk/decisions/d1/chat/continue"
        )
    }

    @MainActor
    func testClosedSessionIsReadOnlyAndSendsNothing() async throws {
        let (core, transport) = try makeCore(.session(id: "S1"), responses: [
            jsonResponse(200, sessionJSON(status: "closed", turns: 3, messages: [userMessage("hello")]))
        ])

        await core.load()
        XCTAssertTrue(core.state.isReadOnly)
        XCTAssertFalse(core.state.canContinue)
        XCTAssertFalse(core.state.canSend)

        await core.send("hello")
        XCTAssertEqual(transport.requests.count, 1)
    }

    @MainActor
    func testStopIgnoresNoTurnInProgressAndReloads() async throws {
        let (core, transport) = try makeCore(.session(id: "S1"), responses: [
            serverError(409, code: "no_turn_in_progress", message: "no turn"),
            jsonResponse(200, sessionJSON()),
        ])

        await core.stop()
        XCTAssertNil(core.state.error)
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(transport.requests[0].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/sessions/S1/stop"
        )
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/sessions/S1"
        )
    }

    @MainActor
    func testFailedPollKeepsTranscriptAndPollingContinues() async throws {
        let (core, _) = try makeCore(.session(id: "S1"), responses: [
            jsonResponse(
                200,
                sessionJSON(turnInProgress: true, messages: [userMessage("hello")])
            ),
            serverError(500, code: "boom", message: "bad"),
            jsonResponse(
                200,
                sessionJSON(
                    turnInProgress: false,
                    messages: [userMessage("hello"), assistantMessage("done")]
                )
            ),
        ])

        await core.load()
        XCTAssertEqual(core.state.messages.count, 1)
        XCTAssertTrue(core.state.isPolling)

        await core.poll()
        XCTAssertEqual(core.state.messages.count, 1)
        XCTAssertEqual(core.state.error, "Server error 500: bad.")
        XCTAssertTrue(core.state.isPolling)

        await core.poll()
        XCTAssertEqual(core.state.messages.count, 2)
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.isPolling)
    }
    @MainActor
    func testStopErrorSurvivesLaterSuccessfulPollUntilNextAction() async throws {
        let (core, _) = try makeCore(
            .session(id: "S1"),
            responses: [
                jsonResponse(200, sessionJSON(turnInProgress: true)),
                serverError(500, code: "boom", message: "bad"),
                jsonResponse(200, sessionJSON(turnInProgress: true)),
            ]
        )
        await core.load()
        await core.stop()
        let stopError = core.state.error
        XCTAssertNotNil(stopError)

        await core.poll()
        XCTAssertEqual(core.state.error, stopError)
    }
    @MainActor
    func testReadErrorDoesNotReplaceActionErrorAndClearsOnSuccessfulRead() async throws {
        let (core, _) = try makeCore(
            .session(id: "S1"),
            responses: [
                jsonResponse(200, sessionJSON(turnInProgress: true)),
                serverError(500, code: "boom", message: "stop failed"),
                serverError(503, code: "down", message: "read failed"),
                jsonResponse(200, sessionJSON(turnInProgress: true)),
            ]
        )
        await core.load()
        await core.stop()
        let stopError = core.state.error
        XCTAssertNotNil(stopError)

        await core.poll()
        XCTAssertEqual(core.state.error, stopError)

        await core.poll()
        XCTAssertEqual(core.state.error, stopError)
    }

    @MainActor
    func testStaleReadReturningAfterSendDoesNotStopPolling() async throws {
        let transport = ControlledTransport()
        let core = ChatThreadCore(source: .session(id: "S1"), client: try testClient(transport: transport))

        let loadTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        transport.respondJSON(at: 0, sessionJSON())
        await loadTask.value

        let pollTask = Task { @MainActor in await core.poll() }
        _ = await transport.waitForRequestCount(2)

        core.setComposerText("hello")
        let sendTask = Task { @MainActor in await core.send() }
        _ = await transport.waitForRequestCount(3)
        transport.respondJSON(at: 2, "{}")
        await sendTask.value
        XCTAssertTrue(core.state.isPolling)

        // The older snapshot (no turn running) returns after the send's reply.
        transport.respondJSON(at: 1, sessionJSON())
        await pollTask.value
        XCTAssertTrue(core.state.isPolling)
        XCTAssertEqual(core.state.pendingText, "hello")
    }

    @MainActor
    private final class SleepGate {
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private(set) var sleeps = 0

        func sleep(_ seconds: TimeInterval) async {
            sleeps += 1
            await withCheckedContinuation { waiters.append($0) }
        }

        func waitForSleeps(_ count: Int) async {
            while sleeps < count { await Task.yield() }
        }

        func tick() async {
            while waiters.isEmpty { await Task.yield() }
            waiters.removeFirst().resume()
        }

        func releaseAll() {
            let pending = waiters
            waiters = []
            pending.forEach { $0.resume() }
        }
    }

    @MainActor
    private func makePollingCore(
        gate: SleepGate,
        responses: [HTTPResponse]
    ) throws -> (ChatThreadCore, StubTransport) {
        let transport = StubTransport(httpResponses: responses)
        let core = ChatThreadCore(
            source: .session(id: "S1"),
            client: try testClient(transport: transport),
            sleep: { await gate.sleep($0) }
        )
        return (core, transport)
    }

    @MainActor
    func testActivatePollsUntilTurnEndsThenStops() async throws {
        let gate = SleepGate()
        let (core, transport) = try makePollingCore(gate: gate, responses: [
            jsonResponse(200, sessionJSON(turnInProgress: true)),
            jsonResponse(200, sessionJSON(turnInProgress: true)),
            jsonResponse(200, sessionJSON(turnInProgress: false)),
        ])
        await core.activate()
        XCTAssertTrue(core.state.isPolling)
        XCTAssertEqual(transport.requests.count, 1)

        await gate.tick()
        while transport.requests.count < 2 { await Task.yield() }
        XCTAssertTrue(core.state.isPolling)

        await gate.tick()
        while transport.requests.count < 3 { await Task.yield() }
        while core.state.isPolling { await Task.yield() }
        XCTAssertFalse(core.state.isPolling)

        let sleepsAfterStop = gate.sleeps
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(gate.sleeps, sleepsAfterStop)
        XCTAssertEqual(transport.requests.count, 3)
        gate.releaseAll()
    }

    @MainActor
    func testDeactivateStopsPollingAndWakeRestartsIt() async throws {
        let gate = SleepGate()
        let (core, transport) = try makePollingCore(gate: gate, responses: [
            jsonResponse(200, sessionJSON(turnInProgress: true)),
            jsonResponse(200, sessionJSON(turnInProgress: true)),
            jsonResponse(200, sessionJSON(turnInProgress: true)),
        ])
        await core.activate()
        await gate.waitForSleeps(1)

        core.deactivate()
        await gate.tick()
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(transport.requests.count, 1, "deactivated chat must not poll")

        await core.wake()
        XCTAssertEqual(transport.requests.count, 2)
        await gate.waitForSleeps(2)
        await gate.tick()
        while transport.requests.count < 3 { await Task.yield() }
        XCTAssertEqual(transport.requests.count, 3)
        core.deactivate()
        gate.releaseAll()
    }
}
