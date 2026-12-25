import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ConductorCore

final class SessionInboxCoreTests: XCTestCase {
    private func credentials(
        origin: String,
        token: String = "fixture-token"
    ) throws -> ServerCredentials {
        ServerCredentials(serverURL: try ServerURL(origin), token: token)
    }

    private func requestIndices(
        in requests: [URLRequest],
        range: Range<Int>
    ) throws -> (conductor: Int, external: Int) {
        var conductor: Int?
        var external: Int?
        for index in range {
            let path = requests[index].url?.path ?? ""
            if path == "/api/v1/terminals" {
                conductor = index
            }
            if path == "/api/v1/terminals/external" {
                external = index
            }
        }
        return (try XCTUnwrap(conductor), try XCTUnwrap(external))
    }

    @MainActor
    private func loadBoth(
        core: SessionInboxCore,
        transport: ControlledTransport,
        startCount: Int
    ) async throws {
        let load = Task { await core.load() }
        let requests = await transport.waitForRequestCount(startCount + 2)
        let indices = try requestIndices(
            in: requests,
            range: startCount..<(startCount + 2)
        )
        XCTAssertTrue(transport.respondJSON(at: indices.conductor, Fixtures.terminalListJSON))
        XCTAssertTrue(transport.respondJSON(at: indices.external, Fixtures.externalListJSON))
        await load.value
    }

    private func makeConductorRecord(attachedClients: Int) -> TerminalRecord {
        TerminalRecord(
            id: "conductor-\(attachedClients)",
            tmuxSession: "conductor-\(attachedClients)",
            label: "Conductor \\(attachedClients)",
            preset: .claude,
            cwd: "/srv/fixture",
            worktreePath: nil,
            repoID: nil,
            createdAt: Date(timeIntervalSince1970: 0),
            external: false,
            status: .running,
            exitStatus: nil,
            attachedClients: attachedClients,
            agentState: .working,
            paneCommand: nil,
            lastActivityAt: nil,
            attentionReason: nil
        )
    }

    private func makeExternalTerminal(
        name: String,
        attachedClients: Int
    ) -> ExternalTerminal {
        ExternalTerminal(
            name: name,
            createdAt: Date(timeIntervalSince1970: 0),
            windows: 1,
            attachedClients: attachedClients,
            agentState: .working,
            paneCommand: nil,
            lastActivityAt: nil,
            attentionReason: nil
        )
    }

    @MainActor
    func testLoadBothListsThenExternalFailureKeepsRowsAndShowsOneError() async throws {
        let store = InMemoryCredentialStore(credentials: try credentials(origin: "https://inbox.example.test"))
        let transport = ControlledTransport()
        let core = SessionInboxCore(store: store, transport: transport)

        try await loadBoth(core: core, transport: transport, startCount: 0)
        XCTAssertEqual(
            core.state.sessions.map(\.id),
            ["external:fixture-external", "conductor:a1b2c3d4"]
        )
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.isLoading)
        XCTAssertTrue(core.state.hasLoaded)

        let reload = Task { await core.load() }
        let requests = await transport.waitForRequestCount(4)
        let indices = try requestIndices(in: requests, range: 2..<4)
        XCTAssertTrue(transport.respondJSON(at: indices.conductor, Fixtures.terminalListJSON))
        XCTAssertTrue(transport.fail(at: indices.external, with: URLError(.notConnectedToInternet)))
        await reload.value

        XCTAssertEqual(
            core.state.sessions.map(\.id),
            ["external:fixture-external", "conductor:a1b2c3d4"]
        )
        XCTAssertEqual(
            core.state.error,
            AppSessionCore.message(for: ConductorAPIError.transport(.notConnectedToInternet))
        )
        XCTAssertEqual(
            core.state.error,
            "Cannot reach this server. Check the address and your connection."
        )
        XCTAssertFalse(core.state.isLoading)
    }

    func testFirstModeUsesAttachedClientsAndTargetHoldsIDOrName() {
        let conductorNoAttached = InboxSession(conductor: makeConductorRecord(attachedClients: 0))
        let conductorAttached = InboxSession(conductor: makeConductorRecord(attachedClients: 2))
        let externalNoAttached = InboxSession(
            external: makeExternalTerminal(name: "external-zero", attachedClients: 0)
        )
        let externalAttached = InboxSession(
            external: makeExternalTerminal(name: "external/slash name", attachedClients: 2)
        )

        XCTAssertEqual(conductorNoAttached.attachedClients, 0)
        XCTAssertEqual(conductorNoAttached.initialMode, .fit)
        XCTAssertEqual(conductorNoAttached.target, .conductor(id: "conductor-0"))

        XCTAssertEqual(conductorAttached.attachedClients, 2)
        XCTAssertEqual(conductorAttached.initialMode, .peek)
        XCTAssertEqual(conductorAttached.target, .conductor(id: "conductor-2"))

        XCTAssertEqual(externalNoAttached.attachedClients, 0)
        XCTAssertEqual(externalNoAttached.initialMode, .fit)
        XCTAssertEqual(externalNoAttached.target, .external(name: "external-zero"))

        XCTAssertEqual(externalAttached.attachedClients, 2)
        XCTAssertEqual(externalAttached.initialMode, .peek)
        XCTAssertEqual(externalAttached.target, .external(name: "external/slash name"))
    }

    @MainActor
    func testCredentialChangeDropsLateAnswerAndClearsOldRows() async throws {
        let old = try credentials(origin: "https://old.example.test", token: "old-token")
        let new = try credentials(origin: "https://new.example.test", token: "new-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = SessionInboxCore(store: store, transport: transport)

        try await loadBoth(core: core, transport: transport, startCount: 0)
        XCTAssertEqual(core.state.sessions.count, 2)
        XCTAssertEqual(core.state.credentials, old)

        let refresh = Task { await core.load() }
        _ = await transport.waitForRequestCount(4)
        try store.save(new)

        let requests = transport.requests
        let indices = try requestIndices(in: requests, range: 2..<4)
        XCTAssertEqual(requests[2].value(forHTTPHeaderField: "Authorization"), "Bearer old-token")
        XCTAssertTrue(transport.respondJSON(at: indices.conductor, Fixtures.terminalListJSON))
        XCTAssertTrue(transport.respondJSON(at: indices.external, Fixtures.externalListJSON))
        await refresh.value

        XCTAssertEqual(core.state.credentials, new)
        XCTAssertTrue(core.state.sessions.isEmpty)
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.isLoading)
        XCTAssertTrue(core.state.hasLoaded)
    }

    @MainActor
    func testStopReloadsOnSuccessAnd404AndKeepsRowOn502() async throws {
        let store = InMemoryCredentialStore(credentials: try credentials(origin: "https://stop.example.test"))
        let transport = ControlledTransport()
        let core = SessionInboxCore(store: store, transport: transport)
        try await loadBoth(core: core, transport: transport, startCount: 0)

        let successStop = Task { await core.stop(id: "a1b2c3d4") }
        let afterDelete = await transport.waitForRequestCount(3)
        XCTAssertEqual(afterDelete[2].httpMethod, "DELETE")
        XCTAssertEqual(afterDelete[2].url?.path, "/api/v1/terminals/a1b2c3d4")
        XCTAssertTrue(transport.respondJSON(at: 2, "{\"stopped\": true}"))

        let reloadRequests = await transport.waitForRequestCount(5)
        let reloadIndices = try requestIndices(in: reloadRequests, range: 3..<5)
        XCTAssertTrue(transport.respondJSON(at: reloadIndices.conductor, Fixtures.terminalListJSON))
        XCTAssertTrue(transport.respondJSON(at: reloadIndices.external, Fixtures.externalListJSON))
        await successStop.value
        XCTAssertNil(core.state.error)
        XCTAssertEqual(core.state.sessions.count, 2)
        XCTAssertFalse(core.state.isLoading)

        let notFoundStop = Task { await core.stop(id: "a1b2c3d4") }
        _ = await transport.waitForRequestCount(6)
        XCTAssertTrue(
            transport.respondJSON(
                at: 5,
                status: 404,
                "{\"detail\":{\"code\":\"unknown_terminal\",\"reason\":\"gone\"}}"
            )
        )
        let secondReload = await transport.waitForRequestCount(8)
        let secondIndices = try requestIndices(in: secondReload, range: 6..<8)
        XCTAssertTrue(transport.respondJSON(at: secondIndices.conductor, Fixtures.terminalListJSON))
        XCTAssertTrue(transport.respondJSON(at: secondIndices.external, Fixtures.externalListJSON))
        await notFoundStop.value
        XCTAssertNil(core.state.error)
        XCTAssertEqual(core.state.sessions.count, 2)
        XCTAssertFalse(core.state.isLoading)

        let failedStop = Task { await core.stop(id: "a1b2c3d4") }
        _ = await transport.waitForRequestCount(9)
        XCTAssertTrue(
            transport.respondJSON(
                at: 8,
                status: 502,
                "{\"code\":\"upstream_down\",\"error\":\"fixture reason\"}"
            )
        )
        await failedStop.value
        XCTAssertEqual(transport.requests.count, 9)
        XCTAssertEqual(core.state.sessions.count, 2)
        XCTAssertEqual(
            core.state.error,
            AppSessionCore.message(
                for: ConductorAPIError.server(
                    status: 502,
                    code: "upstream_down",
                    message: "fixture reason"
                )
            )
        )
        XCTAssertEqual(core.state.error, "Server error 502: fixture reason.")
    }

    @MainActor
    func testCreateValidatesLabelAndFolderAndOmitsEmptyFields() async throws {
        let store = InMemoryCredentialStore(credentials: try credentials(origin: "https://create.example.test"))
        let transport = StubTransport(httpResponses: [
            jsonResponse(201, Fixtures.terminalRecordJSON),
        ])
        let core = SessionInboxCore(store: store, transport: transport)

        let invalidCases: [(TerminalPreset, String, String, String)] = [
            (
                .claude,
                String(repeating: "a", count: 65),
                "/srv/fixture",
                SessionInboxError.invalidLabel.errorDescription ?? ""
            ),
            (
                .claude,
                "bad!",
                "/srv/fixture",
                SessionInboxError.invalidLabel.errorDescription ?? ""
            ),
            (
                .claude,
                "valid label",
                "relative/folder",
                SessionInboxError.invalidCwd.errorDescription ?? ""
            ),
        ]
        for (preset, label, cwd, expectedText) in invalidCases {
            do {
                _ = try await core.create(preset: preset, label: label, cwd: cwd)
                XCTFail("expected validation failure for label \\(label) and cwd \\(cwd)")
            } catch {
                XCTAssertEqual(AppSessionCore.message(for: error), expectedText)
            }
        }
        XCTAssertTrue(transport.requests.isEmpty)

        let created = try await core.create(preset: .shell, label: "", cwd: "")
        XCTAssertEqual(created.id, "a1b2c3d4")
        XCTAssertEqual(transport.requests.count, 1)
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.path, "/api/v1/terminals")
        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["preset"])
        XCTAssertEqual(object["preset"] as? String, "shell")
    }
}
