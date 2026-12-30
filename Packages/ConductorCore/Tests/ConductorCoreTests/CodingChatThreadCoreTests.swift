import Foundation
import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private enum CodingChatTestFixtures {
    static let chatID = "c1"
    static let streamPath = "/api/v1/coding-chats/c1/chat-turns/chats/c1/turns/t1/stream"

    static func userMessage(_ text: String) -> String {
        "{\"role\": \"user\", \"text\": \"\(text)\"}"
    }

    static func assistantMessage(_ text: String) -> String {
        "{\"role\": \"assistant\", \"parts\": [{\"type\": \"text\", \"text\": \"\(text)\"}]}"
    }

    static func streamBody(_ lines: [String]) -> String {
        lines.joined(separator: "\n") + "\n"
    }

    static func viewJSON(
        status: String = "idle",
        model: String = "m-claude",
        effort: String = "medium",
        mode: String = "build",
        buildAllowed: Bool = true,
        sessionId: String? = nil,
        activeTurn: Bool = false,
        activeStreamPath: String = CodingChatTestFixtures.streamPath,
        messages: [String] = [],
        optionsJSON: String? = nil,
        queuedMessagesJSON: String? = nil,
        errorJSON: String? = nil
    ) -> String {
        let turn: String
        if activeTurn {
            turn = """
            {"turn_id": "t1", "state": "running", "started_at": "2026-12-26T03:04:00+00:00", "stream": "\(activeStreamPath)"}
            """
        } else {
            turn = "null"
        }
        let session = sessionId.map { "\"\($0)\"" } ?? "null"
        var parts = [
            "\"id\": \"\(chatID)\"",
            "\"label\": \"proj\"",
            "\"harness\": \"claude\"",
            "\"model\": \"\(model)\"",
            "\"effort\": \"\(effort)\"",
            "\"mode\": \"\(mode)\"",
            "\"build_allowed\": \(buildAllowed ? "true" : "false")",
            "\"cwd\": \"/work/proj\"",
            "\"status\": \"\(status)\"",
            "\"session_id\": \(session)",
            "\"active_turn\": \(turn)",
            "\"messages\": [\(messages.joined(separator: ","))]",
        ]
        if let optionsJSON {
            parts.append("\"options\": \(optionsJSON)")
        }
        if let queuedMessagesJSON {
            parts.append("\"queued_messages\": \(queuedMessagesJSON)")
        }
        if let errorJSON {
            parts.append("\"error\": \(errorJSON)")
        }
        return "{\(parts.joined(separator: ",\n"))}"
    }

    static func queuedMessage(_ id: String, _ text: String) -> String {
        """
        {"id": "\(id)", "text": "\(text)", "created_at": "2026-12-26T03:04:30+00:00", "updated_at": "2026-12-26T03:04:30+00:00"}
        """
    }

    static func queuedMessagesJSON(_ entries: [(String, String)]) -> String {
        "[" + entries.map { queuedMessage($0.0, $0.1) }.joined(separator: ", ") + "]"
    }

    static func queuedTurnJSON(_ entries: [(String, String)]) -> String {
        let list = queuedMessagesJSON(entries)
        let single = entries.first.map { queuedMessage($0.0, $0.1) } ?? "null"
        return """
        {"chat_id": "\(chatID)", "state": "queued", "turn_id": "turn-1", "stream": "\(streamPath)", "queued_message": \(single), "queued_messages": \(list)}
        """
    }

    static func turnStartedJSON(streamPath: String = CodingChatTestFixtures.streamPath) -> String {
        """
        {"turn_id": "turn-1", "chat_id": "\(chatID)", "state": "running", "stream": "\(streamPath)"}
        """
    }

    static func serverError(_ status: Int, code: String, message: String) -> HTTPResponse {
        jsonResponse(status, "{\"detail\": {\"code\": \"\(code)\", \"message\": \"\(message)\"}}")
    }
}

@MainActor
private final class SleepRecorder {
    private(set) var sleeps = 0

    func sleep(_ seconds: TimeInterval) async {
        sleeps += 1
        await Task.yield()
    }
}

final class CodingChatThreadCoreTests: XCTestCase {
    @MainActor
    private func makeCore(
        _ results: [Result<HTTPResponse, any Error>],
        now: @escaping @MainActor () -> Date = { Date() },
        sleep: @escaping @MainActor (TimeInterval) async -> Void = { _ in
            await Task.yield()
        }
    ) throws -> (CodingChatThreadCore, StubTransport) {
        let transport = StubTransport(responses: results)
        let client = try testClient(transport: transport)
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: client,
            now: now,
            sleep: sleep
        )
        return (core, transport)
    }

    @MainActor
    private func waitUntil(
        _ condition: @MainActor () -> Bool,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        for _ in 0..<2000 {
            if condition() {
                return
            }
            await Task.yield()
        }
        XCTFail("condition not met in time", file: file, line: line)
    }

    private func bodyObject(of request: URLRequest) throws -> [String: Any] {
        let body = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @MainActor
    func testActivateFollowsActiveTurnThenReloadsStoredRows() async throws {
        var liveTexts: [String] = []
        let (core, transport) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "running",
                    activeTurn: true,
                    messages: [CodingChatTestFixtures.userMessage("hello")]
                )
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.streamBody([
                    "{\"type\":\"text\",\"text\":\"live reply\"}",
                    "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
                ])
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "idle",
                    sessionId: "s1",
                    messages: [
                        CodingChatTestFixtures.userMessage("hello"),
                        CodingChatTestFixtures.assistantMessage("live reply"),
                    ]
                )
            )),
        ])
        core.onChange = { state in
            if let live = state.liveTurn, let first = live.parts.first,
               case .text(let value) = first
            {
                liveTexts.append(value)
            }
        }

        let activeStartedAt = try XCTUnwrap(
            ISO8601DateFormatter().date(from: "2026-12-26T03:04:00+00:00")
        )
        await core.activate()
        XCTAssertEqual(core.state.turnStartedAt, activeStartedAt)
        await waitUntil {
            transport.requests.count >= 3
                && core.state.liveTurn == nil
                && core.state.messages.count == 2
        }

        XCTAssertTrue(liveTexts.contains("live reply"))
        XCTAssertEqual(core.state.messages.map(\.role), ["user", "assistant"])
        XCTAssertEqual(core.state.messages.last?.text, "live reply")
        XCTAssertNil(core.state.liveTurn)
        XCTAssertNil(core.state.turnStartedAt)
        XCTAssertEqual(core.state.sessionId, "s1")
        XCTAssertNil(core.state.error)
        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1"
        )
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test\(CodingChatTestFixtures.streamPath)"
        )
    }

    @MainActor
    func testSendPostsTurnOptionsShowsPendingUntilReloadAndHandlesConflict() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let (core, transport) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(optionsJSON: Fixtures.codingChatOptionsJSON)
            )),
            .success(jsonResponse(202, Fixtures.codingTurnStartedJSON)),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.streamBody([
                    "{\"type\":\"text\",\"text\":\"fixing\"}",
                    "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
                ])
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "idle",
                    sessionId: "s1",
                    messages: [
                        CodingChatTestFixtures.userMessage("fix it"),
                        CodingChatTestFixtures.assistantMessage("fixing"),
                    ]
                )
            )),
        ], now: { fixedNow })
        await core.activate()
        core.selectModel("m-claude-high")
        core.selectMode(.plan)
        XCTAssertEqual(core.state.turnOptions.effort, "high")

        await core.send("fix it")
        XCTAssertEqual(core.state.pendingText, "fix it")
        XCTAssertEqual(core.state.composerText, "")
        XCTAssertEqual(core.state.turnStartedAt, fixedNow)

        let postBody = try bodyObject(of: transport.requests[1])
        XCTAssertEqual(postBody["message"] as? String, "fix it")
        XCTAssertEqual(postBody["model"] as? String, "m-claude-high")
        XCTAssertEqual(postBody["effort"] as? String, "high")
        XCTAssertEqual(postBody["mode"] as? String, "plan")

        await waitUntil {
            transport.requests.count >= 4
                && core.state.liveTurn == nil
                && core.state.pendingText == nil
        }
        XCTAssertEqual(core.state.messages.map(\.text), ["fix it", "fixing"])
        XCTAssertNil(core.state.pendingText)

        let conflictTransport = StubTransport(httpResponses: [
            jsonResponse(200, CodingChatTestFixtures.viewJSON()),
            CodingChatTestFixtures.serverError(409, code: "turn_in_progress", message: "busy"),
            jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    messages: [
                        CodingChatTestFixtures.userMessage("first"),
                        CodingChatTestFixtures.assistantMessage("answer"),
                    ]
                )
            ),
        ])
        let conflictCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: conflictTransport)
        )
        await conflictCore.activate()
        conflictCore.setComposerText("again")
        await conflictCore.send()

        XCTAssertEqual(conflictCore.state.composerText, "again")
        XCTAssertNil(conflictCore.state.pendingText)
        XCTAssertNil(conflictCore.state.error)
        XCTAssertEqual(conflictCore.state.messages.count, 2)
        XCTAssertEqual(conflictTransport.requests.count, 3)
    }

    @MainActor
    func testStreamErrorSleepsReloadsAndReattaches() async throws {
        let recorder = SleepRecorder()
        let (core, transport) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
            )),
            .failure(URLError(.networkConnectionLost)),
            .success(CodingChatTestFixtures.serverError(500, code: "boom", message: "bad")),
            .success(CodingChatTestFixtures.serverError(500, code: "boom", message: "bad")),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.streamBody([
                    "{\"type\":\"text\",\"text\":\"retry ok\"}",
                    "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
                ])
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "idle",
                    sessionId: "s1",
                    messages: [CodingChatTestFixtures.assistantMessage("retry ok")]
                )
            )),
        ], sleep: { await recorder.sleep($0) })

        await core.activate()
        await waitUntil {
            transport.requests.count >= 7
                && core.state.liveTurn == nil
                && core.state.messages.contains { $0.text == "retry ok" }
        }

        XCTAssertEqual(recorder.sleeps, 4)
        XCTAssertNil(core.state.error)
        XCTAssertEqual(core.state.messages.last?.text, "retry ok")
        XCTAssertEqual(core.state.sessionId, "s1")
        XCTAssertEqual(transport.requests.count, 7)
    }

    @MainActor
    func testThreeFailedReloadsSetErrorAndStopRetrying() async throws {
        let recorder = SleepRecorder()
        let (core, transport) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
            )),
            .failure(URLError(.networkConnectionLost)),
            .success(CodingChatTestFixtures.serverError(500, code: "boom", message: "bad")),
            .success(CodingChatTestFixtures.serverError(500, code: "boom", message: "bad")),
            .success(CodingChatTestFixtures.serverError(500, code: "boom", message: "bad")),
        ], sleep: { await recorder.sleep($0) })

        await core.activate()
        await waitUntil {
            core.state.error != nil && transport.requests.count >= 5
        }
        for _ in 0..<20 {
            await Task.yield()
        }

        XCTAssertEqual(transport.requests.count, 5)
        XCTAssertEqual(recorder.sleeps, 3)
        XCTAssertNotNil(core.state.error)
    }

    @MainActor
    func testStream404IsTreatedAsEndedWithoutError() async throws {
        let recorder = SleepRecorder()
        let (core, transport) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
            )),
            .success(CodingChatTestFixtures.serverError(404, code: "not_found", message: "no such turn")),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.streamBody([
                    "{\"type\":\"text\",\"text\":\"done\"}",
                    "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
                ])
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "idle",
                    sessionId: "s1",
                    messages: [
                        CodingChatTestFixtures.userMessage("hello"),
                        CodingChatTestFixtures.assistantMessage("done"),
                    ]
                )
            )),
        ], sleep: { await recorder.sleep($0) })

        await core.activate()
        await waitUntil {
            transport.requests.count >= 5
                && core.state.liveTurn == nil
                && core.state.messages.count == 2
        }

        XCTAssertNil(core.state.error)
        XCTAssertEqual(recorder.sleeps, 1)
        XCTAssertEqual(core.state.messages.last?.text, "done")
        XCTAssertEqual(transport.requests.count, 5)
    }

    @MainActor
    func testReloadShowsViewErrorOnlyWhenNoActiveTurn() async throws {
        let (core, _) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "idle",
                    messages: [CodingChatTestFixtures.userMessage("hello")],
                    errorJSON: "{\"code\": \"run_error\", \"message\": \"The agent failed.\"}"
                )
            )),
        ])
        await core.activate()
        XCTAssertEqual(core.state.error, "The agent failed.")

        let (activeCore, activeTransport) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "running",
                    activeTurn: true,
                    errorJSON: "{\"code\": \"run_error\", \"message\": \"stale error\"}"
                )
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.streamBody([
                    "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
                ])
            )),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "idle",
                    sessionId: "s1",
                    messages: [CodingChatTestFixtures.userMessage("hello")]
                )
            )),
        ])
        var seenErrors: [String?] = []
        activeCore.onChange = { state in
            seenErrors.append(state.error)
        }
        await activeCore.activate()
        await waitUntil {
            activeTransport.requests.count >= 3 && activeCore.state.liveTurn == nil
        }
        XCTAssertNil(activeCore.state.error)
        XCTAssertFalse(seenErrors.contains("stale error"))
    }

    @MainActor
    func testSendIsIgnoredForClosedBlankOrRunningChat() async throws {
        let closedTransport = StubTransport(httpResponses: [
            jsonResponse(200, CodingChatTestFixtures.viewJSON(status: "closed"))
        ])
        let closedCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: closedTransport)
        )
        await closedCore.activate()
        await closedCore.send("hello")
        XCTAssertEqual(closedTransport.requests.count, 1)

        let blankTransport = StubTransport(httpResponses: [
            jsonResponse(200, CodingChatTestFixtures.viewJSON())
        ])
        let blankCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: blankTransport)
        )
        await blankCore.activate()
        await blankCore.send("   ")
        XCTAssertEqual(blankTransport.requests.count, 1)

        let runningTransport = StubTransport(httpResponses: [
            jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
            )
        ])
        let runningCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: runningTransport),
            retryDelay: 0,
            sleep: { _ in await Task.yield() }
        )
        await runningCore.activate()
        // A running turn no longer blocks the composer: a send while it streams queues.
        XCTAssertTrue(runningCore.canSend)
        runningCore.deactivate()
        for _ in 0..<5 {
            await Task.yield()
        }
    }

    @MainActor
    func testModelSelectionKeepsOrDefaultsEffort() async throws {
        let options = """
        {
          "harnesses": [
            {
              "harness": "claude",
              "chat_ready": true,
              "models": [
                {"model": "keep", "efforts": ["low", "high"]},
                {"model": "medium-only", "efforts": ["low", "medium"]},
                {"model": "first-only", "efforts": ["low", "high"]},
                {"model": "no-efforts", "efforts": []}
              ]
            }
          ]
        }
        """
        let (core, _) = try makeCore([
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(effort: "high", optionsJSON: options)
            ))
        ])
        await core.activate()
        XCTAssertEqual(core.state.turnOptions.effort, "high")

        core.selectModel("keep")
        XCTAssertEqual(core.state.turnOptions.effort, "high")

        core.selectModel("medium-only")
        XCTAssertEqual(core.state.turnOptions.effort, "medium")

        core.selectModel("first-only")
        XCTAssertEqual(core.state.turnOptions.effort, "low")

        core.selectModel("no-efforts")
        XCTAssertEqual(core.state.turnOptions.effort, "")
    }

    @MainActor
    func testStopCloseAndOpenTerminalReloadAndSetTerminal() async throws {
        let closedSummary = Fixtures.codingChatSummaryJSON.replacingOccurrences(
            of: "\"status\": \"idle\"",
            with: "\"status\": \"closed\""
        )
        let (core, transport) = try makeCore([
            .success(jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1"))),
            .success(jsonResponse(200, "{\"stopped\": true}")),
            .success(jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1"))),
            .success(jsonResponse(201, Fixtures.terminalRecordJSON)),
            .success(jsonResponse(200, closedSummary)),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "closed",
                    sessionId: "s1",
                    messages: [CodingChatTestFixtures.userMessage("hello")]
                )
            )),
        ])
        await core.activate()

        await core.stop()
        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertEqual(transport.requests[1].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/stop"
        )

        await core.openTerminal()
        XCTAssertEqual(core.state.openedTerminal?.id, "a1b2c3d4")
        XCTAssertEqual(transport.requests.count, 4)
        XCTAssertEqual(transport.requests[3].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[3].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/open-terminal"
        )

        await core.close()
        XCTAssertEqual(transport.requests.count, 6)
        XCTAssertEqual(transport.requests[4].httpMethod, "DELETE")
        XCTAssertEqual(
            transport.requests[4].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1"
        )
        XCTAssertEqual(core.state.chat?.status, CodingChatStatus.closed)
        XCTAssertTrue(core.state.isClosed)
        XCTAssertFalse(core.state.canSend)

        let refusalTransport = StubTransport(httpResponses: [
            jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1")),
            CodingChatTestFixtures.serverError(409, code: "no_session", message: "no stored session"),
        ])
        let refusalCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: refusalTransport)
        )
        await refusalCore.activate()
        await refusalCore.openTerminal()
        XCTAssertNil(refusalCore.state.openedTerminal)
        XCTAssertEqual(refusalCore.state.error, "Server error 409: no stored session.")

        let runningTransport = ControlledTransport()
        let runningCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: runningTransport)
        )
        let runningActivate = Task { @MainActor in await runningCore.activate() }
        _ = await runningTransport.waitForRequestCount(1)
        XCTAssertTrue(runningTransport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(status: "running", sessionId: "s1", activeTurn: true)
        ))
        await runningActivate.value
        _ = await runningTransport.waitForRequestCount(2)
        XCTAssertTrue(runningCore.state.hasTurnRunning)

        runningCore.deactivate()
        XCTAssertTrue(runningTransport.respondJSON(
            at: 1,
            CodingChatTestFixtures.streamBody([
                "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
            ])
        ))
        for _ in 0..<20 {
            await Task.yield()
        }

        let stopTask = Task { @MainActor in await runningCore.stop() }
        _ = await runningTransport.waitForRequestCount(3)
        XCTAssertEqual(runningTransport.requests[2].httpMethod, "POST")
        XCTAssertTrue(runningTransport.respond(
            at: 2,
            with: CodingChatTestFixtures.serverError(409, code: "no_turn_in_progress", message: "no turn")
        ))
        _ = await runningTransport.waitForRequestCount(4)
        XCTAssertTrue(runningTransport.respondJSON(
            at: 3,
            CodingChatTestFixtures.viewJSON(status: "idle", sessionId: "s1")
        ))
        await stopTask.value

        XCTAssertNil(runningCore.state.error)
        XCTAssertFalse(runningCore.state.hasTurnRunning)
        XCTAssertTrue(runningCore.canSend)
    }

    @MainActor
    func testDeactivateCancelsFollowAndWakeRefollowsFromEmptyLiveTurn() async throws {
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )

        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await activateTask.value
        _ = await transport.waitForRequestCount(2)

        core.deactivate()
        XCTAssertTrue(transport.respondJSON(
            at: 1,
            CodingChatTestFixtures.streamBody([
                "{\"type\":\"text\",\"text\":\"stale\"}",
                "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
            ])
        ))
        for _ in 0..<20 {
            await Task.yield()
        }
        XCTAssertEqual(core.state.messages.count, 1)
        XCTAssertEqual(core.state.liveTurn?.parts.count, 0)
        XCTAssertEqual(transport.requests.count, 2)

        let wakeTask = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await wakeTask.value
        _ = await transport.waitForRequestCount(4)
        XCTAssertEqual(core.state.messages.count, 1)
        XCTAssertEqual(core.state.liveTurn, LiveTurn())

        XCTAssertTrue(transport.respondJSON(
            at: 3,
            CodingChatTestFixtures.streamBody([
                "{\"type\":\"text\",\"text\":\"fresh\"}",
                "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
            ])
        ))
        _ = await transport.waitForRequestCount(5)
        XCTAssertTrue(transport.respondJSON(
            at: 4,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [
                    CodingChatTestFixtures.userMessage("hello"),
                    CodingChatTestFixtures.assistantMessage("fresh"),
                ]
            )
        ))
        await waitUntil {
            core.state.liveTurn == nil && core.state.messages.count == 2
        }
        XCTAssertEqual(core.state.messages.last?.text, "fresh")
        XCTAssertEqual(core.state.sessionId, "s1")

        let sendTransport = ControlledTransport()
        let sendCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: sendTransport)
        )
        let sendActivate = Task { @MainActor in await sendCore.activate() }
        _ = await sendTransport.waitForRequestCount(1)
        XCTAssertTrue(sendTransport.respondJSON(at: 0, CodingChatTestFixtures.viewJSON()))
        await sendActivate.value

        let sendTask = Task { @MainActor in await sendCore.send("queued") }
        _ = await sendTransport.waitForRequestCount(2)
        XCTAssertEqual(sendTransport.requests[1].httpMethod, "POST")
        sendCore.deactivate()
        XCTAssertTrue(sendTransport.respondJSON(
            at: 1,
            status: 202,
            Fixtures.codingTurnStartedJSON
        ))
        await sendTask.value
        for _ in 0..<20 {
            await Task.yield()
        }
        XCTAssertFalse(sendCore.state.isSending)
        XCTAssertEqual(sendTransport.requests.count, 2)
        XCTAssertEqual(sendCore.state.pendingText, "queued")
        XCTAssertTrue(sendCore.state.hasTurnRunning)
        XCTAssertTrue(sendCore.canSend)

        let sendWake = Task { @MainActor in await sendCore.wake() }
        _ = await sendTransport.waitForRequestCount(3)
        XCTAssertTrue(sendCore.state.hasTurnRunning)
        XCTAssertTrue(sendCore.canSend)
        XCTAssertTrue(sendTransport.respondJSON(
            at: 2,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await sendWake.value
        XCTAssertTrue(sendCore.state.hasTurnRunning)
        XCTAssertTrue(sendCore.canSend)
        XCTAssertEqual(sendCore.state.error, "Server error 500: bad.")

        let sendFollowWake = Task { @MainActor in await sendCore.wake() }
        _ = await sendTransport.waitForRequestCount(4)
        XCTAssertTrue(sendTransport.respondJSON(
            at: 3,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [CodingChatTestFixtures.userMessage("queued")]
            )
        ))
        await sendFollowWake.value
        _ = await sendTransport.waitForRequestCount(5)
        XCTAssertEqual(sendCore.state.liveTurn, LiveTurn())
        XCTAssertNil(sendCore.state.pendingText)
        XCTAssertTrue(sendTransport.respondJSON(
            at: 4,
            CodingChatTestFixtures.streamBody([
                "{\"type\":\"text\",\"text\":\"answer\"}",
                "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
            ])
        ))
        _ = await sendTransport.waitForRequestCount(6)
        XCTAssertTrue(sendTransport.respondJSON(
            at: 5,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [
                    CodingChatTestFixtures.userMessage("queued"),
                    CodingChatTestFixtures.assistantMessage("answer"),
                ]
            )
        ))
        await waitUntil {
            sendCore.state.liveTurn == nil && sendCore.state.messages.count == 2
        }
        XCTAssertEqual(sendCore.state.messages.last?.text, "answer")
    }

    @MainActor
    private func makeFailedWakeState() async throws -> (CodingChatThreadCore, ControlledTransport) {
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )
        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(at: 0, CodingChatTestFixtures.viewJSON()))
        await activateTask.value

        let sendTask = Task { @MainActor in await core.send("hello") }
        _ = await transport.waitForRequestCount(2)
        core.deactivate()
        XCTAssertTrue(transport.respondJSON(
            at: 1,
            status: 202,
            Fixtures.codingTurnStartedJSON
        ))
        await sendTask.value

        let wakeTask = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await wakeTask.value
        return (core, transport)
    }

    @MainActor
    func testWakeReloadFailureKeepsRunningTurnAndBlocksSend() async throws {
        let (core, transport) = try await makeFailedWakeState()

        XCTAssertTrue(core.state.hasTurnRunning)
        XCTAssertTrue(core.canSend)
        XCTAssertEqual(core.state.pendingText, "hello")
        XCTAssertEqual(core.state.error, "Server error 500: bad.")
        XCTAssertEqual(transport.requests.count, 3)

        // With the new canSend rule the composer stays active and this send queues instead of being blocked.
        let queuedSend = Task { @MainActor in await core.send("next") }
        _ = await transport.waitForRequestCount(4)
        XCTAssertEqual(transport.requests[3].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[3].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/turns"
        )
        let postBody = try bodyObject(of: transport.requests[3])
        XCTAssertEqual(postBody["message"] as? String, "next")
        XCTAssertNil(postBody["mode"])
        XCTAssertTrue(transport.respondJSON(
            at: 3,
            status: 202,
            CodingChatTestFixtures.queuedTurnJSON([("q1", "next")])
        ))
        await queuedSend.value

        XCTAssertEqual(core.state.queuedMessages.map(\.id), ["q1"])
        XCTAssertEqual(core.state.queuedMessages.map(\.text), ["next"])
        XCTAssertEqual(core.state.composerText, "")
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testSecondWakeAfterFailedWakeFollowsActiveTurnOrClearsForIdleView() async throws {
        // (a) Still active: refollow the stream, keep the pending text, allow a queued send.
        let (activeCore, activeTransport) = try await makeFailedWakeState()
        let activeWake = Task { @MainActor in await activeCore.wake() }
        _ = await activeTransport.waitForRequestCount(4)
        XCTAssertTrue(activeTransport.respondJSON(
            at: 3,
            CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
        ))
        await activeWake.value
        _ = await activeTransport.waitForRequestCount(5)
        XCTAssertEqual(
            activeTransport.requests[4].url?.absoluteString,
            "https://conductor.example.test\(CodingChatTestFixtures.streamPath)"
        )
        XCTAssertEqual(activeCore.state.liveTurn, LiveTurn())
        XCTAssertTrue(activeCore.state.hasTurnRunning)
        XCTAssertEqual(activeCore.state.pendingText, "hello")
        XCTAssertTrue(activeCore.canSend)

        XCTAssertTrue(activeTransport.respondJSON(
            at: 4,
            CodingChatTestFixtures.streamBody([
                "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
            ])
        ))
        _ = await activeTransport.waitForRequestCount(6)
        XCTAssertTrue(activeTransport.respondJSON(
            at: 5,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await waitUntil {
            activeCore.state.liveTurn == nil && activeCore.state.pendingText == nil
        }

        // (b) Finished: an idle view with the stored row clears the turn and pending text.
        let (idleCore, idleTransport) = try await makeFailedWakeState()
        let idleWake = Task { @MainActor in await idleCore.wake() }
        _ = await idleTransport.waitForRequestCount(4)
        XCTAssertTrue(idleTransport.respondJSON(
            at: 3,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await idleWake.value

        XCTAssertNil(idleCore.state.liveTurn)
        XCTAssertNil(idleCore.state.pendingText)
        XCTAssertNil(idleCore.state.error)
        XCTAssertTrue(idleCore.canSend)
        XCTAssertEqual(idleTransport.requests.count, 4)
    }

    @MainActor
    func testSendWaitsForReloadOfEndedTurn() async throws {
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )

        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await activateTask.value
        _ = await transport.waitForRequestCount(2)

        XCTAssertTrue(transport.respondJSON(
            at: 1,
            CodingChatTestFixtures.streamBody([
                "{\"type\":\"text\",\"text\":\"reply\"}",
                "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
            ])
        ))
        _ = await transport.waitForRequestCount(3)
        XCTAssertEqual(core.state.liveTurn?.isEnded, true)
        XCTAssertFalse(core.state.hasTurnRunning)
        XCTAssertFalse(core.canSend)

        core.setComposerText("next")
        await core.send("next")
        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertEqual(core.state.composerText, "next")
        XCTAssertNil(core.state.pendingText)

        core.deactivate()
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [
                    CodingChatTestFixtures.userMessage("hello"),
                    CodingChatTestFixtures.assistantMessage("reply"),
                ]
            )
        ))
        for _ in 0..<20 {
            await Task.yield()
        }

        let failedWake = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(
            at: 3,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await failedWake.value

        XCTAssertEqual(core.state.liveTurn?.isEnded, true)
        XCTAssertEqual(core.state.liveTurn?.parts, [.text("reply")])
        XCTAssertFalse(core.state.hasTurnRunning)
        XCTAssertFalse(core.canSend)
        XCTAssertEqual(core.state.error, "Server error 500: bad.")

        let goodWake = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(5)
        XCTAssertTrue(transport.respondJSON(
            at: 4,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [
                    CodingChatTestFixtures.userMessage("hello"),
                    CodingChatTestFixtures.assistantMessage("reply"),
                ]
            )
        ))
        await goodWake.value

        XCTAssertNil(core.state.liveTurn)
        XCTAssertNil(core.state.error)
        XCTAssertTrue(core.canSend)
        XCTAssertEqual(core.state.messages.count, 2)
    }

    @MainActor
    func testWakeDuringInFlightSendKeepsPendingText() async throws {
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )

        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(
                messages: [CodingChatTestFixtures.userMessage("queued")]
            )
        ))
        await activateTask.value

        let sendTask = Task { @MainActor in await core.send("queued") }
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(core.state.isSending)

        let wakeTask = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                messages: [CodingChatTestFixtures.userMessage("queued")]
            )
        ))
        await wakeTask.value

        XCTAssertEqual(core.state.pendingText, "queued")
        XCTAssertTrue(core.state.isSending)

        core.deactivate()
        XCTAssertTrue(transport.respondJSON(
            at: 1,
            status: 202,
            Fixtures.codingTurnStartedJSON
        ))
        await sendTask.value
        XCTAssertEqual(core.state.pendingText, "queued")
        XCTAssertFalse(core.state.isSending)

        let clearWake = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(
            at: 3,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                messages: [CodingChatTestFixtures.userMessage("queued")]
            )
        ))
        await clearWake.value
        XCTAssertNil(core.state.pendingText)
        XCTAssertNil(core.state.liveTurn)

        let resendTask = Task { @MainActor in await core.send("queued") }
        _ = await transport.waitForRequestCount(5)
        XCTAssertTrue(core.state.isSending)

        let resendWake = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(6)
        XCTAssertTrue(transport.respondJSON(
            at: 5,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                messages: [
                    CodingChatTestFixtures.userMessage("queued"),
                    CodingChatTestFixtures.userMessage("queued"),
                ]
            )
        ))
        await resendWake.value

        XCTAssertNil(core.state.pendingText)
        XCTAssertTrue(core.state.isSending)

        core.deactivate()
        XCTAssertTrue(transport.respondJSON(
            at: 4,
            status: 202,
            Fixtures.codingTurnStartedJSON
        ))
        await resendTask.value
        XCTAssertNil(core.state.pendingText)

        let activeTransport = ControlledTransport()
        let activeCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: activeTransport)
        )
        let activeActivate = Task { @MainActor in await activeCore.activate() }
        _ = await activeTransport.waitForRequestCount(1)
        XCTAssertTrue(activeTransport.respondJSON(at: 0, CodingChatTestFixtures.viewJSON()))
        await activeActivate.value

        let activeSend = Task { @MainActor in await activeCore.send("queued") }
        _ = await activeTransport.waitForRequestCount(2)
        activeCore.deactivate()
        XCTAssertTrue(activeTransport.respondJSON(
            at: 1,
            status: 202,
            Fixtures.codingTurnStartedJSON
        ))
        await activeSend.value
        XCTAssertEqual(activeCore.state.pendingText, "queued")
        XCTAssertFalse(activeCore.state.isSending)

        let activeWake = Task { @MainActor in await activeCore.wake() }
        _ = await activeTransport.waitForRequestCount(3)
        XCTAssertTrue(activeTransport.respondJSON(
            at: 2,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: []
            )
        ))
        await activeWake.value
        _ = await activeTransport.waitForRequestCount(4)
        XCTAssertEqual(activeCore.state.pendingText, "queued")

        XCTAssertTrue(activeTransport.respondJSON(
            at: 3,
            CodingChatTestFixtures.streamBody([
                "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
            ])
        ))
        _ = await activeTransport.waitForRequestCount(5)
        XCTAssertTrue(activeTransport.respondJSON(
            at: 4,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [CodingChatTestFixtures.userMessage("queued")]
            )
        ))
        await waitUntil {
            activeCore.state.liveTurn == nil && activeCore.state.pendingText == nil
        }
        XCTAssertNil(activeCore.state.pendingText)
        XCTAssertEqual(activeCore.state.messages.count, 1)
    }

    @MainActor
    func testPendingMessageMatchesStoredRowIgnoringSurroundingWhitespace() async throws {
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )

        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON()
        ))
        await activateTask.value

        let sendTask = Task { @MainActor in await core.send("fix it \n") }
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(core.state.isSending)

        let wakeTask = Task { @MainActor in await core.wake() }
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                messages: [CodingChatTestFixtures.userMessage("fix it")]
            )
        ))
        await wakeTask.value

        XCTAssertNil(core.state.pendingText)
        XCTAssertTrue(core.state.isSending)

        core.deactivate()
        XCTAssertTrue(transport.respondJSON(
            at: 1,
            status: 202,
            Fixtures.codingTurnStartedJSON
        ))
        await sendTask.value
        XCTAssertNil(core.state.pendingText)
        XCTAssertFalse(core.state.isSending)
    }

    @MainActor
    func testBuildDisallowedChatForcesPlanAndBuildAllowedKeepsChosenMode() async throws {
        let disallowed = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: StubTransport(responses: [
                .success(jsonResponse(
                    200,
                    CodingChatTestFixtures.viewJSON(mode: "build", buildAllowed: false)
                )),
            ]))
        )
        await disallowed.activate()
        XCTAssertEqual(disallowed.state.turnOptions.mode, .plan)

        disallowed.selectMode(.build)
        XCTAssertEqual(disallowed.state.turnOptions.mode, .plan)
        disallowed.selectMode(.plan)
        XCTAssertEqual(disallowed.state.turnOptions.mode, .plan)

        let allowed = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: StubTransport(responses: [
                .success(jsonResponse(
                    200,
                    CodingChatTestFixtures.viewJSON(mode: "build", buildAllowed: true)
                )),
                .success(jsonResponse(
                    200,
                    CodingChatTestFixtures.viewJSON(mode: "build", buildAllowed: false)
                )),
            ]))
        )
        await allowed.activate()
        XCTAssertEqual(allowed.state.turnOptions.mode, .build)

        allowed.selectMode(.plan)
        XCTAssertEqual(allowed.state.turnOptions.mode, .plan)
        allowed.selectMode(.build)
        XCTAssertEqual(allowed.state.turnOptions.mode, .build)

        await allowed.load()
        XCTAssertEqual(allowed.state.turnOptions.mode, .plan)
        allowed.selectMode(.build)
        XCTAssertEqual(allowed.state.turnOptions.mode, .plan)
    }

    @MainActor
    func testSendWhileTurnRunsQueuesOrFollowsStartedAnswer() async throws {
        let doneStream = CodingChatTestFixtures.streamBody([
            "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
        ])

        // A queued answer stores the queue, keeps the followed turn and leaves no pending bubble.
        let queuedTransport = ControlledTransport()
        let queuedCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: queuedTransport)
        )
        let queuedActivate = Task { @MainActor in await queuedCore.activate() }
        _ = await queuedTransport.waitForRequestCount(1)
        XCTAssertTrue(queuedTransport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await queuedActivate.value
        _ = await queuedTransport.waitForRequestCount(2)
        XCTAssertNotNil(queuedCore.state.liveTurn)

        queuedCore.setComposerText("next")
        let queuedSend = Task { @MainActor in await queuedCore.send() }
        _ = await queuedTransport.waitForRequestCount(3)
        XCTAssertEqual(queuedTransport.requests[2].httpMethod, "POST")
        XCTAssertEqual(
            queuedTransport.requests[2].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/turns"
        )
        let queuedBody = try bodyObject(of: queuedTransport.requests[2])
        XCTAssertEqual(queuedBody["message"] as? String, "next")
        XCTAssertNil(queuedBody["mode"])
        XCTAssertEqual(queuedBody["model"] as? String, "m-claude")
        XCTAssertEqual(queuedBody["effort"] as? String, "medium")
        XCTAssertTrue(queuedTransport.respondJSON(
            at: 2,
            status: 202,
            CodingChatTestFixtures.queuedTurnJSON([("q1", "next"), ("q2", "later")])
        ))
        await queuedSend.value

        XCTAssertEqual(queuedCore.state.queuedMessages.map(\.id), ["q1", "q2"])
        XCTAssertEqual(queuedCore.state.queuedMessages.map(\.text), ["next", "later"])
        XCTAssertEqual(queuedCore.state.composerText, "")
        XCTAssertNil(queuedCore.state.pendingText)
        XCTAssertFalse(queuedCore.state.isSending)
        XCTAssertEqual(queuedCore.state.liveTurn?.isEnded, false)
        queuedCore.deactivate()
        _ = queuedTransport.respond(at: 1, with: jsonResponse(200, doneStream))
        for _ in 0..<10 {
            await Task.yield()
        }

        // A started answer to a queuing send follows the new stream like an idle send.
        let startedTransport = ControlledTransport()
        let startedCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: startedTransport)
        )
        let startedActivate = Task { @MainActor in await startedCore.activate() }
        _ = await startedTransport.waitForRequestCount(1)
        XCTAssertTrue(startedTransport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await startedActivate.value
        _ = await startedTransport.waitForRequestCount(2)

        let startedSend = Task { @MainActor in await startedCore.send("next") }
        _ = await startedTransport.waitForRequestCount(3)
        let startedBody = try bodyObject(of: startedTransport.requests[2])
        XCTAssertEqual(startedBody["message"] as? String, "next")
        XCTAssertNil(startedBody["mode"])
        XCTAssertTrue(startedTransport.respondJSON(
            at: 2,
            status: 202,
            CodingChatTestFixtures.turnStartedJSON()
        ))
        await startedSend.value
        _ = await startedTransport.waitForRequestCount(4)
        XCTAssertEqual(
            startedTransport.requests[3].url?.absoluteString,
            "https://conductor.example.test\(CodingChatTestFixtures.streamPath)"
        )
        XCTAssertNotNil(startedCore.state.liveTurn)
        XCTAssertEqual(startedCore.state.pendingText, "next")
        XCTAssertFalse(startedCore.state.isSending)
        startedCore.deactivate()
        _ = startedTransport.respond(at: 3, with: jsonResponse(200, doneStream))
        _ = startedTransport.respond(at: 1, with: jsonResponse(200, doneStream))
        for _ in 0..<10 {
            await Task.yield()
        }
    }

    @MainActor
    func testQueuedAnswerToIdleLookingSendResyncsAndFailedQueuedSendKeepsPending() async throws {
        let doneStream = CodingChatTestFixtures.streamBody([
            "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
        ])

        // The chat looked idle, but the server queued the send: drop the pending bubble and follow.
        let (idleCore, idleTransport) = try makeCore([
            .success(jsonResponse(200, CodingChatTestFixtures.viewJSON(status: "idle"))),
            .success(jsonResponse(202, CodingChatTestFixtures.queuedTurnJSON([("q1", "hi")]))),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(status: "running", activeTurn: true)
            )),
            .success(jsonResponse(200, doneStream)),
            .success(jsonResponse(200, CodingChatTestFixtures.viewJSON(status: "idle"))),
        ])
        await idleCore.activate()
        await idleCore.send("hi")
        XCTAssertNil(idleCore.state.pendingText)
        XCTAssertFalse(idleCore.state.isSending)
        XCTAssertEqual(idleTransport.requests[2].httpMethod, "GET")
        await waitUntil { idleTransport.requests.count >= 4 }
        XCTAssertEqual(
            idleTransport.requests[3].url?.absoluteString,
            "https://conductor.example.test\(CodingChatTestFixtures.streamPath)"
        )
        idleCore.deactivate()

        // A queued send that fails keeps the running turn's pending text and returns its own text.
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )
        let activate = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(at: 0, CodingChatTestFixtures.viewJSON(status: "idle")))
        await activate.value
        let first = Task { @MainActor in await core.send("first") }
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(transport.respondJSON(at: 1, status: 202, CodingChatTestFixtures.turnStartedJSON()))
        await first.value
        _ = await transport.waitForRequestCount(3)
        XCTAssertEqual(core.state.pendingText, "first")

        let second = Task { @MainActor in await core.send("second") }
        _ = await transport.waitForRequestCount(4)
        _ = transport.respond(
            at: 3,
            with: CodingChatTestFixtures.serverError(500, code: "boom", message: "down")
        )
        await second.value
        XCTAssertEqual(core.state.pendingText, "first")
        XCTAssertEqual(core.state.composerText, "second")
        XCTAssertNotNil(core.state.error)
        core.deactivate()
        _ = transport.respond(at: 2, with: jsonResponse(200, doneStream))
        for _ in 0..<10 {
            await Task.yield()
        }
    }

    @MainActor
    func testQueuingSendAnsweredStartedAfterReloadDoesNotDuplicatePendingBubble() async throws {
        let doneStream = CodingChatTestFixtures.streamBody([
            "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
        ])
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )
        let activate = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await activate.value
        _ = await transport.waitForRequestCount(2)

        let send = Task { @MainActor in await core.send("next") }
        _ = await transport.waitForRequestCount(3)
        // The old turn ends and its reload already holds the message the server started a turn from.
        _ = transport.respond(at: 1, with: jsonResponse(200, doneStream))
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(
            at: 3,
            CodingChatTestFixtures.viewJSON(
                status: "running",
                activeTurn: true,
                messages: [
                    CodingChatTestFixtures.userMessage("hello"),
                    CodingChatTestFixtures.userMessage("next"),
                ]
            )
        ))
        await waitUntil { core.state.messages.count == 2 }
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            status: 202,
            CodingChatTestFixtures.turnStartedJSON()
        ))
        await send.value
        XCTAssertNil(core.state.pendingText)
        XCTAssertFalse(core.state.isSending)
        core.deactivate()
        for _ in 0..<10 {
            await Task.yield()
        }
    }

    @MainActor
    func testRemoveQueuedDeletesRereadsOn404AndSetsErrorOnFailure() async throws {
        let queuedJSON = CodingChatTestFixtures.queuedMessagesJSON([("q1", "first"), ("q2", "second")])
        let viewWithQueue = CodingChatTestFixtures.viewJSON(queuedMessagesJSON: queuedJSON)

        let successTransport = StubTransport(httpResponses: [
            jsonResponse(200, viewWithQueue),
            HTTPResponse(statusCode: 204, body: Data()),
        ])
        let successCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: successTransport)
        )
        await successCore.activate()
        XCTAssertEqual(successCore.state.queuedMessages.map(\.id), ["q1", "q2"])

        await successCore.removeQueued(id: "q1")
        XCTAssertEqual(successCore.state.queuedMessages.map(\.id), ["q2"])
        XCTAssertTrue(successCore.state.removingQueuedIds.isEmpty)
        XCTAssertNil(successCore.state.error)
        XCTAssertEqual(successTransport.requests.count, 2)
        XCTAssertEqual(successTransport.requests[1].httpMethod, "DELETE")
        XCTAssertEqual(
            successTransport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/queue/q1"
        )

        let notFoundTransport = StubTransport(httpResponses: [
            jsonResponse(200, viewWithQueue),
            CodingChatTestFixtures.serverError(404, code: "queued_message_not_found", message: "gone"),
            jsonResponse(200, "{\"queued_messages\": []}"),
        ])
        let notFoundCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: notFoundTransport)
        )
        await notFoundCore.activate()
        await notFoundCore.removeQueued(id: "q1")
        XCTAssertTrue(notFoundCore.state.queuedMessages.isEmpty)
        XCTAssertTrue(notFoundCore.state.removingQueuedIds.isEmpty)
        XCTAssertNil(notFoundCore.state.error)
        XCTAssertEqual(notFoundTransport.requests.count, 3)
        XCTAssertEqual(notFoundTransport.requests[2].httpMethod, "GET")
        XCTAssertEqual(
            notFoundTransport.requests[2].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/queue"
        )

        let failureTransport = StubTransport(httpResponses: [
            jsonResponse(200, viewWithQueue),
            CodingChatTestFixtures.serverError(500, code: "boom", message: "bad"),
        ])
        let failureCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: failureTransport)
        )
        await failureCore.activate()
        await failureCore.removeQueued(id: "q1")
        XCTAssertEqual(failureCore.state.queuedMessages.map(\.id), ["q1", "q2"])
        XCTAssertTrue(failureCore.state.removingQueuedIds.isEmpty)
        XCTAssertEqual(failureCore.state.error, "Server error 500: bad.")
    }

    @MainActor
    func testEditQueuedDeletesThenPutsTextAboveDraftAndKeepsTextTypedMeanwhile() async throws {
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )
        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            CodingChatTestFixtures.viewJSON(queuedMessagesJSON: CodingChatTestFixtures.queuedMessagesJSON([("q1", "fix tests")]))
        ))
        await activateTask.value

        core.setComposerText("draft")
        let editTask = Task { @MainActor in await core.editQueued(id: "q1") }
        _ = await transport.waitForRequestCount(2)
        XCTAssertEqual(transport.requests[1].httpMethod, "DELETE")
        let doubleTap = await core.editQueued(id: "q1")
        XCTAssertFalse(doubleTap)
        core.setComposerText("draft typed later")
        XCTAssertTrue(transport.respond(at: 1, with: HTTPResponse(statusCode: 204, body: Data())))
        let edited = await editTask.value

        XCTAssertTrue(edited)
        XCTAssertTrue(core.state.queuedMessages.isEmpty)
        XCTAssertTrue(core.state.removingQueuedIds.isEmpty)
        XCTAssertEqual(core.state.composerText, "fix tests\ndraft typed later")
        XCTAssertEqual(transport.requests.count, 2)
    }

    @MainActor
    func testEditQueuedRereadsOn404AddsNothingAndSetsErrorWhenRereadFails() async throws {
        let viewWithQueue = CodingChatTestFixtures.viewJSON(
            queuedMessagesJSON: CodingChatTestFixtures.queuedMessagesJSON([("q1", "first")])
        )
        let notFoundTransport = StubTransport(httpResponses: [
            jsonResponse(200, viewWithQueue),
            CodingChatTestFixtures.serverError(404, code: "queued_message_not_found", message: "gone"),
            jsonResponse(200, "{\"queued_messages\": []}"),
        ])
        let notFoundCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: notFoundTransport)
        )
        await notFoundCore.activate()
        notFoundCore.setComposerText("draft")
        let removed = await notFoundCore.editQueued(id: "q1")
        XCTAssertFalse(removed)
        XCTAssertTrue(notFoundCore.state.queuedMessages.isEmpty)
        XCTAssertEqual(notFoundCore.state.composerText, "draft")
        XCTAssertNil(notFoundCore.state.error)
        XCTAssertEqual(notFoundTransport.requests.last?.httpMethod, "GET")

        let failedRereadTransport = StubTransport(httpResponses: [
            jsonResponse(200, viewWithQueue),
            CodingChatTestFixtures.serverError(404, code: "queued_message_not_found", message: "gone"),
            CodingChatTestFixtures.serverError(500, code: "boom", message: "bad"),
        ])
        let failedRereadCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: failedRereadTransport)
        )
        await failedRereadCore.activate()
        let failedRereadResult = await failedRereadCore.editQueued(id: "q1")
        XCTAssertFalse(failedRereadResult)
        XCTAssertNotNil(failedRereadCore.state.error)

        let failureTransport = StubTransport(httpResponses: [
            jsonResponse(200, viewWithQueue),
            CodingChatTestFixtures.serverError(500, code: "boom", message: "bad"),
        ])
        let failureCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: failureTransport)
        )
        await failureCore.activate()
        failureCore.setComposerText("draft")
        let failed = await failureCore.editQueued(id: "q1")
        XCTAssertFalse(failed)
        XCTAssertEqual(failureCore.state.queuedMessages.map(\.id), ["q1"])
        XCTAssertEqual(failureCore.state.composerText, "draft")
        XCTAssertEqual(failureCore.state.error, "Server error 500: bad.")

        // A follow-up POST lands while the 404 re-read is in flight: it survives, the stale row goes.
        let inFlightTransport = ControlledTransport()
        let inFlightCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: inFlightTransport)
        )
        // A running turn makes the follow-up queue through send(), like the queued-send tests above.
        let runningWithQueue = CodingChatTestFixtures.viewJSON(
            status: "running",
            activeTurn: true,
            queuedMessagesJSON: CodingChatTestFixtures.queuedMessagesJSON([("q1", "first")])
        )
        let inFlightActivate = Task { @MainActor in await inFlightCore.activate() }
        _ = await inFlightTransport.waitForRequestCount(1)
        XCTAssertTrue(inFlightTransport.respondJSON(at: 0, runningWithQueue))
        await inFlightActivate.value
        // The running turn opens its follow stream (request 1); wait for it so the indices below are fixed.
        _ = await inFlightTransport.waitForRequestCount(2)
        let inFlightEdit = Task { @MainActor in await inFlightCore.editQueued(id: "q1") }
        _ = await inFlightTransport.waitForRequestCount(3)
        XCTAssertTrue(inFlightTransport.respondJSON(
            at: 2,
            status: 404,
            "{\"detail\": {\"code\": \"queued_message_not_found\", \"message\": \"gone\"}}"
        ))
        // The queue re-read (request 3) is now pending.
        _ = await inFlightTransport.waitForRequestCount(4)
        inFlightCore.setComposerText("later")
        let inFlightSend = Task { @MainActor in await inFlightCore.send() }
        _ = await inFlightTransport.waitForRequestCount(5)
        XCTAssertEqual(inFlightTransport.requests[4].httpMethod, "POST")
        XCTAssertTrue(inFlightTransport.respondJSON(
            at: 4,
            status: 202,
            CodingChatTestFixtures.queuedTurnJSON([("q2", "later")])
        ))
        await inFlightSend.value
        XCTAssertTrue(inFlightTransport.respondJSON(at: 3, "{\"queued_messages\": []}"))
        let inFlightResult = await inFlightEdit.value
        XCTAssertFalse(inFlightResult)
        XCTAssertEqual(inFlightCore.state.queuedMessages.map(\.id), ["q2"])
        XCTAssertEqual(inFlightCore.state.composerText, "")
    }

    @MainActor
    func testStopMergesTakenQueueIntoComposer() async throws {
        let queuedEntries = [("q1", "a"), ("q2", "b")]
        let queuedJSON = CodingChatTestFixtures.queuedMessagesJSON(queuedEntries)
        let stopBody = """
        {"stopped": true, "queued_messages": \(queuedJSON)}
        """
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1", queuedMessagesJSON: queuedJSON)),
            jsonResponse(200, stopBody),
            jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1")),
            jsonResponse(200, stopBody),
            jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1")),
        ])
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport)
        )
        await core.activate()

        core.setComposerText("draft")
        await core.stop()
        XCTAssertEqual(core.state.composerText, "a\nb\ndraft")
        XCTAssertTrue(core.state.queuedMessages.isEmpty)

        core.setComposerText("")
        await core.stop()
        XCTAssertEqual(core.state.composerText, "a\nb")
        XCTAssertEqual(transport.requests.count, 5)
        XCTAssertEqual(transport.requests[1].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/stop"
        )
    }

    @MainActor
    func testReloadAfterTurnEndClearsQueueAndFollowsFlushTurn() async throws {
        let flushPath = "/api/v1/coding-chats/c1/chat-turns/chats/c1/turns/t2/stream"
        let doneStream = CodingChatTestFixtures.streamBody([
            "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
        ])
        let transport = StubTransport(httpResponses: [
            jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "running",
                    activeTurn: true,
                    queuedMessagesJSON: CodingChatTestFixtures.queuedMessagesJSON([("q1", "queued")])
                )
            ),
            jsonResponse(200, doneStream),
            jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "running",
                    activeTurn: true,
                    activeStreamPath: flushPath
                )
            ),
            jsonResponse(200, doneStream),
            jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    status: "idle",
                    sessionId: "s1",
                    messages: [
                        CodingChatTestFixtures.userMessage("hello"),
                        CodingChatTestFixtures.assistantMessage("done"),
                    ]
                )
            ),
        ])
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport),
            retryDelay: 0,
            sleep: { _ in await Task.yield() }
        )
        await core.activate()
        await waitUntil {
            transport.requests.count >= 5
                && core.state.liveTurn == nil
                && core.state.messages.count == 2
        }
        XCTAssertTrue(core.state.queuedMessages.isEmpty)
        XCTAssertEqual(
            transport.requests[3].url?.absoluteString,
            "https://conductor.example.test\(flushPath)"
        )
    }

    @MainActor
    func testCompactFollowsStartedTurnHandlesConflictAndErrors() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let doneStream = CodingChatTestFixtures.streamBody([
            "{\"type\":\"done\",\"sessionId\":\"s1\",\"result\":\"\",\"isError\":false}",
        ])
        let transport = ControlledTransport()
        let core = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: transport),
            now: { fixedNow },
            sleep: { _ in await Task.yield() }
        )
        let activateTask = Task { @MainActor in await core.activate() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(at: 0, CodingChatTestFixtures.viewJSON(sessionId: "s1")))
        await activateTask.value
        XCTAssertTrue(core.state.canCompact)

        let compactTask = Task { @MainActor in await core.compact() }
        _ = await transport.waitForRequestCount(2)
        XCTAssertEqual(transport.requests[1].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/compact"
        )
        XCTAssertNil(transport.requests[1].httpBody)
        XCTAssertTrue(transport.respondJSON(
            at: 1,
            status: 202,
            CodingChatTestFixtures.turnStartedJSON()
        ))
        await compactTask.value

        XCTAssertNotNil(core.state.liveTurn)
        XCTAssertEqual(core.state.turnStartedAt, fixedNow)
        XCTAssertFalse(core.state.isCompacting)
        XCTAssertNil(core.state.error)
        _ = await transport.waitForRequestCount(3)
        XCTAssertEqual(
            transport.requests[2].url?.absoluteString,
            "https://conductor.example.test\(CodingChatTestFixtures.streamPath)"
        )
        XCTAssertTrue(transport.respondJSON(at: 2, doneStream))
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.respondJSON(
            at: 3,
            CodingChatTestFixtures.viewJSON(
                status: "idle",
                sessionId: "s1",
                messages: [CodingChatTestFixtures.userMessage("hello")]
            )
        ))
        await waitUntil { core.state.liveTurn == nil }
        XCTAssertEqual(core.state.messages.count, 1)

        let (conflictCore, conflictTransport) = try makeCore([
            .success(jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1"))),
            .success(CodingChatTestFixtures.serverError(409, code: "turn_in_progress", message: "busy")),
            .success(jsonResponse(
                200,
                CodingChatTestFixtures.viewJSON(
                    sessionId: "s1",
                    messages: [CodingChatTestFixtures.userMessage("hello")]
                )
            )),
        ])
        await conflictCore.activate()
        await conflictCore.compact()
        XCTAssertNil(conflictCore.state.error)
        XCTAssertFalse(conflictCore.state.isCompacting)
        XCTAssertEqual(conflictCore.state.messages.count, 1)
        XCTAssertEqual(conflictTransport.requests.count, 3)
        XCTAssertEqual(
            conflictTransport.requests[2].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1"
        )

        let (errorCore, errorTransport) = try makeCore([
            .success(jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1"))),
            .success(CodingChatTestFixtures.serverError(500, code: "boom", message: "bad")),
        ])
        await errorCore.activate()
        await errorCore.compact()
        XCTAssertEqual(errorCore.state.error, "Server error 500: bad.")
        XCTAssertFalse(errorCore.state.isCompacting)
        XCTAssertEqual(errorTransport.requests.count, 2)
    }

    @MainActor
    func testCanCompactRequiresOpenChatSessionIdAndIdleTurn() async throws {
        let idleCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: StubTransport(httpResponses: [
                jsonResponse(200, CodingChatTestFixtures.viewJSON(sessionId: "s1")),
            ]))
        )
        await idleCore.activate()
        XCTAssertTrue(idleCore.state.canCompact)

        let closedCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: StubTransport(httpResponses: [
                jsonResponse(200, CodingChatTestFixtures.viewJSON(status: "closed", sessionId: "s1")),
            ]))
        )
        await closedCore.activate()
        XCTAssertFalse(closedCore.state.canCompact)

        let noSessionCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: StubTransport(httpResponses: [
                jsonResponse(200, CodingChatTestFixtures.viewJSON()),
            ]))
        )
        await noSessionCore.activate()
        XCTAssertFalse(noSessionCore.state.canCompact)

        let runningCore = CodingChatThreadCore(
            chatId: CodingChatTestFixtures.chatID,
            client: try testClient(transport: StubTransport(httpResponses: [
                jsonResponse(
                    200,
                    CodingChatTestFixtures.viewJSON(
                        status: "running",
                        sessionId: "s1",
                        activeTurn: true
                    )
                ),
            ])),
            retryDelay: 0,
            sleep: { _ in await Task.yield() }
        )
        await runningCore.activate()
        XCTAssertFalse(runningCore.state.canCompact)
        runningCore.deactivate()
        for _ in 0..<5 {
            await Task.yield()
        }
    }
}
