import XCTest
import ConductorCore

final class PairingVerifierTests: XCTestCase {
    private func oldCredentials() throws -> ServerCredentials {
        ServerCredentials(
            serverURL: try ServerURL("https://old.example.test"),
            token: "old-token"
        )
    }

    func testCredentialsDescriptionHidesToken() throws {
        let credentials = ServerCredentials(
            serverURL: try ServerURL("https://conductor.example.test"),
            token: "secret-token-value"
        )
        let described = String(describing: credentials)
        let debugged = String(reflecting: credentials)
        for text in [described, debugged] {
            XCTAssertTrue(text.contains("conductor.example.test"))
            XCTAssertFalse(text.contains("secret-token-value"))
        }
    }

    func testVerifyBothGoodStoresCredentialsAndReturnsSummary() async throws {
        let store = InMemoryCredentialStore()
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": true, \"authenticated\": true}"),
            jsonResponse(200, Fixtures.mobileSummaryJSON),
        ])
        let verifier = PairingVerifier(transport: transport, store: store)
        let outcome = try await verifier.verify(
            serverText: "  conductor.example.test  ",
            token: "secret-token-xyz"
        )

        guard case .connected(let summary, let credentials) = outcome else {
            return XCTFail("expected connected, got \(outcome)")
        }
        XCTAssertEqual(summary.counts.terminalsRunning, 4)
        XCTAssertEqual(credentials.serverURL.origin, "https://conductor.example.test")
        XCTAssertEqual(credentials.token, "secret-token-xyz")
        let stored = try store.load()
        XCTAssertEqual(stored, credentials)

        let requests = transport.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].url?.absoluteString, "https://conductor.example.test/api/v1/auth/status")
        XCTAssertEqual(requests[1].url?.absoluteString, "https://conductor.example.test/api/v1/mobile/summary")
        for request in requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token-xyz")
        }
    }

    func testTokenRejectedDoesNotCallSummaryOrReplaceStoredCredentials() async throws {
        let old = try oldCredentials()
        let store = InMemoryCredentialStore(credentials: old)
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": true, \"authenticated\": false}")
        ])
        let verifier = PairingVerifier(transport: transport, store: store)
        let outcome = try await verifier.verify(
            serverText: "https://new.example.test",
            token: "bad-token"
        )

        XCTAssertEqual(outcome, .tokenRejected)
        let requests = transport.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].url?.absoluteString, "https://new.example.test/api/v1/auth/status")
        XCTAssertEqual(requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer bad-token")
        let stored = try store.load()
        XCTAssertEqual(stored, old)
    }

    func testSummaryFailureKeepsOldCredentials() async throws {
        let old = try oldCredentials()
        let store = InMemoryCredentialStore(credentials: old)
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": true, \"authenticated\": true}"),
            jsonResponse(
                500,
                "{\"detail\": {\"code\": \"internal_error\", \"reason\": \"fixture failure\"}}"
            ),
        ])
        let verifier = PairingVerifier(transport: transport, store: store)
        do {
            _ = try await verifier.verify(
                serverText: "https://new.example.test",
                token: "good-token"
            )
            XCTFail("expected summary failure")
        } catch let error as ConductorAPIError {
            XCTAssertEqual(
                error,
                .server(status: 500, code: "internal_error", message: "fixture failure")
            )
        }
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertEqual(try store.load(), old)
    }

    func testEmptyTokenIsAcceptedWhenServerDoesNotRequireAuth() async throws {
        let store = InMemoryCredentialStore()
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": false, \"authenticated\": true}"),
            jsonResponse(200, Fixtures.mobileSummaryJSON),
        ])
        let verifier = PairingVerifier(transport: transport, store: store)
        let outcome = try await verifier.verify(
            serverText: "https://conductor.example.test",
            token: ""
        )

        guard case .connected(_, let credentials) = outcome else {
            return XCTFail("expected connected, got \(outcome)")
        }
        XCTAssertEqual(credentials.token, "")
        XCTAssertEqual(try store.load(), credentials)
        XCTAssertEqual(transport.requests.count, 2)
        for request in transport.requests {
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        }
    }

    func testBlankTokenReusesStoredTokenOnlyForSameOrigin() async throws {
        let sameOriginCredentials = ServerCredentials(
            serverURL: try ServerURL("https://same.example.test"),
            token: "stored-token"
        )
        let sameOriginStore = InMemoryCredentialStore(credentials: sameOriginCredentials)
        let sameOriginTransport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": true, \"authenticated\": true}"),
            jsonResponse(200, Fixtures.mobileSummaryJSON),
        ])
        let sameOriginVerifier = PairingVerifier(
            transport: sameOriginTransport,
            store: sameOriginStore
        )
        let sameOriginOutcome = try await sameOriginVerifier.verify(
            serverText: "https://same.example.test",
            token: "   "
        )
        guard case .connected(_, let sameOriginSaved) = sameOriginOutcome else {
            return XCTFail("expected connected, got \(sameOriginOutcome)")
        }
        XCTAssertEqual(sameOriginSaved.token, "stored-token")
        XCTAssertEqual(sameOriginTransport.requests.count, 2)
        for request in sameOriginTransport.requests {
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer stored-token")
        }

        let otherOriginCredentials = ServerCredentials(
            serverURL: try ServerURL("https://other.example.test"),
            token: "stored-token"
        )
        let otherOriginStore = InMemoryCredentialStore(credentials: otherOriginCredentials)
        let otherOriginTransport = StubTransport(httpResponses: [
            jsonResponse(200, "{\"auth_required\": false, \"authenticated\": true}"),
            jsonResponse(200, Fixtures.mobileSummaryJSON),
        ])
        let otherOriginVerifier = PairingVerifier(
            transport: otherOriginTransport,
            store: otherOriginStore
        )
        let otherOriginOutcome = try await otherOriginVerifier.verify(
            serverText: "https://new.example.test",
            token: ""
        )
        guard case .connected(_, let otherOriginSaved) = otherOriginOutcome else {
            return XCTFail("expected connected, got \(otherOriginOutcome)")
        }
        XCTAssertEqual(otherOriginSaved.token, "")
        XCTAssertEqual(otherOriginSaved.serverURL.origin, "https://new.example.test")
        XCTAssertEqual(otherOriginTransport.requests.count, 2)
        for request in otherOriginTransport.requests {
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        }
    }

    func testVerifyDoesNotSaveCredentialsWhenCancelled() async throws {
        let old = try oldCredentials()
        let store = InMemoryCredentialStore(credentials: old)
        let transport = StubTransport(responses: [
            .success(jsonResponse(200, "{\"auth_required\": true, \"authenticated\": true}")),
            .failure(URLError(.cancelled)),
        ])
        let verifier = PairingVerifier(transport: transport, store: store)
        do {
            _ = try await verifier.verify(
                serverText: "https://new.example.test",
                token: "good-token"
            )
            XCTFail("expected CancellationError")
        } catch is CancellationError {
            // expected
        }
        XCTAssertEqual(try store.load(), old)
    }
}
