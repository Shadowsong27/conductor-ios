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
        messages: [String] = [],
        optionsJSON: String? = nil,
        errorJSON: String? = nil
    ) -> String {
        let turn: String
        if activeTurn {
            turn = """
            {"turn_id": "t1", "state": "running", "started_at": "2026-12-26T03:04:00+00:00", "stream": "\(streamPath)"}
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
        if let errorJSON {
            parts.append("\"error\": \(errorJSON)")
        }
        return "{\(parts.joined(separator: ",\n"))}"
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
            client: try testClient(transport: runningTransport)
        )
        await runningCore.activate()
        await runningCore.send("hello")
        XCTAssertEqual(runningTransport.requests.count, 1)
        runningCore.deactivate()
        for _ in 0..<5 {
            await Task.yield()
        }
        XCTAssertEqual(runningTransport.requests.count, 1)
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
        XCTAssertFalse(sendCore.canSend)

        let sendWake = Task { @MainActor in await sendCore.wake() }
        _ = await sendTransport.waitForRequestCount(3)
        XCTAssertTrue(sendCore.state.hasTurnRunning)
        XCTAssertFalse(sendCore.canSend)
        XCTAssertTrue(sendTransport.respondJSON(
            at: 2,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await sendWake.value
        XCTAssertTrue(sendCore.state.hasTurnRunning)
        XCTAssertFalse(sendCore.canSend)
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
        XCTAssertFalse(core.canSend)
        XCTAssertEqual(core.state.pendingText, "hello")
        XCTAssertEqual(core.state.error, "Server error 500: bad.")
        XCTAssertEqual(transport.requests.count, 3)

        let blockedSend = Task { @MainActor in await core.send("next") }
        for _ in 0..<20 {
            await Task.yield()
        }
        XCTAssertEqual(transport.requests.count, 3)
        // On a regression the blocked send would post; answer it so the task can finish.
        if transport.requests.count > 3 {
            _ = transport.respondJSON(
                at: 3,
                status: 500,
                "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
            )
        }
        await blockedSend.value
    }

    @MainActor
    func testSecondWakeAfterFailedWakeFollowsActiveTurnOrClearsForIdleView() async throws {
        // (a) Still active: refollow the stream, keep the pending text, keep Send blocked.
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
        XCTAssertFalse(activeCore.canSend)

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
}
