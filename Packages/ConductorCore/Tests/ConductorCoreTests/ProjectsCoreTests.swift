import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ConductorCore

final class ProjectsCoreTests: XCTestCase {
    private func credentials(
        origin: String,
        token: String = "fixture-token"
    ) throws -> ServerCredentials {
        ServerCredentials(serverURL: try ServerURL(origin), token: token)
    }

    private func projectJSON(id: String, key: String?, title: String, rank: Int) -> String {
        let keyField = key.map { "\"key\": \"\($0)\", " } ?? "\"key\": null, "
        return """
        {"id": "\(id)", "level": "project", \(keyField)"title": "\(title)", "rank": \(rank), "status": "running"}
        """
    }

    private func epicJSON(id: String, key: String, title: String, rank: Int, status: String) -> String {
        """
        {"id": "\(id)", "level": "epic", "key": "\(key)", "title": "\(title)", "rank": \(rank), "status": "\(status)"}
        """
    }

    private func itemsJSON(_ items: [String]) -> String {
        "{\"items\": [\(items.joined(separator: ", "))], \"total\": \(items.count)}"
    }

    @MainActor
    private func waitUntil(
        timeout: Int = 2000,
        _ condition: @MainActor () -> Bool
    ) async {
        for _ in 0..<timeout {
            if condition() {
                return
            }
            await Task.yield()
        }
        XCTFail("condition not met before timeout")
    }

    @MainActor
    func testReloadProjectsSortsByTitleCaseInsensitively() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://projects.example.test")
        )
        let transport = ControlledTransport()
        let core = ProjectsCore(store: store, transport: transport)

        let task = Task { await core.reloadProjects() }
        let requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(requests[0].httpMethod, "GET")
        XCTAssertEqual(requests[0].url?.path, "/api/tracker/v1/projects")
        let body = "[" + [
            projectJSON(id: "p-beta", key: "BET", title: "Beta", rank: 2),
            projectJSON(id: "p-alpha", key: "ALP", title: "alpha", rank: 1),
            projectJSON(id: "p-gamma", key: nil, title: "Gamma", rank: 3),
        ].joined(separator: ", ") + "]"
        XCTAssertTrue(transport.respondJSON(at: 0, body))
        await task.value

        XCTAssertEqual(core.state.projects.map(\.title), ["alpha", "Beta", "Gamma"])
        XCTAssertEqual(core.state.projects.map(\.key), ["ALP", "BET", nil])
        XCTAssertTrue(core.state.hasLoadedProjects)
        XCTAssertFalse(core.state.isLoadingProjects)
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testLoadEpicsSplitsOpenAndClosedAndKeepsLastOnFailure() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://epics.example.test")
        )
        let transport = ControlledTransport()
        let core = ProjectsCore(store: store, transport: transport)

        let items = itemsJSON([
            epicJSON(id: "e3", key: "FIX-3", title: "Third open", rank: 3, status: "running"),
            epicJSON(id: "e1", key: "FIX-1", title: "First open", rank: 1, status: "waiting_on_you"),
            epicJSON(id: "e2", key: "FIX-2", title: "Done epic", rank: 2, status: "done"),
            epicJSON(id: "e4", key: "FIX-4", title: "Cancelled epic", rank: 4, status: "cancelled"),
        ])

        let task = Task { await core.loadEpics(projectID: "proj-1") }
        let requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(
            requests[0].url?.path,
            "/api/tracker/v1/projects/proj-1/items"
        )
        XCTAssertTrue(transport.respondJSON(at: 0, items))
        await task.value

        let loaded = try XCTUnwrap(core.state.epics["proj-1"])
        XCTAssertEqual(loaded.open.map(\.id), ["e1", "e3"])
        XCTAssertEqual(loaded.closed.map(\.id), ["e2", "e4"])
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.loadingEpics.contains("proj-1"))

        let failingTask = Task { await core.loadEpics(projectID: "proj-1") }
        let failingRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(
            failingRequests[1].url?.path,
            "/api/tracker/v1/projects/proj-1/items"
        )
        XCTAssertTrue(transport.fail(at: 1, with: URLError(.notConnectedToInternet)))
        await failingTask.value

        let kept = try XCTUnwrap(core.state.epics["proj-1"])
        XCTAssertEqual(kept.open.map(\.id), ["e1", "e3"])
        XCTAssertEqual(kept.closed.map(\.id), ["e2", "e4"])
        XCTAssertEqual(
            core.state.epicErrors["proj-1"],
            AppSessionCore.message(for: ConductorAPIError.transport(.notConnectedToInternet))
        )
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.loadingEpics.contains("proj-1"))
    }

    @MainActor
    func testCancelledProjectsLoadKeepsHasLoadedFalse() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://projects-cancel.example.test")
        )
        let transport = ControlledTransport()
        let core = ProjectsCore(store: store, transport: transport)

        let task = Task { await core.reloadProjects() }
        let requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(requests[0].url?.path, "/api/tracker/v1/projects")
        XCTAssertTrue(core.state.isLoadingProjects)
        XCTAssertTrue(transport.fail(at: 0, with: CancellationError()))
        await task.value

        XCTAssertFalse(core.state.hasLoadedProjects)
        XCTAssertFalse(core.state.isLoadingProjects)
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testEpicFailureIsIsolatedPerProject() async throws {
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://epic-errors.example.test")
        )
        let transport = ControlledTransport()
        let core = ProjectsCore(store: store, transport: transport)

        let bItems = itemsJSON([
            epicJSON(id: "eb1", key: "B-1", title: "B open", rank: 1, status: "running"),
        ])
        let bTask = Task { await core.loadEpics(projectID: "proj-b") }
        let bRequests = await transport.waitForRequestCount(1)
        XCTAssertEqual(bRequests[0].url?.path, "/api/tracker/v1/projects/proj-b/items")
        XCTAssertTrue(transport.respondJSON(at: 0, bItems))
        await bTask.value

        XCTAssertEqual(core.state.epics["proj-b"]?.open.map(\.id), ["eb1"])
        XCTAssertNil(core.state.epicErrors["proj-b"])

        let aTask = Task { await core.loadEpics(projectID: "proj-a") }
        let aRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(aRequests[1].url?.path, "/api/tracker/v1/projects/proj-a/items")
        XCTAssertTrue(transport.fail(at: 1, with: URLError(.notConnectedToInternet)))
        await aTask.value

        XCTAssertNil(core.state.error)
        XCTAssertEqual(
            core.state.epicErrors["proj-a"],
            AppSessionCore.message(for: ConductorAPIError.transport(.notConnectedToInternet))
        )
        XCTAssertNil(core.state.epicErrors["proj-b"])
        XCTAssertEqual(core.state.epics["proj-b"]?.open.map(\.id), ["eb1"])
        XCTAssertNil(core.state.epics["proj-a"])

        let aItems = itemsJSON([
            epicJSON(id: "ea1", key: "A-1", title: "A open", rank: 1, status: "running"),
        ])
        let aRetry = Task { await core.loadEpics(projectID: "proj-a") }
        let retryRequests = await transport.waitForRequestCount(3)
        XCTAssertEqual(retryRequests[2].url?.path, "/api/tracker/v1/projects/proj-a/items")
        XCTAssertTrue(transport.respondJSON(at: 2, aItems))
        await aRetry.value

        XCTAssertEqual(core.state.epics["proj-a"]?.open.map(\.id), ["ea1"])
        XCTAssertNil(core.state.epicErrors["proj-a"])
        XCTAssertNil(core.state.error)

        let failingAgain = Task { await core.loadEpics(projectID: "proj-a") }
        _ = await transport.waitForRequestCount(4)
        XCTAssertTrue(transport.fail(at: 3, with: URLError(.notConnectedToInternet)))
        await failingAgain.value
        XCTAssertNotNil(core.state.epicErrors["proj-a"])

        try store.save(credentials(origin: "https://epic-errors-new.example.test", token: "new"))
        core.credentialsChanged()
        XCTAssertTrue(core.state.epicErrors.isEmpty)
        XCTAssertTrue(core.state.epics.isEmpty)
    }

    @MainActor
    func testCredentialChangeDropsLateEpicAnswer() async throws {
        let old = try credentials(origin: "https://old.example.test", token: "old-token")
        let new = try credentials(origin: "https://new.example.test", token: "new-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = ProjectsCore(store: store, transport: transport)

        let task = Task { await core.loadEpics(projectID: "proj-1") }
        let requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(
            requests[0].value(forHTTPHeaderField: "Authorization"),
            "Bearer old-token"
        )
        try store.save(new)
        let items = itemsJSON([
            epicJSON(id: "e1", key: "FIX-1", title: "First open", rank: 1, status: "running"),
        ])
        XCTAssertTrue(transport.respondJSON(at: 0, items))
        await task.value

        XCTAssertEqual(core.state.credentials, new)
        XCTAssertTrue(core.state.epics.isEmpty)
        XCTAssertNil(core.state.error)
        await waitUntil { !core.state.loadingEpics.contains("proj-1") }
    }

    @MainActor
    func testLoadEpicOverviewsStoresCountsByEpicAndKeepsEpicsOnFailure() async throws {
        let roadmapJSON = """
        {
          "epics": [
            {
              "id": "e1",
              "key": "FIX-1",
              "title": "Running epic",
              "status": "running",
              "epic_mode": "autopilot",
              "has_north_star_brief": true,
              "decision_count": 5,
              "features": [
                {"id": "f1", "status": "running"},
                {"id": "f2", "status": "running", "outcome": "done"},
                {"id": "f3", "status": "running", "outcome": "failed"}
              ]
            },
            {
              "id": "e2",
              "key": "FIX-2",
              "title": "Paused epic",
              "status": "paused",
              "epic_mode": "paused",
              "features": []
            }
          ]
        }
        """
        let transport = StubTransport(httpResponses: [
            jsonResponse(200, itemsJSON([
                epicJSON(id: "e1", key: "FIX-1", title: "Running epic", rank: 1, status: "running")
            ])),
            jsonResponse(200, roadmapJSON),
            jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"),
        ])
        let store = InMemoryCredentialStore(
            credentials: try credentials(origin: "https://overviews.example.test")
        )
        let core = ProjectsCore(store: store, transport: transport)

        await core.loadEpics(projectID: "proj-1")
        XCTAssertEqual(core.state.epics["proj-1"]?.open.map(\.id), ["e1"])
        XCTAssertNil(core.state.epicErrors["proj-1"])

        await core.loadEpicOverviews(projectID: "proj-1")
        let overviews = try XCTUnwrap(core.state.epicOverviews["proj-1"])
        let first = try XCTUnwrap(overviews["e1"])
        XCTAssertEqual(first.epicMode, .autopilot)
        XCTAssertEqual(first.running, 1)
        XCTAssertEqual(first.done, 1)
        XCTAssertEqual(first.counted, 3)
        XCTAssertEqual(first.decisionCount, 5)
        XCTAssertTrue(first.hasNorthStarBrief)
        XCTAssertEqual(overviews["e2"]?.epicMode, .paused)
        XCTAssertEqual(core.state.epics["proj-1"]?.open.map(\.id), ["e1"])
        XCTAssertNil(core.state.epicErrors["proj-1"])
        XCTAssertNil(core.state.error)

        let roadmapRequests = transport.requests.filter { request in
            request.url?.path.hasSuffix("/roadmap") == true
        }
        XCTAssertEqual(roadmapRequests.count, 1)
        XCTAssertEqual(roadmapRequests[0].httpMethod, "GET")
        XCTAssertEqual(
            roadmapRequests[0].url?.absoluteString,
            "https://overviews.example.test/api/tracker/v1/projects/proj-1/roadmap?include_closed=false"
        )

        await core.loadEpicOverviews(projectID: "proj-1")
        XCTAssertNil(core.state.epicOverviews["proj-1"])
        XCTAssertEqual(core.state.epics["proj-1"]?.open.map(\.id), ["e1"])
        XCTAssertNil(core.state.epicErrors["proj-1"])
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testCredentialChangeDropsLateEpicOverviewAnswer() async throws {
        let old = try credentials(origin: "https://old-overviews.example.test", token: "old-token")
        let new = try credentials(origin: "https://new-overviews.example.test", token: "new-token")
        let store = InMemoryCredentialStore(credentials: old)
        let transport = ControlledTransport()
        let core = ProjectsCore(store: store, transport: transport)

        let task = Task { await core.loadEpicOverviews(projectID: "proj-1") }
        let requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(
            requests[0].url?.path,
            "/api/tracker/v1/projects/proj-1/roadmap"
        )
        XCTAssertEqual(
            requests[0].value(forHTTPHeaderField: "Authorization"),
            "Bearer old-token"
        )
        try store.save(new)
        let roadmap = """
        {"epics": [{"id": "e1", "key": "FIX-1", "title": "Open", "status": "running", "epic_mode": "standard"}]}
        """
        XCTAssertTrue(transport.respondJSON(at: 0, roadmap))
        await task.value

        XCTAssertEqual(core.state.credentials, new)
        XCTAssertTrue(core.state.epicOverviews.isEmpty)
        XCTAssertNil(core.state.error)
    }
}
