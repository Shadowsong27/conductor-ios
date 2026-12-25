import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ConductorCore

final class PushTestCoreTests: XCTestCase {
    private func credentials(
        origin: String,
        token: String = "fixture-token"
    ) throws -> ServerCredentials {
        ServerCredentials(serverURL: try ServerURL(origin), token: token)
    }

    @MainActor
    func testSendMapsSuccessToSentStateWithMessage() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://push.example.test")
        )
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"sent\": true, \"kind\": \"ntfy\"}"),
        ])
        let core = PushTestCore(store: store, transport: transport)

        await core.send()

        XCTAssertEqual(core.state.pushTest, .sent("ntfy"))
        XCTAssertEqual(core.state.pushTest.message, "Test alert sent through ntfy.")
        XCTAssertFalse(core.state.pushTest.isError)
        XCTAssertFalse(core.state.pushTest.isSending)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(transport.requests[0].httpMethod, "POST")
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v1/notifications/test")
        XCTAssertEqual(
            transport.requests[0].value(forHTTPHeaderField: "X-Actor-Kind"),
            "human"
        )
    }

    @MainActor
    func testSendMapsNotConfiguredWebhookFailureAndTransportError() async throws {
        let notConfiguredStore = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://notconfigured.example.test")
        )
        let notConfiguredTransport = StubTransport(httpResponses: [
            jsonResponse(409, "{\"code\": \"notifications_not_configured\"}"),
        ])
        let notConfiguredCore = PushTestCore(
            store: notConfiguredStore,
            transport: notConfiguredTransport
        )
        await notConfiguredCore.send()
        XCTAssertEqual(notConfiguredCore.state.pushTest, .notConfigured)
        XCTAssertEqual(
            notConfiguredCore.state.pushTest.message,
            "No push webhook is set on the server. Set notifications in the server settings."
        )
        XCTAssertTrue(notConfiguredCore.state.pushTest.isError)

        let webhookStore = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://webhook.example.test")
        )
        let webhookTransport = StubTransport(httpResponses: [
            jsonResponse(502, "{\"code\": \"webhook_failed\", \"error\": \"HTTPError 500\"}"),
        ])
        let webhookCore = PushTestCore(store: webhookStore, transport: webhookTransport)
        await webhookCore.send()
        XCTAssertEqual(
            webhookCore.state.pushTest,
            .failed("The webhook refused the alert: HTTPError 500.")
        )
        XCTAssertEqual(
            webhookCore.state.pushTest.message,
            "The webhook refused the alert: HTTPError 500."
        )
        XCTAssertTrue(webhookCore.state.pushTest.isError)

        let offlineStore = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://offline.example.test")
        )
        let offlineTransport = StubTransport(responses: [
            .failure(URLError(.notConnectedToInternet)),
        ])
        let offlineCore = PushTestCore(store: offlineStore, transport: offlineTransport)
        await offlineCore.send()
        let expected = AppSessionCore.message(
            for: ConductorAPIError.transport(.notConnectedToInternet)
        )
        XCTAssertEqual(expected, "Cannot reach this server. Check the address and your connection.")
        XCTAssertEqual(offlineCore.state.pushTest, .failed(expected))
        XCTAssertEqual(offlineCore.state.pushTest.message, expected)
        XCTAssertTrue(offlineCore.state.pushTest.isError)
    }

    @MainActor
    func testSecondSendIgnoredWhileInFlightAndCredentialChangeResetsToIdle() async throws {
        let old = try credentials(origin: "https://old.example.test", token: "old-token")
        let new = try credentials(origin: "https://new.example.test", token: "new-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = PushTestCore(store: store, transport: transport)

        let first = Task { await core.send() }
        let requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(requests[0].url?.path, "/api/v1/notifications/test")
        XCTAssertEqual(requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer old-token")

        await core.send()
        XCTAssertEqual(transport.requests.count, 1)

        XCTAssertTrue(
            transport.respondJSON(at: 0, "{\"sent\": true, \"kind\": \"ntfy\"}")
        )
        await first.value
        XCTAssertEqual(core.state.pushTest, .sent("ntfy"))

        try store.save(new)
        core.credentialsChanged()
        XCTAssertEqual(core.state.pushTest, .idle)
        XCTAssertEqual(core.state.credentials, new)
    }
}
