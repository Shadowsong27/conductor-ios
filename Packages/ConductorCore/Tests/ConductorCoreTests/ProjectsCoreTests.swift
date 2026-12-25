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
            core.state.error,
            AppSessionCore.message(for: ConductorAPIError.transport(.notConnectedToInternet))
        )
        XCTAssertFalse(core.state.loadingEpics.contains("proj-1"))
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
}
