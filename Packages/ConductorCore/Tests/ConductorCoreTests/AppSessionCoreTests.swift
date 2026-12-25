import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ConductorCore

private struct PlainFixtureError: LocalizedError {
    let message: String

    var errorDescription: String? {
        message
    }
}

final class AppSessionCoreTests: XCTestCase {
    private func credentials(
        origin: String,
        token: String = "fixture-token"
    ) throws -> ServerCredentials {
        ServerCredentials(serverURL: try ServerURL(origin), token: token)
    }

    private func newServerSummaryJSON() -> String {
        Fixtures.mobileSummaryJSON
            .replacingOccurrences(of: "\"1.2.3-test\"", with: "\"9.9.9-new\"")
            .replacingOccurrences(of: "\"terminals_running\": 4", with: "\"terminals_running\": 9")
    }

    @MainActor
    func testDropsSummaryThatReturnsAfterForgetServer() async throws {
        let old = try credentials(origin: "https://old.example.test")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = AppSessionCore(store: store, transport: transport)

        let refresh = Task { await core.refreshSummary() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(core.state.isRefreshing)

        try core.forgetServer()
        XCTAssertNil(core.state.credentials)
        XCTAssertFalse(core.state.isRefreshing)

        XCTAssertTrue(transport.respondJSON(at: 0, Fixtures.mobileSummaryJSON))
        await refresh.value

        XCTAssertNil(core.state.credentials)
        XCTAssertNil(core.state.summary)
        XCTAssertNil(core.state.refreshError)
        XCTAssertFalse(core.state.isRefreshing)
    }

    @MainActor
    func testDropsStaleSummaryAfterRepairAndDoesNotLeaveRefreshingStuck() async throws {
        let old = try credentials(origin: "https://old.example.test", token: "old-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = AppSessionCore(store: store, transport: transport)

        let refresh = Task { await core.refreshSummary() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(core.state.isRefreshing)

        let pair = Task {
            try await core.pair(serverText: "https://new.example.test", token: "new-token")
        }
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(transport.respondJSON(at: 1, "{\"auth_required\": true, \"authenticated\": true}"))
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(at: 2, newServerSummaryJSON()))

        let outcome = try await pair.value
        guard case .connected(let pairedSummary, let pairedCredentials) = outcome else {
            return XCTFail("expected connected, got \(outcome)")
        }
        XCTAssertEqual(pairedSummary.server.daemonVersion, "9.9.9-new")
        XCTAssertEqual(pairedCredentials, try credentials(origin: "https://new.example.test", token: "new-token"))
        XCTAssertEqual(core.state.summary?.server.daemonVersion, "9.9.9-new")
        XCTAssertFalse(core.state.isRefreshing)

        XCTAssertTrue(transport.respondJSON(at: 0, Fixtures.mobileSummaryJSON))
        await refresh.value

        XCTAssertEqual(core.state.credentials, pairedCredentials)
        XCTAssertEqual(core.state.summary, pairedSummary)
        XCTAssertNil(core.state.refreshError)
        XCTAssertFalse(core.state.isRefreshing)
    }

    @MainActor
    func testDropsStaleErrorAfterRepairAndDoesNotLeaveRefreshingStuck() async throws {
        let old = try credentials(origin: "https://old.example.test", token: "old-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = AppSessionCore(store: store, transport: transport)

        let refresh = Task { await core.refreshSummary() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(core.state.isRefreshing)

        let pair = Task {
            try await core.pair(serverText: "https://new.example.test", token: "new-token")
        }
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(transport.respondJSON(at: 1, "{\"auth_required\": true, \"authenticated\": true}"))
        _ = await transport.waitForRequestCount(3)
        XCTAssertTrue(transport.respondJSON(at: 2, newServerSummaryJSON()))

        let outcome = try await pair.value
        guard case .connected(let pairedSummary, _) = outcome else {
            return XCTFail("expected connected, got \(outcome)")
        }
        XCTAssertFalse(core.state.isRefreshing)

        XCTAssertTrue(transport.fail(at: 0, with: URLError(.notConnectedToInternet)))
        await refresh.value

        XCTAssertEqual(core.state.summary, pairedSummary)
        XCTAssertNil(core.state.refreshError)
        XCTAssertFalse(core.state.isRefreshing)
    }

    @MainActor
    func testFailedCredentialLoadShowsErrorAndLaterRefreshRecovers() async throws {
        let expectedCredentials = try credentials(origin: "https://recover.example.test")
        let store = FlakyCredentialStore(
            failuresBeforeSuccess: 1,
            credentials: expectedCredentials
        )
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, Fixtures.mobileSummaryJSON)
        ])
        let core = AppSessionCore(store: store, transport: transport)

        XCTAssertNil(core.state.credentials)
        XCTAssertFalse(core.state.isPaired)
        XCTAssertEqual(
            core.state.refreshError,
            "Could not read the stored credentials. fixture keychain failure"
        )

        await core.refreshSummary()

        XCTAssertEqual(core.state.credentials, expectedCredentials)
        XCTAssertEqual(core.state.summary?.server.daemonVersion, "1.2.3-test")
        XCTAssertNil(core.state.refreshError)
        XCTAssertFalse(core.state.isRefreshing)
        XCTAssertEqual(transport.requests.count, 1)
    }

    @MainActor
    func testFailedRefreshKeepsSummaryCredentialsAndSurfacesMappedError() async throws {
        let expectedCredentials = try credentials(origin: "https://refresh.example.test")
        let store = InMemoryCredentialStore(credentials: expectedCredentials)
        let transport = StubTransport(responses: [
            .success(jsonResponse(200, Fixtures.mobileSummaryJSON)),
            .failure(URLError(.notConnectedToInternet)),
        ])
        let core = AppSessionCore(store: store, transport: transport)

        await core.refreshSummary()
        let firstSummary = try XCTUnwrap(core.state.summary)
        XCTAssertEqual(firstSummary.server.daemonVersion, "1.2.3-test")
        XCTAssertNil(core.state.refreshError)
        XCTAssertFalse(core.state.isRefreshing)

        await core.refreshSummary()

        let expectedError = AppSessionCore.message(
            for: ConductorAPIError.transport(.notConnectedToInternet)
        )
        XCTAssertEqual(core.state.refreshError, expectedError)
        XCTAssertEqual(
            core.state.refreshError,
            "Cannot reach this server. Check the address and your connection."
        )
        XCTAssertEqual(core.state.summary, firstSummary)
        XCTAssertEqual(core.state.credentials, expectedCredentials)
        XCTAssertFalse(core.state.isRefreshing)
        XCTAssertEqual(transport.requests.count, 2)
    }

    func testErrorMessageMapping() {
        let cases: [(any Error, String)] = [
            (
                ConductorAPIError.unauthorized,
                "Token rejected. Check the token. After several failures the server blocks attempts for a while."
            ),
            (
                ConductorAPIError.rateLimited(retryAfter: 42),
                "The server is rate limiting attempts. Try again in 42 seconds."
            ),
            (
                ConductorAPIError.rateLimited(retryAfter: 0.2),
                "The server is rate limiting attempts. Try again in 1 seconds."
            ),
            (
                ConductorAPIError.rateLimited(retryAfter: nil),
                "The server is rate limiting attempts. Try again shortly."
            ),
            (
                ConductorAPIError.server(status: 500, code: "internal_error", message: "fixture failure"),
                "Server error 500: fixture failure."
            ),
            (
                ConductorAPIError.server(status: 503, code: "upstream_down", message: nil),
                "Server error 503: upstream_down."
            ),
            (
                ConductorAPIError.server(status: 400, code: nil, message: nil),
                "Server error 400."
            ),
            (
                ConductorAPIError.unexpectedResponse(status: 302),
                "This address did not answer like a Conductor server."
            ),
            (
                ConductorAPIError.decoding("fixture path: key not found"),
                "This address did not answer like a Conductor server."
            ),
            (
                ConductorAPIError.transport(.notConnectedToInternet),
                "Cannot reach this server. Check the address and your connection."
            ),
            (
                ServerURLError.invalidURL,
                "Enter an https:// address."
            ),
            (
                PlainFixtureError(message: "plain failure"),
                "plain failure"
            ),
        ]
        for (error, expected) in cases {
            XCTAssertEqual(AppSessionCore.message(for: error), expected)
        }
        let loadError = PlainFixtureError(message: "keychain unavailable")
        XCTAssertEqual(
            AppSessionCore.loadErrorMessage(for: loadError),
            "Could not read the stored credentials. keychain unavailable"
        )
    }
}
