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

        let projectID = "11111111-2222-3333-4444-555555555555"
        let epics = try await client.projectEpics(projectID: projectID)
        XCTAssertEqual(epics.total, 4)
        XCTAssertEqual(epics.items.first?.key, "FIX-1")

        let stopResult = try await client.stopRun(identifier: "HARN-1")
        XCTAssertEqual(stopResult, RunStopResult(stopped: true, escalated: false))

        let handOverResult = try await client.handOverRun(identifier: "HARN-1")
        XCTAssertEqual(handOverResult, RunHandOverResult(handedOver: true))

        let requests = transport.requests
        XCTAssertEqual(requests.count, 13)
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

        let handOverRequest = requests[12]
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
}
