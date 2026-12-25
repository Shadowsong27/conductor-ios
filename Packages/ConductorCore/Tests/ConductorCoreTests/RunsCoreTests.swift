import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ConductorCore

final class RunsCoreTests: XCTestCase {
    private typealias JSONResult = Result<(Int, String), any Error>

    private func credentials(
        origin: String,
        token: String = "fixture-token"
    ) throws -> ServerCredentials {
        ServerCredentials(serverURL: try ServerURL(origin), token: token)
    }

    private func runJSON(
        identifier: String,
        running: Bool = false,
        escalated: Bool = false,
        needsInput: Bool = false,
        startedAt: String? = nil,
        finishedAt: String? = nil,
        status: String? = nil
    ) -> String {
        var fields: [String] = [
            "\"issue_identifier\": \"\(identifier)\"",
            "\"running\": \(running)",
        ]
        if escalated {
            fields.append("\"escalated\": true")
        }
        if needsInput {
            fields.append("\"needs_input\": {\"count\": 1, \"reason\": \"question\"}")
        }
        if let startedAt {
            fields.append("\"started_at\": \"\(startedAt)\"")
        }
        if let finishedAt {
            fields.append("\"finished_at\": \"\(finishedAt)\"")
        }
        if let status {
            fields.append("\"status\": \"\(status)\"")
        }
        return "{\(fields.joined(separator: ", "))}"
    }

    private func runsDocumentJSON(_ rows: [String]) -> String {
        "{\"window\": \"24h\", \"runs\": [\(rows.joined(separator: ", "))]}"
    }

    @MainActor
    private func respond(
        transport: ControlledTransport,
        startCount: Int,
        _ responses: [String: JSONResult]
    ) async -> Int {
        let expected = responses.count
        let requests = await transport.waitForRequestCount(startCount + expected)
        for index in startCount..<(startCount + expected) {
            let path = requests[index].url?.path ?? ""
            guard let response = responses[path] else {
                XCTFail("unexpected request path \(path)")
                continue
            }
            switch response {
            case .success(let (status, json)):
                XCTAssertTrue(
                    transport.respondJSON(at: index, status: status, json),
                    "could not respond at index \(index)"
                )
            case .failure(let error):
                XCTAssertTrue(
                    transport.fail(at: index, with: error),
                    "could not fail at index \(index)"
                )
            }
        }
        return startCount + expected
    }

    @MainActor
    private func respondReload(
        transport: ControlledTransport,
        from startCount: Int,
        runs: JSONResult = .success((200, Fixtures.runsDocumentJSON)),
        state: JSONResult = .success((200, Fixtures.daemonStateJSON))
    ) async -> Int {
        await respond(transport: transport, startCount: startCount, [
            "/api/v1/runs": runs,
            "/api/v1/state": state,
        ])
    }

    @MainActor
    private func reload(
        core: RunsCore,
        transport: ControlledTransport,
        from startCount: Int,
        runs: JSONResult = .success((200, Fixtures.runsDocumentJSON)),
        state: JSONResult = .success((200, Fixtures.daemonStateJSON))
    ) async -> Int {
        let task = Task { await core.reload() }
        let next = await respondReload(
            transport: transport,
            from: startCount,
            runs: runs,
            state: state
        )
        await task.value
        return next
    }

    @MainActor
    private func settle(_ turns: Int = 30) async {
        for _ in 0..<turns {
            await Task.yield()
        }
    }

    @MainActor
    func testReloadSortsThreeSectionsAndAppliesDaemonState() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://runs.example.test")
        )
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        let document = runsDocumentJSON([
            runJSON(
                identifier: "HARN-1",
                running: true,
                escalated: true,
                startedAt: "2026-01-02T03:00:00Z"
            ),
            runJSON(
                identifier: "HARN-2",
                running: true,
                needsInput: true,
                startedAt: "2026-01-02T02:00:00Z"
            ),
            runJSON(
                identifier: "HARN-3",
                running: true,
                startedAt: "2026-01-02T03:05:00Z"
            ),
            runJSON(
                identifier: "HARN-4",
                running: true,
                startedAt: "2026-01-02T03:10:00Z"
            ),
            runJSON(
                identifier: "HARN-5",
                finishedAt: "2026-01-02T01:00:00Z"
            ),
            runJSON(
                identifier: "HARN-6",
                finishedAt: "2026-01-02T02:00:00Z"
            ),
        ])

        _ = await reload(
            core: core,
            transport: transport,
            from: 0,
            runs: .success((200, document)),
            state: .success((200, Fixtures.daemonStateJSON))
        )

        XCTAssertEqual(core.state.needsYou.map(\.issueIdentifier), ["HARN-2", "HARN-1"])
        XCTAssertEqual(core.state.running.map(\.issueIdentifier), ["HARN-4", "HARN-3"])
        XCTAssertEqual(core.state.recent.map(\.issueIdentifier), ["HARN-6", "HARN-5"])
        XCTAssertTrue(core.state.paused)
        XCTAssertEqual(core.state.pausedReason, "maintenance window")
        XCTAssertEqual(core.state.serviceHealth.count, 5)
        XCTAssertEqual(core.state.serviceHealth.first?.status, .ok)
        XCTAssertTrue(core.state.serviceHealthLoaded)
        XCTAssertEqual(core.state.credentialsRevision, 0)
        XCTAssertNil(core.state.error)
        XCTAssertTrue(core.state.hasLoaded)
        XCTAssertFalse(core.state.isLoading)
    }

    @MainActor
    func testPartialReloadFailureKeepsLastValueAndShowsOneErrorLine() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://partial.example.test")
        )
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        let firstRuns = runsDocumentJSON([
            runJSON(
                identifier: "HARN-1",
                running: true,
                startedAt: "2026-01-02T03:00:00Z"
            ),
        ])
        var count = await reload(
            core: core,
            transport: transport,
            from: 0,
            runs: .success((200, firstRuns)),
            state: .success((200, Fixtures.daemonStateJSON))
        )
        XCTAssertEqual(core.state.running.map(\.issueIdentifier), ["HARN-1"])
        XCTAssertTrue(core.state.paused)
        XCTAssertEqual(core.state.serviceHealth.count, 5)
        XCTAssertTrue(core.state.serviceHealthLoaded)

        let secondRuns = runsDocumentJSON([
            runJSON(
                identifier: "HARN-2",
                running: true,
                startedAt: "2026-01-02T04:00:00Z"
            ),
        ])
        count = await reload(
            core: core,
            transport: transport,
            from: count,
            runs: .success((200, secondRuns)),
            state: .failure(URLError(.notConnectedToInternet))
        )
        let expectedError = AppSessionCore.message(
            for: ConductorAPIError.transport(.notConnectedToInternet)
        )
        XCTAssertEqual(core.state.running.map(\.issueIdentifier), ["HARN-2"])
        XCTAssertTrue(core.state.paused)
        XCTAssertEqual(core.state.pausedReason, "maintenance window")
        XCTAssertEqual(core.state.serviceHealth.count, 5)
        XCTAssertTrue(core.state.serviceHealthLoaded)
        XCTAssertEqual(core.state.error, expectedError)

        let clearedState = "{\"paused\": false, \"service_health\": []}"
        _ = await reload(
            core: core,
            transport: transport,
            from: count,
            runs: .failure(URLError(.notConnectedToInternet)),
            state: .success((200, clearedState))
        )
        XCTAssertEqual(core.state.running.map(\.issueIdentifier), ["HARN-2"])
        XCTAssertFalse(core.state.paused)
        XCTAssertNil(core.state.pausedReason)
        XCTAssertTrue(core.state.serviceHealth.isEmpty)
        XCTAssertTrue(core.state.serviceHealthLoaded)
        XCTAssertEqual(core.state.error, expectedError)
    }

    @MainActor
    func testFailedStateFetchLeavesServiceHealthUnread() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://state-unread.example.test")
        )
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        let count = await reload(
            core: core,
            transport: transport,
            from: 0,
            runs: .success((200, Fixtures.runsDocumentJSON)),
            state: .failure(URLError(.notConnectedToInternet))
        )
        XCTAssertFalse(core.state.serviceHealthLoaded)
        XCTAssertTrue(core.state.serviceHealth.isEmpty)
        XCTAssertEqual(
            core.state.error,
            AppSessionCore.message(for: ConductorAPIError.transport(.notConnectedToInternet))
        )

        _ = await reload(
            core: core,
            transport: transport,
            from: count,
            runs: .success((200, Fixtures.runsDocumentJSON)),
            state: .success((200, Fixtures.daemonStateJSON))
        )
        XCTAssertTrue(core.state.serviceHealthLoaded)
        XCTAssertEqual(core.state.serviceHealth.count, 5)
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testCredentialsChangedBumpsRevisionOnlyWhenCredentialsChange() async throws {
        let old = try credentials(origin: "https://revision-old.example.test")
        let new = try credentials(origin: "https://revision-new.example.test", token: "new-token")
        let third = try credentials(origin: "https://revision-third.example.test", token: "third-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        core.credentialsChanged()
        XCTAssertEqual(core.state.credentialsRevision, 0)

        try store.save(new)
        core.credentialsChanged()
        XCTAssertEqual(core.state.credentialsRevision, 1)
        XCTAssertEqual(core.state.credentials, new)
        XCTAssertFalse(core.state.hasLoaded)
        XCTAssertFalse(core.state.serviceHealthLoaded)

        core.credentialsChanged()
        XCTAssertEqual(core.state.credentialsRevision, 1)

        try store.save(third)
        _ = await reload(core: core, transport: transport, from: 0)
        XCTAssertEqual(core.state.credentialsRevision, 2)
        XCTAssertEqual(core.state.credentials, third)
        XCTAssertTrue(core.state.serviceHealthLoaded)
    }

    @MainActor
    func testCredentialChangeDropsLateAnswerAndClearsLists() async throws {
        let old = try credentials(origin: "https://old.example.test", token: "old-token")
        let new = try credentials(origin: "https://new.example.test", token: "new-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        let firstRuns = runsDocumentJSON([
            runJSON(
                identifier: "HARN-1",
                running: true,
                startedAt: "2026-01-02T03:00:00Z"
            ),
        ])
        let count = await reload(
            core: core,
            transport: transport,
            from: 0,
            runs: .success((200, firstRuns)),
            state: .success((200, Fixtures.daemonStateJSON))
        )
        XCTAssertEqual(core.state.running.count, 1)

        let task = Task { await core.reload() }
        let requests = await transport.waitForRequestCount(count + 2)
        XCTAssertEqual(
            requests[count].value(forHTTPHeaderField: "Authorization"),
            "Bearer old-token"
        )
        try store.save(new)
        _ = await respondReload(
            transport: transport,
            from: count,
            runs: .success((200, firstRuns)),
            state: .success((200, Fixtures.daemonStateJSON))
        )
        await task.value

        XCTAssertEqual(core.state.credentials, new)
        XCTAssertEqual(core.state.credentialsRevision, 1)
        XCTAssertTrue(core.state.needsYou.isEmpty)
        XCTAssertTrue(core.state.running.isEmpty)
        XCTAssertTrue(core.state.recent.isEmpty)
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.paused)
        XCTAssertTrue(core.state.serviceHealth.isEmpty)
        XCTAssertFalse(core.state.serviceHealthLoaded)
    }

    @MainActor
    func testStopAndHandOverReloadAndReturnResultTexts() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://actions.example.test")
        )
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        let stopTask = Task { await core.stop(identifier: "HARN-1") }
        var count = await respond(transport: transport, startCount: 0, [
            "/api/v1/runs/HARN-1/stop": .success((200, Fixtures.stopRunResultJSON)),
        ])
        XCTAssertEqual(transport.requests[0].httpMethod, "POST")
        XCTAssertEqual(transport.requests[0].url?.path, "/api/v1/runs/HARN-1/stop")
        XCTAssertEqual(
            transport.requests[0].value(forHTTPHeaderField: "X-Actor-Kind"),
            "human"
        )
        count = await respondReload(transport: transport, from: count)
        let stopMessage = await stopTask.value
        XCTAssertEqual(stopMessage, "Stopped HARN-1. The item is held in the Inbox.")
        XCTAssertEqual(core.state.actionMessage, stopMessage)
        XCTAssertFalse(core.state.actionIsError)

        let handOverTask = Task { await core.handOver(identifier: "HARN-1") }
        count = await respond(transport: transport, startCount: count, [
            "/api/v1/runs/HARN-1/hand-over": .success((202, Fixtures.runHandOverResultJSON)),
        ])
        XCTAssertEqual(transport.requests[count - 1].httpMethod, "POST")
        XCTAssertEqual(
            transport.requests[count - 1].url?.path,
            "/api/v1/runs/HARN-1/hand-over"
        )
        count = await respondReload(transport: transport, from: count)
        let handOverMessage = await handOverTask.value
        XCTAssertEqual(handOverMessage, "Handed HARN-1 over. It restarts on another host.")
        XCTAssertEqual(core.state.actionMessage, handOverMessage)
        XCTAssertFalse(core.state.actionIsError)
    }

    @MainActor
    func testActionErrorsMap404Reload409MessageAndServerError() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://errors.example.test")
        )
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        let notFoundTask = Task { await core.stop(identifier: "HARN-1") }
        var count = await respond(transport: transport, startCount: 0, [
            "/api/v1/runs/HARN-1/stop": .success(
                (404, "{\"detail\": \"no live run for work item HARN-1\"}")
            ),
        ])
        count = await respondReload(transport: transport, from: count)
        let notFound = await notFoundTask.value
        XCTAssertEqual(notFound, "HARN-1 has no live run any more.")
        XCTAssertEqual(core.state.actionMessage, notFound)
        XCTAssertTrue(core.state.actionIsError)

        let conflictTask = Task { await core.handOver(identifier: "HARN-1") }
        count = await respond(transport: transport, startCount: count, [
            "/api/v1/runs/HARN-1/hand-over": .success(
                (
                    409,
                    "{\"detail\": {\"code\": \"not_placeable\", \"message\": \"this run cannot move to another host\"}}"
                )
            ),
        ])
        let conflict = await conflictTask.value
        XCTAssertEqual(conflict, "this run cannot move to another host")
        XCTAssertEqual(core.state.actionMessage, "this run cannot move to another host")
        XCTAssertTrue(core.state.actionIsError)
        await settle()
        XCTAssertEqual(transport.requests.count, count)

        let serverErrorTask = Task { await core.stop(identifier: "HARN-1") }
        count = await respond(transport: transport, startCount: count, [
            "/api/v1/runs/HARN-1/stop": .success((500, "{}")),
        ])
        let serverError = await serverErrorTask.value
        let expected = AppSessionCore.message(
            for: ConductorAPIError.server(status: 500, code: nil, message: nil)
        )
        XCTAssertEqual(expected, "Server error 500.")
        XCTAssertEqual(serverError, expected)
        XCTAssertEqual(core.state.actionMessage, expected)
        XCTAssertTrue(core.state.actionIsError)
        await settle()
        XCTAssertEqual(transport.requests.count, count)
    }

    @MainActor
    func testSecondActionWhileInFlightSendsOnlyOnePOST() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://inflight.example.test")
        )
        let transport = ControlledTransport()
        let core = RunsCore(store: store, transport: transport)

        let firstStop = Task { await core.stop(identifier: "HARN-1") }
        let stopRequests = await transport.waitForRequestCount(1)
        XCTAssertEqual(stopRequests[0].url?.path, "/api/v1/runs/HARN-1/stop")
        let secondStop = await core.stop(identifier: "HARN-1")
        XCTAssertNil(secondStop)
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertTrue(transport.respondJSON(at: 0, Fixtures.stopRunResultJSON))
        var count = await respondReload(transport: transport, from: 1)
        _ = await firstStop.value

        let firstHandOver = Task { await core.handOver(identifier: "HARN-1") }
        let handOverRequests = await transport.waitForRequestCount(count + 1)
        XCTAssertEqual(
            handOverRequests[count].url?.path,
            "/api/v1/runs/HARN-1/hand-over"
        )
        let secondHandOver = await core.handOver(identifier: "HARN-1")
        XCTAssertNil(secondHandOver)
        XCTAssertEqual(transport.requests.count, count + 1)
        XCTAssertTrue(
            transport.respondJSON(at: count, status: 202, Fixtures.runHandOverResultJSON)
        )
        count += 1
        count = await respondReload(transport: transport, from: count)
        _ = await firstHandOver.value
        XCTAssertEqual(count, transport.requests.count)
    }
}
