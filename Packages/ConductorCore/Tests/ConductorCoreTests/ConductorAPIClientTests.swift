import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class ConductorAPIClientTests: XCTestCase {
    private func makeClient(
        token: String = "test-token-123",
        transport: StubTransport
    ) throws -> ConductorAPIClient {
        ConductorAPIClient(
            baseURL: try ServerURL("https://conductor.example.test"),
            token: token,
            transport: transport
        )
    }

    func testEachEndpointSendsDocumentedRequestAndDecodesAnswer() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": true, \"authenticated\": true}"),
            jsonResponse(200, Fixtures.mobileSummaryJSON),
            jsonResponse(200, Fixtures.terminalListJSON),
            jsonResponse(200, Fixtures.externalListJSON),
            jsonResponse(201, Fixtures.terminalRecordJSON),
            jsonResponse(200, "{\"stopped\": true}"),
            jsonResponse(200, "{\"sent\": true, \"kind\": \"test\"}"),
            jsonResponse(200, Fixtures.runsDocumentJSON),
            jsonResponse(200, Fixtures.daemonStateJSON),
            jsonResponse(200, Fixtures.trackerProjectsJSON),
            jsonResponse(200, Fixtures.trackerReposJSON),
            jsonResponse(200, Fixtures.trackerItemsJSON),
            jsonResponse(200, Fixtures.stopRunResultJSON),
            jsonResponse(202, Fixtures.runHandOverResultJSON),
        ])
        let client = try makeClient(transport: transport)

        let auth = try await client.authStatus()
        XCTAssertEqual(auth, AuthStatus(authRequired: true, authenticated: true))

        let summary = try await client.mobileSummary()
        XCTAssertEqual(summary.counts.terminalsRunning, 4)
        XCTAssertEqual(summary.server.chatEngineName, "test-engine")

        let terminals = try await client.terminals()
        XCTAssertEqual(terminals.count, 1)
        XCTAssertEqual(terminals.first?.id, "a1b2c3d4")

        let external = try await client.externalTerminals()
        XCTAssertEqual(external.count, 1)
        XCTAssertEqual(external.first?.name, "fixture-external")

        let request = TerminalCreateRequest(preset: .claude, cwd: "/srv/fixture/project")
        let created = try await client.createTerminal(request)
        XCTAssertEqual(created.tmuxSession, "conductor-a1b2c3d4")
        XCTAssertEqual(created.agentState, .working)

        let stopped = try await client.stopTerminal(id: "a1b2c3d4")
        XCTAssertTrue(stopped)

        let notification = try await client.sendTestNotification()
        XCTAssertEqual(notification, NotificationTestResult(sent: true, kind: "test"))

        let runsDocument = try await client.runs(window: .day, limit: 100)
        XCTAssertEqual(runsDocument.runs.count, 2)
        XCTAssertEqual(runsDocument.runs.first?.issueIdentifier, "HARN-1")

        let daemonState = try await client.daemonState()
        XCTAssertTrue(daemonState.paused)
        XCTAssertEqual(daemonState.serviceHealth.count, 5)

        let projects = try await client.projects()
        XCTAssertEqual(projects.count, 2)
        XCTAssertEqual(projects.first?.id, "proj-1")

        let repos = try await client.repos()
        XCTAssertEqual(repos.count, 2)
        XCTAssertEqual(repos.map(\.id), ["repo-z", "repo-a"])
        XCTAssertEqual(repos.map(\.name), ["zebra", "alpha"])

        let projectID = "11111111-2222-3333-4444-555555555555"
        let epics = try await client.projectEpics(projectID: projectID)
        XCTAssertEqual(epics.total, 4)
        XCTAssertEqual(epics.items.first?.key, "FIX-1")

        let stopResult = try await client.stopRun(identifier: "HARN-1")
        XCTAssertEqual(stopResult, RunStopResult(stopped: true, escalated: false))

        let handOverResult = try await client.handOverRun(identifier: "HARN-1")
        XCTAssertEqual(handOverResult, RunHandOverResult(handedOver: true))

        let requests = transport.requests
        XCTAssertEqual(requests.count, 14)
        let expected: [(String, String)] = [
            ("GET", "/api/v1/auth/status"),
            ("GET", "/api/v1/mobile/summary"),
            ("GET", "/api/v1/terminals"),
            ("GET", "/api/v1/terminals/external"),
            ("POST", "/api/v1/terminals"),
            ("DELETE", "/api/v1/terminals/a1b2c3d4"),
            ("POST", "/api/v1/notifications/test"),
            ("GET", "/api/v1/runs?status=all&window=24h&limit=100"),
            ("GET", "/api/v1/state"),
            ("GET", "/api/tracker/v1/projects"),
            ("GET", "/api/tracker/v1/repos"),
            (
                "GET",
                "/api/tracker/v1/projects/11111111-2222-3333-4444-555555555555/items?level=epic&limit=200&include_goal=false"
            ),
            ("POST", "/api/v1/runs/HARN-1/stop"),
            ("POST", "/api/v1/runs/HARN-1/hand-over"),
        ]
        for (index, pair) in expected.enumerated() {
            let recorded = requests[index]
            XCTAssertEqual(recorded.httpMethod, pair.0)
            XCTAssertEqual(
                recorded.url?.absoluteString,
                "https://conductor.example.test\(pair.1)"
            )
            XCTAssertEqual(recorded.value(forHTTPHeaderField: "Authorization"), "Bearer test-token-123")
            XCTAssertEqual(recorded.value(forHTTPHeaderField: "X-Actor-Kind"), "human")
            XCTAssertEqual(recorded.value(forHTTPHeaderField: "X-Actor-Id"), "ios-operator")
        }
        let createRequest = requests[4]
        XCTAssertEqual(createRequest.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let body = try XCTUnwrap(createRequest.httpBody)
        let bodyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(bodyObject["preset"] as? String, "claude")
        XCTAssertEqual(bodyObject["cwd"] as? String, "/srv/fixture/project")

        let handOverRequest = requests[13]
        XCTAssertEqual(handOverRequest.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let handOverBody = try XCTUnwrap(handOverRequest.httpBody)
        let handOverObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: handOverBody) as? [String: Any]
        )
        XCTAssertEqual(Set(handOverObject.keys), ["target_host", "reason"])
        XCTAssertTrue(handOverObject["target_host"] is NSNull)
        XCTAssertTrue(handOverObject["reason"] is NSNull)
    }

    func testEmptyTokenOmitsAuthorizationHeader() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": false, \"authenticated\": true}")
        ])
        let client = try makeClient(token: "", transport: transport)
        _ = try await client.authStatus()

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Actor-Kind"), "human")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Actor-Id"), "ios-operator")
    }

    func testStopTerminalEncodesIDAsSinglePathSegment() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"stopped\": true}"),
            jsonResponse(200, Fixtures.stopRunResultJSON),
            jsonResponse(202, Fixtures.runHandOverResultJSON),
        ])
        let client = try makeClient(transport: transport)
        _ = try await client.stopTerminal(id: "a/b c")
        _ = try await client.stopRun(identifier: "HARN 1/x")
        _ = try await client.handOverRun(identifier: "HARN 1/x")

        let requests = transport.requests
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(
            requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/terminals/a%2Fb%20c"
        )
        XCTAssertEqual(
            requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/runs/HARN%201%2Fx/stop"
        )
        XCTAssertEqual(
            requests[2].url?.absoluteString,
            "https://conductor.example.test/api/v1/runs/HARN%201%2Fx/hand-over"
        )
    }

    func testAnswerDecisionSendsHumanPostAndDecodesErrors() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{}"),
            jsonResponse(200, "{}"),
            jsonResponse(409, "{\"detail\": {\"code\": \"option_required\", \"message\": \"m\"}}"),
        ])
        let client = try makeClient(transport: transport)

        try await client.answerDecision(id: "a/b", text: "Approve", optionId: "approve")
        try await client.answerDecision(id: "d2", text: "Deny", optionId: nil)

        let first = transport.requests[0]
        XCTAssertEqual(first.httpMethod, "POST")
        XCTAssertEqual(
            first.url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/desk/decisions/a%2Fb/answer"
        )
        XCTAssertEqual(first.value(forHTTPHeaderField: "X-Actor-Kind"), "human")
        XCTAssertEqual(first.value(forHTTPHeaderField: "Content-Type"), "application/json")
        let firstBody = try XCTUnwrap(first.httpBody)
        let firstObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: firstBody) as? [String: Any]
        )
        XCTAssertEqual(firstObject["text"] as? String, "Approve")
        XCTAssertEqual(firstObject["option_id"] as? String, "approve")

        let second = transport.requests[1]
        let secondBody = try XCTUnwrap(second.httpBody)
        let secondObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: secondBody) as? [String: Any]
        )
        XCTAssertEqual(secondObject["text"] as? String, "Deny")
        XCTAssertTrue(secondObject.keys.contains("option_id"))
        XCTAssertTrue(secondObject["option_id"] is NSNull)

        do {
            try await client.answerDecision(id: "d3", text: "x", optionId: "o1")
            XCTFail("expected server error")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(
                error,
                .server(status: 409, code: "option_required", message: "m")
            )
        }
    }

    func testSendConductorMessageStreamsStartedAndQueues() async throws {
        let sendId = try XCTUnwrap(UUID(uuidString: "11111111-1111-1111-1111-111111111111"))
        let queuedJSON = """
        {
          "queued_message": {
            "id": "q1",
            "text": "hi",
            "created_at": "2026-10-28T13:45:00Z"
          },
          "queued_messages": [
            {
              "id": "q1",
              "text": "hi",
              "created_at": "2026-10-28T13:45:00Z"
            }
          ]
        }
        """
        let transport = StubTransport(httpResponses: [
            HTTPResponse(statusCode: 200, body: Data()),
            jsonResponse(202, queuedJSON),
        ])
        let client = try makeClient(transport: transport)

        let started = try await client.sendConductorMessage(
            sessionId: "s/1",
            message: "hi",
            sendId: sendId
        )
        XCTAssertEqual(started, .started)

        let queued = try await client.sendConductorMessage(
            sessionId: "s/1",
            message: "hi",
            sendId: nil
        )
        guard case .queued(let messages) = queued else {
            return XCTFail("expected queued outcome, got \(queued)")
        }
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0].id, "q1")
        XCTAssertEqual(messages[0].text, "hi")

        let first = transport.requests[0]
        XCTAssertEqual(first.httpMethod, "POST")
        XCTAssertEqual(
            first.url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/sessions/s%2F1/messages"
        )
        XCTAssertEqual(first.value(forHTTPHeaderField: "X-Actor-Kind"), "human")
        let firstBody = try XCTUnwrap(first.httpBody)
        let firstObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: firstBody) as? [String: Any]
        )
        XCTAssertEqual(firstObject["message"] as? String, "hi")
        XCTAssertEqual(firstObject["send_id"] as? String, sendId.uuidString)

        let second = transport.requests[1]
        let secondBody = try XCTUnwrap(second.httpBody)
        let secondObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: secondBody) as? [String: Any]
        )
        XCTAssertEqual(secondObject["message"] as? String, "hi")
        XCTAssertFalse(secondObject.keys.contains("send_id"))
    }

    func testDecisionChatReadsAndOpens() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"session\": null}"),
            jsonResponse(
                201,
                "{\"session\": {\"id\": \"S1\", \"status\": \"open\", \"turns\": 0}, \"started\": true}"
            ),
        ])
        let client = try makeClient(transport: transport)

        let missing = try await client.decisionChat(id: "d1")
        XCTAssertNil(missing)

        let opened = try await client.openDecisionChat(id: "d1")
        XCTAssertEqual(opened.id, "S1")
        XCTAssertEqual(opened.status, "open")

        let requests = transport.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].httpMethod, "GET")
        XCTAssertEqual(
            requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/desk/decisions/d1/chat"
        )
        XCTAssertEqual(requests[1].httpMethod, "POST")
        XCTAssertEqual(
            requests[1].url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/desk/decisions/d1/chat"
        )
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "X-Actor-Kind"), "human")
    }

    func testConductorEndpointPathsAndMethods() async throws {
        func check<Response>(
            _ name: String,
            response: HTTPResponse,
            expectedMethod: String,
            expectedPath: String,
            call: (ConductorAPIClient) async throws -> Response
        ) async throws {
            let transport = StubTransport(httpResponses: [response])
            let client = try makeClient(transport: transport)
            _ = try await call(client)
            let request = try XCTUnwrap(transport.requests.first, name)
            XCTAssertEqual(request.httpMethod, expectedMethod, name)
            XCTAssertEqual(
                request.url?.absoluteString,
                "https://conductor.example.test\(expectedPath)",
                name
            )
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Actor-Kind"), "human", name)
        }

        try await check(
            "deskDecisions",
            response: jsonResponse(200, "{\"decisions\": []}"),
            expectedMethod: "GET",
            expectedPath: "/api/v1/conductor/desk/decisions"
        ) { client in try await client.deskDecisions() }

        try await check(
            "conductorChats",
            response: jsonResponse(200, "{\"chats\": []}"),
            expectedMethod: "GET",
            expectedPath: "/api/v1/conductor/chats"
        ) { client in try await client.conductorChats() }

        try await check(
            "conductorSession",
            response: jsonResponse(200, "{\"id\": \"s1\", \"status\": \"open\"}"),
            expectedMethod: "GET",
            expectedPath: "/api/v1/conductor/sessions/s1"
        ) { client in try await client.conductorSession(id: "s1") }

        try await check(
            "stopConductorTurn",
            response: jsonResponse(200, "{\"stopped\": false, \"queued_messages\": []}"),
            expectedMethod: "POST",
            expectedPath: "/api/v1/conductor/sessions/s1/stop"
        ) { client in try await client.stopConductorTurn(sessionId: "s1") }

        try await check(
            "continueDecisionChat",
            response: jsonResponse(
                200,
                "{\"session\": {\"id\": \"S1\", \"status\": \"open\"}, \"reopened\": true}"
            ),
            expectedMethod: "POST",
            expectedPath: "/api/v1/conductor/desk/decisions/d1/chat/continue"
        ) { client in try await client.continueDecisionChat(id: "d1") }

        try await check(
            "startMainConductorChat",
            response: jsonResponse(201, "{\"id\": \"S2\", \"status\": \"open\"}"),
            expectedMethod: "POST",
            expectedPath: "/api/v1/conductor/all/sessions"
        ) { client in try await client.startMainConductorChat() }
    }

    func testTerminalStreamRequestBuildsWSSURLWithEncodedTargetAndHeaders() throws {
        let transport = StubTransport(httpResponses: [])
        let client = try makeClient(transport: transport)

        let conductorCases: [(String, Bool, String)] = [
            (
                "a/b c",
                true,
                "wss://conductor.example.test/api/v1/terminals/a%2Fb%20c/ws?cols=45&rows=40&observe=1"
            ),
            (
                "a/b c",
                false,
                "wss://conductor.example.test/api/v1/terminals/a%2Fb%20c/ws?cols=45&rows=40&observe=0"
            ),
        ]
        for (id, observe, expected) in conductorCases {
            let request = try client.terminalStreamRequest(
                target: .conductor(id: id),
                cols: 45,
                rows: 40,
                observe: observe
            )
            XCTAssertEqual(request.url?.absoluteString, expected)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token-123")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Actor-Kind"), "human")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Actor-Id"), "ios-operator")
            let absolute = try XCTUnwrap(request.url?.absoluteString)
            XCTAssertFalse(absolute.contains("test-token-123"))
        }

        let external = try client.terminalStreamRequest(
            target: .external(name: "my tmux/session x"),
            cols: 1000,
            rows: 1000,
            observe: true
        )
        XCTAssertEqual(
            external.url?.absoluteString,
            "wss://conductor.example.test/api/v1/terminals/external/my%20tmux%2Fsession%20x/ws?cols=1000&rows=1000&observe=1"
        )
        XCTAssertEqual(external.value(forHTTPHeaderField: "Authorization"), "Bearer test-token-123")
        let externalURL = try XCTUnwrap(external.url?.absoluteString)
        XCTAssertFalse(externalURL.contains("test-token-123"))

        let herdrWorkspace = try client.terminalStreamRequest(
            target: .external(name: "default", source: .herdr, workspaceId: "w 1"),
            cols: 45,
            rows: 40,
            observe: true
        )
        XCTAssertEqual(
            herdrWorkspace.url?.absoluteString,
            "wss://conductor.example.test/api/v1/terminals/external/default/ws?cols=45&rows=40&observe=1&source=herdr&workspace_id=w%201"
        )

        let herdr = try client.terminalStreamRequest(
            target: .external(name: "default", source: .herdr),
            cols: 45,
            rows: 40,
            observe: true
        )
        XCTAssertEqual(
            herdr.url?.absoluteString,
            "wss://conductor.example.test/api/v1/terminals/external/default/ws?cols=45&rows=40&observe=1&source=herdr"
        )

        let tmux = try client.terminalStreamRequest(
            target: .external(name: "ops"),
            cols: 45,
            rows: 40,
            observe: true
        )
        XCTAssertEqual(
            tmux.url?.absoluteString,
            "wss://conductor.example.test/api/v1/terminals/external/ops/ws?cols=45&rows=40&observe=1"
        )
    }

    #if os(macOS)
    @MainActor
    func testRealTerminalSocketRefusesRedirectWith302() async throws {
        let server = try LoopbackRedirectServer()
        let countTask = Task { await server.run(maxRequests: 1) }
        let url = try XCTUnwrap(
            URL(string: "ws://127.0.0.1:\(server.port)/api/v1/terminals/external/fixture/ws")
        )
        var request = URLRequest(url: url)
        request.timeoutInterval = 5

        let socket = URLSessionTerminalSocket(request: request)
        do {
            _ = try await socket.receive()
            XCTFail("expected the upgrade to be refused")
        } catch let error as TerminalSocketError {
            XCTAssertEqual(error, .refused(status: 302))
        } catch {
            XCTFail("expected TerminalSocketError.refused, got \(error)")
        }
        socket.close()

        let requestCount = await countTask.value
        XCTAssertEqual(requestCount, 1)
    }
    #endif

    func testMapsAuthRateLimitValidationAndServerErrorBodies() async throws {
        struct ErrorCase {
            enum Endpoint {
                case authStatus
                case stopRun
                case handOverRun
                case sendTestNotification
            }

            let endpoint: Endpoint
            let status: Int
            let headers: [String: String]
            let body: String
            let expected: ConductorAPIError
        }
        let cases: [ErrorCase] = [
            ErrorCase(
                endpoint: .authStatus,
                status: 401,
                headers: [:],
                body: "{\"detail\": {\"code\": \"unauthorized\", \"message\": \"missing token\"}}",
                expected: .unauthorized
            ),
            ErrorCase(
                endpoint: .authStatus,
                status: 429,
                headers: ["Retry-After": "42"],
                body: "{\"detail\": {\"code\": \"rate_limited\", \"message\": \"slow down\"}}",
                expected: .rateLimited(retryAfter: 42)
            ),
            ErrorCase(
                endpoint: .sendTestNotification,
                status: 409,
                headers: [:],
                body: "{\"code\": \"notifications_not_configured\"}",
                expected: .server(
                    status: 409,
                    code: "notifications_not_configured",
                    message: nil
                )
            ),
            ErrorCase(
                endpoint: .authStatus,
                status: 422,
                headers: [:],
                body: "{\"detail\": [{\"loc\": [\"body\", \"preset\"], \"msg\": \"field required\", \"type\": \"missing\"}]}",
                expected: .server(status: 422, code: nil, message: "field required")
            ),
            ErrorCase(
                endpoint: .sendTestNotification,
                status: 502,
                headers: [:],
                body: "{\"code\": \"webhook_failed\", \"error\": \"HTTPError 500\"}",
                expected: .server(status: 502, code: "webhook_failed", message: "HTTPError 500")
            ),
            ErrorCase(
                endpoint: .authStatus,
                status: 404,
                headers: [:],
                body: "{\"detail\": {\"code\": \"unknown_terminal\", \"reason\": \"no such session\"}}",
                expected: .server(
                    status: 404,
                    code: "unknown_terminal",
                    message: "no such session"
                )
            ),
            ErrorCase(
                endpoint: .authStatus,
                status: 403,
                headers: [:],
                body: "{\"detail\": {\"code\": \"forbidden\", \"message\": \"actor required\"}}",
                expected: .server(status: 403, code: "forbidden", message: "actor required")
            ),
            ErrorCase(
                endpoint: .handOverRun,
                status: 409,
                headers: [:],
                body: "{\"detail\": {\"code\": \"not_placeable\", \"message\": \"this run cannot move to another host\"}}",
                expected: .server(
                    status: 409,
                    code: "not_placeable",
                    message: "this run cannot move to another host"
                )
            ),
            ErrorCase(
                endpoint: .stopRun,
                status: 404,
                headers: [:],
                body: "{\"detail\": \"no live run for work item HARN-1\"}",
                expected: .server(
                    status: 404,
                    code: nil,
                    message: "no live run for work item HARN-1"
                )
            ),
        ]

        for testCase in cases {
            let transport = StubTransport(httpResponses: [
                jsonResponse(testCase.status, testCase.body, headers: testCase.headers)
            ])
            let client = try makeClient(transport: transport)
            do {
                switch testCase.endpoint {
                case .authStatus:
                    _ = try await client.authStatus()
                case .stopRun:
                    _ = try await client.stopRun(identifier: "HARN-1")
                case .handOverRun:
                    _ = try await client.handOverRun(identifier: "HARN-1")
                case .sendTestNotification:
                    _ = try await client.sendTestNotification()
                }
                XCTFail("expected error for status \(testCase.status)")
            } catch let error as ConductorAPIError {
                XCTAssertEqual(error, testCase.expected, "status \(testCase.status)")
            }
        }
    }

    func testReportUnexpectedResponseAndDecodingShapeMismatch() async throws {
        let redirectTransport = StubTransport(httpResponses: [
            jsonResponse(302, "{}")
        ])
        do {
            _ = try await makeClient(transport: redirectTransport).authStatus()
            XCTFail("expected unexpectedResponse")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(error, .unexpectedResponse(status: 302))
        }

        let htmlTransport = StubTransport(httpResponses: [
            HTTPResponse(statusCode: 200, body: Data("<html><body>not json</body></html>".utf8))
        ])
        do {
            _ = try await makeClient(transport: htmlTransport).authStatus()
            XCTFail("expected unexpectedResponse")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(error, .unexpectedResponse(status: 200))
        }

        let wrongShapeTransport = StubTransport(httpResponses: [
            jsonResponse(
                200,
                "{\"auth_required\": \"body-marker-should-not-appear\", \"authenticated\": true}"
            )
        ])
        do {
            _ = try await makeClient(transport: wrongShapeTransport).authStatus()
            XCTFail("expected decoding error")
        } catch let error as ConductorAPIError {
            guard case .decoding(let detail) = error else {
                return XCTFail("expected decoding, got \(error)")
            }
            XCTAssertTrue(detail.contains("auth_required"), "detail: \(detail)")
            XCTAssertFalse(detail.contains("body-marker-should-not-appear"), "detail: \(detail)")
        }
    }

    func testMapsTransportFailuresAndCancellation() async throws {
        let offlineTransport = StubTransport(responses: [
            .failure(URLError(.notConnectedToInternet))
        ])
        do {
            _ = try await makeClient(transport: offlineTransport).authStatus()
            XCTFail("expected transport error")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(error, .transport(.notConnectedToInternet))
        }

        let cancelledTransport = StubTransport(responses: [
            .failure(URLError(.cancelled))
        ])
        do {
            _ = try await makeClient(transport: cancelledTransport).authStatus()
            XCTFail("expected CancellationError")
        } catch is CancellationError {
            // expected
        }

        let taskCancelledTransport = StubTransport(responses: [
            .failure(CancellationError())
        ])
        do {
            _ = try await makeClient(transport: taskCancelledTransport).authStatus()
            XCTFail("expected CancellationError")
        } catch is CancellationError {
            // expected
        }
    }

    func testDefaultLinesSplitsBodyAndKeepsStatus() async throws {
        let transport = StubTransport(httpResponses: [
            HTTPResponse(statusCode: 201, body: Data("a\n\nb\n".utf8))
        ])
        let url = try XCTUnwrap(URL(string: "https://conductor.example.test/stream"))
        let request = URLRequest(url: url)

        let stream = try await transport.lines(request)
        var lines: [String] = []
        for try await line in stream.lines {
            lines.append(line)
        }

        XCTAssertEqual(stream.statusCode, 201)
        XCTAssertEqual(lines, ["a", "b"])
        XCTAssertEqual(transport.requests.count, 1)

        let crlfTransport = StubTransport(httpResponses: [
            HTTPResponse(statusCode: 200, body: Data("a\r\n\r\nb\u{2028}c\r\n".utf8))
        ])
        let crlfStream = try await crlfTransport.lines(request)
        var crlfLines: [String] = []
        for try await line in crlfStream.lines {
            crlfLines.append(line)
        }
        XCTAssertEqual(crlfLines, ["a", "b\u{2028}c"])
    }

    func testCodingChatClientMethodsSendMergedRoutesAndDecodeAnswers() async throws {
        let closedJSON = Fixtures.codingChatSummaryJSON.replacingOccurrences(
            of: "\"status\": \"idle\"",
            with: "\"status\": \"closed\""
        )
        let queuedTurnJSON = """
        {
          "chat_id": "a/b c",
          "state": "queued",
          "turn_id": "turn-2",
          "stream": "/api/v1/coding-chats/c1/turns/turn-2/stream",
          "queued_message": {"id": "q1", "text": "fix it", "created_at": "2026-12-26T03:04:30+00:00"},
          "queued_messages": [
            {"id": "q1", "text": "fix it", "created_at": "2026-12-26T03:04:30+00:00"},
            {"id": "q2", "text": "then stop"}
          ]
        }
        """
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, Fixtures.codingChatListJSON),
            jsonResponse(201, Fixtures.codingChatSummaryJSON),
            jsonResponse(200, Fixtures.codingChatViewJSON),
            jsonResponse(200, Fixtures.codingChatViewJSON),
            jsonResponse(202, Fixtures.codingTurnStartedJSON),
            jsonResponse(202, queuedTurnJSON),
            jsonResponse(200, "{\"stopped\": true}"),
            jsonResponse(201, Fixtures.terminalRecordJSON),
            jsonResponse(200, closedJSON),
        ])
        let client = try makeClient(transport: transport)
        let chatID = "a/b c"

        let chats = try await client.codingChats()
        XCTAssertEqual(chats.count, 1)
        XCTAssertEqual(chats.first?.id, "11111111-1111-1111-1111-111111111111")

        let createBody = CodingChatCreate(
            label: "proj",
            harness: .claude,
            model: "m-claude",
            effort: "medium",
            mode: .build,
            repoId: "repo-1",
            cwd: "/work/proj",
            worktree: true
        )
        let created = try await client.createCodingChat(createBody)
        XCTAssertEqual(created.label, "proj")
        XCTAssertEqual(created.harness, .claude)

        let view = try await client.codingChat(id: chatID)
        XCTAssertEqual(view.id, "11111111-1111-1111-1111-111111111111")
        XCTAssertEqual(view.messages.count, 3)
        XCTAssertEqual(view.usage?.contextPercent, 42)
        XCTAssertEqual(view.queuedMessages.map(\.id), ["q1"])

        let options = try await client.codingChatOptions(chatId: chatID)
        XCTAssertEqual(options?.harnesses.count, 3)
        XCTAssertEqual(options?.harnesses.first?.harness, .claude)

        let turnRequest = CodingTurnRequest(
            message: "fix it",
            model: "m-claude-high",
            effort: "high",
            mode: .plan
        )
        let startedResult = try await client.startCodingTurn(chatId: chatID, turnRequest)
        guard case .started(let started) = startedResult else {
            return XCTFail("expected started result, got \(startedResult)")
        }
        XCTAssertEqual(started.turnId, "turn-1")
        XCTAssertEqual(
            started.streamPath,
            "/api/v1/coding-chats/11111111-1111-1111-1111-111111111111/chat-turns/chats/11111111-1111-1111-1111-111111111111/turns/turn-1/stream"
        )

        let queuedResult = try await client.startCodingTurn(chatId: chatID, turnRequest)
        guard case .queued(let single, let queue) = queuedResult else {
            return XCTFail("expected queued result, got \(queuedResult)")
        }
        XCTAssertEqual(single?.id, "q1")
        XCTAssertEqual(queue.map(\.id), ["q1", "q2"])
        XCTAssertEqual(queue.map(\.text), ["fix it", "then stop"])

        let taken = try await client.stopCodingTurn(chatId: chatID)
        XCTAssertTrue(taken.isEmpty)

        let terminal = try await client.openCodingChatTerminal(chatId: chatID)
        XCTAssertEqual(terminal.id, "a1b2c3d4")
        XCTAssertEqual(terminal.preset, .claude)

        let closed = try await client.closeCodingChat(id: chatID)
        XCTAssertEqual(closed.status, .closed)

        let requests = transport.requests
        XCTAssertEqual(requests.count, 9)
        let expected: [(String, String)] = [
            ("GET", "/api/v1/coding-chats"),
            ("POST", "/api/v1/coding-chats"),
            ("GET", "/api/v1/coding-chats/a%2Fb%20c"),
            ("GET", "/api/v1/coding-chats/a%2Fb%20c"),
            ("POST", "/api/v1/coding-chats/a%2Fb%20c/turns"),
            ("POST", "/api/v1/coding-chats/a%2Fb%20c/turns"),
            ("POST", "/api/v1/coding-chats/a%2Fb%20c/stop"),
            ("POST", "/api/v1/coding-chats/a%2Fb%20c/open-terminal"),
            ("DELETE", "/api/v1/coding-chats/a%2Fb%20c"),
        ]
        for (index, pair) in expected.enumerated() {
            XCTAssertEqual(requests[index].httpMethod, pair.0, "request \(index)")
            XCTAssertEqual(
                requests[index].url?.absoluteString,
                "https://conductor.example.test\(pair.1)",
                "request \(index)"
            )
            XCTAssertEqual(
                requests[index].value(forHTTPHeaderField: "Authorization"),
                "Bearer test-token-123"
            )
        }

        XCTAssertEqual(requests[1].timeoutInterval, 60)
        let createObject = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: try XCTUnwrap(requests[1].httpBody)
            ) as? [String: Any]
        )
        XCTAssertEqual(
            Set(createObject.keys),
            ["label", "harness", "model", "effort", "mode", "repo_id", "cwd", "worktree"]
        )
        XCTAssertEqual(createObject["harness"] as? String, "claude")
        XCTAssertEqual(createObject["repo_id"] as? String, "repo-1")
        XCTAssertEqual(createObject["mode"] as? String, "build")
        XCTAssertEqual(createObject["worktree"] as? Bool, true)

        let turnObject = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: try XCTUnwrap(requests[4].httpBody)
            ) as? [String: Any]
        )
        XCTAssertEqual(turnObject["message"] as? String, "fix it")
        XCTAssertEqual(turnObject["model"] as? String, "m-claude-high")
        XCTAssertEqual(turnObject["effort"] as? String, "high")
        XCTAssertEqual(turnObject["mode"] as? String, "plan")
    }

    func testCompactAndQueueClientMethods() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(202, Fixtures.codingTurnStartedJSON),
            jsonResponse(
                409,
                "{\"detail\": {\"code\": \"turn_in_progress\", \"message\": \"busy\"}}"
            ),
            jsonResponse(
                200,
                """
                {"queued_messages": [
                  {"id": "q1", "text": "first", "created_at": "2026-12-26T03:04:30+00:00"},
                  {"id": "q2", "text": "second"}
                ]}
                """
            ),
            HTTPResponse(statusCode: 204, body: Data()),
            jsonResponse(
                404,
                "{\"detail\": {\"code\": \"queued_message_not_found\", \"message\": \"gone\"}}"
            ),
        ])
        let client = try makeClient(transport: transport)

        let started = try await client.compactCodingChat(chatId: "chat 1")
        XCTAssertEqual(started.turnId, "turn-1")
        XCTAssertEqual(
            started.streamPath,
            "/api/v1/coding-chats/11111111-1111-1111-1111-111111111111/chat-turns/chats/11111111-1111-1111-1111-111111111111/turns/turn-1/stream"
        )

        do {
            _ = try await client.compactCodingChat(chatId: "chat 1")
            XCTFail("expected turn_in_progress")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(
                error,
                .server(status: 409, code: "turn_in_progress", message: "busy")
            )
        }

        let queue = try await client.codingChatQueue(chatId: "chat 1")
        XCTAssertEqual(queue.map(\.id), ["q1", "q2"])
        XCTAssertEqual(queue.map(\.text), ["first", "second"])

        try await client.removeQueuedCodingMessage(chatId: "chat 1", messageId: "q 1")

        do {
            try await client.removeQueuedCodingMessage(chatId: "chat 1", messageId: "q 1")
            XCTFail("expected queued_message_not_found")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(
                error,
                .server(status: 404, code: "queued_message_not_found", message: "gone")
            )
        }

        let requests = transport.requests
        XCTAssertEqual(requests.count, 5)
        let expected: [(String, String)] = [
            ("POST", "/api/v1/coding-chats/chat%201/compact"),
            ("POST", "/api/v1/coding-chats/chat%201/compact"),
            ("GET", "/api/v1/coding-chats/chat%201/queue"),
            ("DELETE", "/api/v1/coding-chats/chat%201/queue/q%201"),
            ("DELETE", "/api/v1/coding-chats/chat%201/queue/q%201"),
        ]
        for (index, pair) in expected.enumerated() {
            XCTAssertEqual(requests[index].httpMethod, pair.0, "request \(index)")
            XCTAssertEqual(
                requests[index].url?.absoluteString,
                "https://conductor.example.test\(pair.1)",
                "request \(index)"
            )
        }
        XCTAssertNil(requests[0].httpBody)
        XCTAssertNil(requests[3].httpBody)
    }

    func testCodingTurnStreamRefusesPathsOutsideCodingChats() async throws {
        let transport = StubTransport(httpResponses: [])
        let client = try makeClient(transport: transport)
        let paths = [
            "/api/v1/conductor/chats",
            "https://conductor.example.test/api/v1/coding-chats/c1/stream",
            "//conductor.example.test/api/v1/coding-chats/c1/stream",
            "api/v1/coding-chats/c1/stream",
        ]
        for path in paths {
            do {
                _ = try await client.codingTurnStream(path: path)
                XCTFail("expected refusal for \(path)")
            } catch let error as ConductorAPIError {
                guard case .unexpectedResponse = error else {
                    XCTFail("expected unexpectedResponse for \(path), got \(error)")
                    continue
                }
            }
        }
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testCodingTurnStreamDecodesNDJSONEventsInOrder() async throws {
        let body = """
        {"type":"meta","model":"m-claude"}
        {"type":"text","text":"hello"}
        {"type":"tool","id":"t1","name":"Read","path":"a.swift"}
        {"type":"tool_result","id":"t1","isError":false}
        {"type":"done","sessionId":"s1","result":"","isError":false}
        """
        let transport = StubTransport(httpResponses: [
            HTTPResponse(statusCode: 200, body: Data((body + "\n").utf8))
        ])
        let client = try makeClient(transport: transport)
        let path = "/api/v1/coding-chats/c1/chat-turns/chats/c1/turns/t1/stream"

        let stream = try await client.codingTurnStream(path: path)
        var events: [CodingTurnEvent] = []
        for try await event in stream {
            events.append(event)
        }

        XCTAssertEqual(events, [
            .meta(model: "m-claude"),
            .text("hello"),
            .tool(id: "t1", name: "Read", path: "a.swift"),
            .toolResult(id: "t1", isError: false),
            .done(sessionId: "s1", isError: false, result: ""),
        ])
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://conductor.example.test\(path)"
        )
        XCTAssertEqual(request.timeoutInterval, 300)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token-123")
    }

    func testStopCodingTurnTreatsNoTurnInProgressAsSuccess() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(
                200,
                """
                {"stopped": true, "queued_messages": [
                  {"id": "q1", "text": "first", "created_at": "2026-12-26T03:04:30+00:00"},
                  {"id": "q2", "text": "second"}
                ]}
                """
            ),
            jsonResponse(
                409,
                "{\"detail\": {\"code\": \"no_turn_in_progress\", \"reason\": \"no coding chat turn is running\"}}"
            ),
            jsonResponse(
                500,
                "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
            ),
        ])
        let client = try makeClient(transport: transport)

        let taken = try await client.stopCodingTurn(chatId: "c1")
        XCTAssertEqual(taken.map(\.id), ["q1", "q2"])
        XCTAssertEqual(taken.map(\.text), ["first", "second"])

        let none = try await client.stopCodingTurn(chatId: "c1")
        XCTAssertTrue(none.isEmpty)

        do {
            _ = try await client.stopCodingTurn(chatId: "c1")
            XCTFail("expected server error")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(error, .server(status: 500, code: "boom", message: "bad"))
        }
        XCTAssertEqual(transport.requests.count, 3)
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/c1/stop"
        )
        XCTAssertEqual(transport.requests[0].httpMethod, "POST")
    }

    func testCodingOptionsReadsStandaloneOptionsRoute() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, Fixtures.codingChatOptionsJSON),
        ])
        let client = try makeClient(transport: transport)

        let options = try await client.codingOptions()
        XCTAssertEqual(
            options.harnesses.map(\.harness),
            [CodingHarness.claude, CodingHarness.agy, CodingHarness.codex]
        )
        XCTAssertEqual(options.option(for: .agy)?.models.map(\.model), ["m-agy"])
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests[0].httpMethod, "GET")
        XCTAssertEqual(
            transport.requests[0].url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/options"
        )
    }

    func testCreateCodingChatResumeBodyOmitsForbiddenFields() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(201, Fixtures.codingChatSummaryJSON),
            jsonResponse(201, Fixtures.codingChatSummaryJSON),
        ])
        let client = try makeClient(transport: transport)
        let sessionID = "11111111-1111-1111-1111-111111111111"

        let resumeRequest = CodingChatCreate(
            harness: .codex,
            cwd: "/srv/x",
            resumeSessionId: sessionID
        )
        _ = try await client.createCodingChat(resumeRequest)
        _ = try await client.createCodingChat(
            CodingChatCreate(harness: .codex, cwd: "/srv/x")
        )

        XCTAssertEqual(transport.requests.count, 2)
        let resumeObject = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: try XCTUnwrap(transport.requests[0].httpBody)
            ) as? [String: Any]
        )
        XCTAssertEqual(
            Set(resumeObject.keys),
            ["harness", "cwd", "resume_session_id"]
        )
        XCTAssertEqual(resumeObject["harness"] as? String, "codex")
        XCTAssertEqual(resumeObject["cwd"] as? String, "/srv/x")
        XCTAssertEqual(resumeObject["resume_session_id"] as? String, sessionID)
        XCTAssertFalse(resumeObject.keys.contains("mode"))
        XCTAssertFalse(resumeObject.keys.contains("repo_id"))
        XCTAssertFalse(resumeObject.keys.contains("worktree"))

        let plainObject = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: try XCTUnwrap(transport.requests[1].httpBody)
            ) as? [String: Any]
        )
        XCTAssertEqual(Set(plainObject.keys), ["harness", "cwd"])
        XCTAssertFalse(plainObject.keys.contains("resume_session_id"))
    }

    func testExternalCodingSessionsRequestsLimitAndKeepsServedOrder() async throws {
        let json = """
        {
          "sessions": [
            {
              "session_id": "b-session",
              "harness": "agy",
              "title": "Newest",
              "cwd": "/srv/b",
              "updated_at": "2026-12-26T04:00:00Z",
              "in_herdr": true,
              "coding_chat_id": null
            },
            {
              "session_id": "a-session",
              "harness": "claude",
              "title": "Older",
              "cwd": "/srv/a",
              "updated_at": "2026-12-26T03:00:00Z",
              "in_herdr": false,
              "coding_chat_id": "chat-1"
            }
          ]
        }
        """
        let transport = StubTransport(httpResponses: [jsonResponse(200, json)])
        let client = try makeClient(transport: transport)

        let sessions = try await client.externalCodingSessions(limit: 200)
        XCTAssertEqual(sessions.map(\.sessionId), ["b-session", "a-session"])
        XCTAssertEqual(sessions.first?.inHerdr, true)
        XCTAssertEqual(sessions.last?.codingChatId, "chat-1")

        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://conductor.example.test/api/v1/coding-chats/external?limit=200"
        )
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token-123")
    }

    func testEpicChatClientMethodsSendDocumentedRequests() async throws {
        let snapshot = "{\"epic_id\": \"epic/1 x\", \"agent_ready\": true, \"session\": null, \"turn_in_progress\": false}"
        let actions = "{\"session\": null, \"turn_in_progress\": false, \"truncated\": false, \"actions\": []}"
        let decision = "{\"id\": \"dec/5\", \"question\": \"Q\", \"decision\": \"D\", \"created_at\": \"2026-12-29T09:00:00Z\"}"
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, snapshot),
            HTTPResponse(statusCode: 200, body: Data()),
            HTTPResponse(
                statusCode: 200,
                body: Data("{\"type\":\"text\",\"text\":\"hi\"}\n".utf8)
            ),
            jsonResponse(200, "{\"stopped\": true, \"queued_messages\": []}"),
            jsonResponse(201, snapshot),
            HTTPResponse(statusCode: 200, body: Data()),
            jsonResponse(200, "[]"),
            jsonResponse(200, actions),
            jsonResponse(200, actions),
            jsonResponse(
                200,
                "{\"id\": \"sess/3\", \"status\": \"closed\", \"turns\": 4, \"messages\": [], \"queued_messages\": [], \"turn_in_progress\": false}"
            ),
            HTTPResponse(statusCode: 204, body: Data()),
            jsonResponse(
                200,
                "{\"harnesses\": [], \"default_harness\": \"claude\", \"default_model\": \"m-claude\", \"default_effort\": \"high\"}"
            ),
            jsonResponse(200, "{\"epic_mode\": \"paused\"}"),
            jsonResponse(200, "{\"epic_mode\": \"standard\"}"),
            jsonResponse(200, "[\(decision)]"),
            jsonResponse(
                200,
                "{\"id\": \"dec/5\", \"question\": \"Q\", \"decision\": \"Keep it\", \"rationale\": \"R\", \"status\": \"overridden\", \"override_decision\": \"Keep it\", \"created_at\": \"2026-12-29T09:00:00Z\"}"
            ),
            jsonResponse(201, "{\"id\": \"order-1\", \"decision_id\": \"dec/5\", \"text\": \"rule\"}"),
            jsonResponse(201, "{\"id\": \"order-2\", \"decision_id\": \"dec/5\", \"text\": \"Custom rule\"}"),
            jsonResponse(200, "{\"epics\": []}"),
        ])
        let client = try makeClient(transport: transport)
        let epicID = "epic/1 x"

        let chat = try await client.epicChat(epicId: epicID)
        XCTAssertNil(chat.session)
        XCTAssertTrue(chat.agentReady)

        let started = try await client.sendEpicMessage(epicId: epicID, message: "hello")
        XCTAssertEqual(started, .started)

        let stream = try await client.epicTurnStream(epicId: epicID)
        var events: [CodingTurnEvent] = []
        for try await event in stream {
            events.append(event)
        }
        XCTAssertEqual(events, [.text("hi")])

        let stopped = try await client.stopEpicTurn(epicId: epicID)
        XCTAssertTrue(stopped.isEmpty)

        let fresh = try await client.newEpicChat(epicId: epicID)
        XCTAssertNil(fresh.session)

        try await client.compactEpicChat(epicId: epicID)

        let sessions = try await client.epicSessions(epicId: epicID)
        XCTAssertTrue(sessions.isEmpty)

        let openActions = try await client.epicActions(epicId: epicID)
        XCTAssertTrue(openActions.actions.isEmpty)
        let pastActions = try await client.epicActions(epicId: epicID, sessionId: "sess-3")
        XCTAssertTrue(pastActions.actions.isEmpty)

        let session = try await client.epicSession(id: "sess/3")
        XCTAssertEqual(session.session.id, "sess/3")
        XCTAssertEqual(session.session.turns, 4)
        XCTAssertTrue(session.messages.isEmpty)

        try await client.removeQueuedConductorMessage(sessionId: "sess/3", messageId: "msg/4")

        let options = try await client.conductorOptions(role: "autopilot")
        XCTAssertEqual(options.defaultHarness, "claude")
        XCTAssertEqual(options.defaultModel, "m-claude")
        XCTAssertEqual(options.defaultEffort, "high")

        let policy = try await client.epicPolicy(epicId: epicID)
        XCTAssertEqual(policy.epicMode, .paused)
        let updated = try await client.setEpicMode(epicId: epicID, mode: .standard)
        XCTAssertEqual(updated.epicMode, .standard)

        let decisions = try await client.epicDecisions(epicId: epicID, limit: 200, offset: 0)
        XCTAssertEqual(decisions.map(\.id), ["dec/5"])

        let overridden = try await client.overrideEpicDecision(
            epicId: epicID,
            decisionId: "dec/5",
            decision: "Keep it",
            reopen: true
        )
        XCTAssertTrue(overridden.isOverridden)

        let promoted = try await client.promoteEpicDecision(decisionId: "dec/5")
        XCTAssertEqual(promoted.id, "order-1")
        let promotedWithText = try await client.promoteEpicDecision(
            decisionId: "dec/5",
            text: "Custom rule"
        )
        XCTAssertEqual(promotedWithText.id, "order-2")

        let roadmap = try await client.projectRoadmap(projectID: "proj/2")
        XCTAssertTrue(roadmap.isEmpty)

        let requests = transport.requests
        let expected: [(String, String)] = [
            ("GET", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat"),
            ("POST", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat"),
            ("GET", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat/stream"),
            ("POST", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat/stop"),
            ("POST", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat/new"),
            ("POST", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat/compact"),
            ("GET", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat/sessions"),
            ("GET", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat/actions"),
            ("GET", "/api/v1/conductor/epics/epic%2F1%20x/autopilot-chat/actions?session_id=sess-3"),
            ("GET", "/api/v1/conductor/sessions/sess%2F3"),
            ("DELETE", "/api/v1/conductor/sessions/sess%2F3/queue/msg%2F4"),
            ("GET", "/api/v1/conductor/options?role=autopilot"),
            ("GET", "/api/tracker/v1/items/epic%2F1%20x/auto-drive-policy"),
            ("PUT", "/api/tracker/v1/items/epic%2F1%20x/mode"),
            ("GET", "/api/tracker/v1/items/epic%2F1%20x/decisions?limit=200&offset=0"),
            ("POST", "/api/tracker/v1/items/epic%2F1%20x/decisions/dec%2F5/override"),
            ("POST", "/api/v1/judgments/orders/promote"),
            ("POST", "/api/v1/judgments/orders/promote"),
            ("GET", "/api/tracker/v1/projects/proj%2F2/roadmap?include_closed=false"),
        ]
        XCTAssertEqual(requests.count, expected.count)
        for (index, pair) in expected.enumerated() where index < requests.count {
            let request = requests[index]
            XCTAssertEqual(request.httpMethod, pair.0, "request \(index)")
            XCTAssertEqual(
                request.url?.absoluteString,
                "https://conductor.example.test\(pair.1)",
                "request \(index)"
            )
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer test-token-123",
                "request \(index)"
            )
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Actor-Kind"), "human")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Actor-Id"), "ios-operator")
        }

        func object(_ index: Int) throws -> [String: Any] {
            let body = try XCTUnwrap(requests[index].httpBody)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        }
        let sendBody = try object(1)
        XCTAssertEqual(Set(sendBody.keys), ["message"])
        XCTAssertEqual(sendBody["message"] as? String, "hello")

        let modeBody = try object(13)
        XCTAssertEqual(Set(modeBody.keys), ["mode"])
        XCTAssertEqual(modeBody["mode"] as? String, "standard")

        let overrideBody = try object(15)
        XCTAssertEqual(Set(overrideBody.keys), ["decision", "reopen"])
        XCTAssertEqual(overrideBody["decision"] as? String, "Keep it")
        XCTAssertEqual(overrideBody["reopen"] as? Bool, true)

        let promoteBody = try object(16)
        XCTAssertEqual(Set(promoteBody.keys), ["decision_id"])
        XCTAssertEqual(promoteBody["decision_id"] as? String, "dec/5")

        let promoteWithTextBody = try object(17)
        XCTAssertEqual(Set(promoteWithTextBody.keys), ["decision_id", "text"])
        XCTAssertEqual(promoteWithTextBody["text"] as? String, "Custom rule")
    }

    func testEpicSendStopAndStreamResponses() async throws {
        let queuedJSON = """
        {
          "queued_message": {"id": "q1", "text": "first"},
          "queued_messages": [
            {"id": "q1", "text": "first"},
            {"id": "q2", "text": "second"}
          ]
        }
        """
        let ndjson = """
        {"type":"text","text":"hello"}
        {"type":"tool","id":"t1","name":"Read","path":"a.swift"}
        {"type":"done","sessionId":"s1","result":"","isError":false}
        """
        let transport = StubTransport(httpResponses: [
            HTTPResponse(statusCode: 200, body: Data()),
            jsonResponse(202, queuedJSON),
            jsonResponse(422, "{\"detail\": {\"code\": \"pick_refused\", \"message\": \"bad pick\"}}"),
            jsonResponse(
                200,
                "{\"stopped\": true, \"queued_messages\": [{\"id\": \"q1\", \"text\": \"first\"}, {\"id\": \"q2\", \"text\": \"second\"}]}"
            ),
            jsonResponse(
                409,
                "{\"detail\": {\"code\": \"no_turn_in_progress\", \"message\": \"none\"}}"
            ),
            HTTPResponse(statusCode: 200, body: Data((ndjson + "\n").utf8)),
            jsonResponse(
                409,
                "{\"detail\": {\"code\": \"no_turn_in_progress\", \"message\": \"none\"}}"
            ),
        ])
        let client = try makeClient(transport: transport)

        let started = try await client.sendEpicMessage(epicId: "e1", message: "hello")
        XCTAssertEqual(started, .started)

        let queued = try await client.sendEpicMessage(epicId: "e1", message: "again")
        guard case .queued(let messages) = queued else {
            return XCTFail("expected queued, got \(queued)")
        }
        XCTAssertEqual(messages.map(\.id), ["q1", "q2"])
        XCTAssertEqual(messages.map(\.text), ["first", "second"])

        do {
            _ = try await client.sendEpicMessage(epicId: "e1", message: "bad")
            XCTFail("expected server error")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(
                error,
                .server(status: 422, code: "pick_refused", message: "bad pick")
            )
        }

        let stopped = try await client.stopEpicTurn(epicId: "e1")
        XCTAssertEqual(stopped.map(\.id), ["q1", "q2"])
        let none = try await client.stopEpicTurn(epicId: "e1")
        XCTAssertTrue(none.isEmpty)

        let stream = try await client.epicTurnStream(epicId: "e1")
        var events: [CodingTurnEvent] = []
        for try await event in stream {
            events.append(event)
        }
        XCTAssertEqual(events, [
            .text("hello"),
            .tool(id: "t1", name: "Read", path: "a.swift"),
            .done(sessionId: "s1", isError: false, result: ""),
        ])

        do {
            let refused = try await client.epicTurnStream(epicId: "e1")
            for try await _ in refused {}
            XCTFail("expected server error")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(
                error,
                .server(status: 409, code: "no_turn_in_progress", message: "none")
            )
        }
    }

    func testDeskForegroundDecodesRowsAndFailsOnMalformedRow() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, """
            {"foreground": [{"id": "f1", "kind": "approval", "card_kind": "foreground"}]}
            """),
            jsonResponse(200, "{\"foreground\": [{\"kind\": \"approval\"}]}"),
        ])
        let client = try makeClient(transport: transport)

        let rows = try await client.deskForeground()
        XCTAssertEqual(rows.map(\.id), ["f1"])
        XCTAssertEqual(rows.first?.cardKind, "foreground")
        XCTAssertEqual(
            transport.requests[0].url?.path,
            "/api/v1/conductor/desk/foreground"
        )

        do {
            _ = try await client.deskForeground()
            XCTFail("a row without an id must fail the read")
        } catch {}
    }

    func testProjectTasksPagesUntilTotalIsReached() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, """
            {"items": [{"id": "t1", "parent_id": "f1"}, {"id": "t2", "parent_id": "f1"}], "total": 3}
            """),
            jsonResponse(200, "{\"items\": [{\"id\": \"t3\", \"parent_id\": \"f1\"}], \"total\": 3}"),
        ])
        let client = try makeClient(transport: transport)

        let tasks = try await client.projectTasks(projectID: "p1")
        XCTAssertEqual(tasks.map(\.id), ["t1", "t2", "t3"])
        XCTAssertEqual(transport.requests.count, 2)
        let second = try XCTUnwrap(transport.requests.last?.url)
        let components = try XCTUnwrap(URLComponents(url: second, resolvingAgainstBaseURL: false))
        let query = Dictionary(
            uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )
        XCTAssertEqual(query["offset"], "2")
        XCTAssertEqual(query["level"], "task")
        XCTAssertEqual(query["limit"], "1000")
    }

    func testProjectTasksStopsOnEmptyPage() async throws {
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"items\": [], \"total\": 5}"),
        ])
        let client = try makeClient(transport: transport)

        let tasks = try await client.projectTasks(projectID: "p1")
        XCTAssertEqual(tasks, [])
        XCTAssertEqual(transport.requests.count, 1)
    }
}
