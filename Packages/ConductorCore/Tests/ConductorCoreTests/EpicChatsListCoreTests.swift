import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private enum ListTestFixtures {
    static func project(_ id: String, key: String, title: String, tracker: String?) -> String {
        let trackerField = tracker.map { "\"tracker\": \"\($0)\", " } ?? ""
        return "{\"id\": \"\(id)\", \"level\": \"project\", \"key\": \"\(key)\", \"title\": \"\(title)\", \(trackerField)\"status\": \"running\"}"
    }

    static func epic(
        _ id: String,
        key: String,
        mode: String,
        running: Int = 0,
        done: Int = 0,
        failed: Int = 0,
        decisions: Int = 0,
        brief: Bool = true
    ) -> String {
        var features: [String] = []
        for index in 0..<running {
            features.append("{\"id\": \"\(id)-r\(index)\", \"status\": \"running\"}")
        }
        for index in 0..<done {
            features.append("{\"id\": \"\(id)-d\(index)\", \"status\": \"running\", \"outcome\": \"done\"}")
        }
        for index in 0..<failed {
            features.append("{\"id\": \"\(id)-f\(index)\", \"status\": \"running\", \"outcome\": \"failed\"}")
        }
        return """
        {"id": "\(id)", "key": "\(key)", "title": "Epic \(key)", "status": "running", "epic_mode": "\(mode)", "has_north_star_brief": \(brief), "decision_count": \(decisions), "features": [\(features.joined(separator: ","))]}
        """
    }

    static func roadmap(_ epics: [String]) -> String {
        "{\"epics\": [\(epics.joined(separator: ","))]}"
    }
}

final class EpicChatsListCoreTests: XCTestCase {
    @MainActor
    func testTC1LoadReadsNativeProjectsRoadmapsAndOrdersRows() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatsListCore(client: client)

        let loadTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        let projectsJSON = "[" + [
            ListTestFixtures.project("p1", key: "ONE", title: "One", tracker: "native"),
            ListTestFixtures.project("p2", key: "TWO", title: "Two", tracker: "native"),
            ListTestFixtures.project("p3", key: "PLN", title: "Plane", tracker: "plane"),
        ].joined(separator: ",") + "]"
        XCTAssertTrue(transport.respondJSON(at: 0, projectsJSON))

        let requests = await transport.waitForRequestCount(3)
        let roadmapIndices = requests.indices.filter { index in
            requests[index].url?.path.hasSuffix("/roadmap") == true
        }
        XCTAssertEqual(roadmapIndices.count, 2)
        for index in roadmapIndices {
            let path = requests[index].url?.path ?? ""
            XCTAssertEqual(requests[index].httpMethod, "GET")
            XCTAssertTrue(
                requests[index].url?.query?.contains("include_closed=false") == true
            )
            if path.contains("/projects/p1/roadmap") {
                XCTAssertTrue(transport.respondJSON(
                    at: index,
                    ListTestFixtures.roadmap([
                        ListTestFixtures.epic(
                            "e-std",
                            key: "B-2",
                            mode: "standard",
                            running: 4
                        ),
                        ListTestFixtures.epic(
                            "e-paused",
                            key: "A-1",
                            mode: "paused",
                            done: 3,
                            brief: true
                        ),
                    ])
                ))
            } else {
                XCTAssertTrue(transport.respondJSON(
                    at: index,
                    ListTestFixtures.roadmap([
                        ListTestFixtures.epic(
                            "e-auto-high",
                            key: "A-9",
                            mode: "autopilot",
                            running: 4,
                            decisions: 5
                        ),
                        ListTestFixtures.epic(
                            "e-auto-low",
                            key: "C-3",
                            mode: "autopilot",
                            running: 1,
                            decisions: 1
                        ),
                    ])
                ))
            }
        }
        await loadTask.value

        XCTAssertEqual(
            core.state.rows.map(\.id),
            ["e-auto-high", "e-auto-low", "e-std", "e-paused"]
        )
        XCTAssertEqual(
            core.state.rows.map(\.mode),
            [.autopilot, .autopilot, .standard, .paused]
        )
        XCTAssertEqual(core.state.rows.first?.running, 4)
        XCTAssertEqual(core.state.rows.first?.decisions, 5)
        XCTAssertTrue(core.state.rows.first?.hasBrief == true)
        XCTAssertEqual(core.state.rows[2].running, 4)
        XCTAssertEqual(core.state.rows[3].done, 3)
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.isLoading)
        XCTAssertTrue(core.state.hasLoaded)

        let allRequests = transport.requests
        XCTAssertEqual(allRequests.count, 3)
        XCTAssertFalse(allRequests.contains { request in
            request.url?.path.contains("p3") == true
        })
    }

    @MainActor
    func testTC2FailedRoadmapKeepsOtherProjectRowsAndSetsOneError() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatsListCore(client: client)

        let loadTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        let projectsJSON = "[" + [
            ListTestFixtures.project("p1", key: "ONE", title: "One", tracker: "native"),
            ListTestFixtures.project("p2", key: "TWO", title: "Two", tracker: "native"),
        ].joined(separator: ",") + "]"
        XCTAssertTrue(transport.respondJSON(at: 0, projectsJSON))

        let requests = await transport.waitForRequestCount(3)
        let roadmapIndices = requests.indices.filter { index in
            requests[index].url?.path.hasSuffix("/roadmap") == true
        }
        XCTAssertEqual(roadmapIndices.count, 2)
        for index in roadmapIndices {
            let path = requests[index].url?.path ?? ""
            if path.contains("/projects/p1/roadmap") {
                XCTAssertTrue(transport.respondJSON(
                    at: index,
                    status: 500,
                    "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
                ))
            } else {
                XCTAssertTrue(transport.respondJSON(
                    at: index,
                    ListTestFixtures.roadmap([
                        ListTestFixtures.epic(
                            "e2",
                            key: "TWO-1",
                            mode: "autopilot",
                            running: 1
                        )
                    ])
                ))
            }
        }
        await loadTask.value

        XCTAssertEqual(core.state.rows.map(\.id), ["e2"])
        XCTAssertEqual(
            core.state.error,
            AppSessionCore.message(
                for: ConductorAPIError.server(status: 500, code: "boom", message: "bad")
            )
        )
        XCTAssertFalse(core.state.isLoading)
        XCTAssertTrue(core.state.hasLoaded)
    }

    @MainActor
    func testTC3LoadReplyTimeSkipsPausedAndIgnoresFailure() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatsListCore(client: client)

        let loadTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            "[" + ListTestFixtures.project("p1", key: "ONE", title: "One", tracker: "native") + "]"
        ))
        let requests = await transport.waitForRequestCount(2)
        XCTAssertEqual(
            requests[1].url?.path,
            "/api/tracker/v1/projects/p1/roadmap"
        )
        XCTAssertTrue(transport.respondJSON(
            at: 1,
            ListTestFixtures.roadmap([
                ListTestFixtures.epic("e1", key: "ONE-1", mode: "autopilot", running: 1),
                ListTestFixtures.epic("e2", key: "ONE-2", mode: "paused", done: 1, brief: false),
                ListTestFixtures.epic("e3", key: "ONE-3", mode: "autopilot", running: 0),
            ])
        ))
        await loadTask.value

        await core.loadReplyTime(for: "e2")
        XCTAssertEqual(transport.requests.count, 2)
        XCTAssertNil(core.state.rows.first(where: { $0.id == "e2" })?.repliedAt)

        let replyTask = Task { @MainActor in await core.loadReplyTime(for: "e1") }
        let replyRequests = await transport.waitForRequestCount(3)
        XCTAssertEqual(
            replyRequests[2].url?.path,
            "/api/v1/conductor/epics/e1/autopilot-chat/sessions"
        )
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            """
            [
              {"id": "s2", "status": "closed", "turns": 2, "last_turn_at": "2026-12-29T11:58:00Z"},
              {"id": "s1", "status": "open", "turns": 1, "last_turn_at": "2026-12-29T11:00:00Z"}
            ]
            """
        ))
        await replyTask.value
        let e1 = try XCTUnwrap(core.state.rows.first(where: { $0.id == "e1" }))
        XCTAssertEqual(
            e1.repliedAt,
            try XCTUnwrap(ConductorJSON.parseDate("2026-12-29T11:58:00Z"))
        )
        XCTAssertTrue(e1.hasOpenSession)

        let failingTask = Task { @MainActor in await core.loadReplyTime(for: "e3") }
        let failingRequests = await transport.waitForRequestCount(4)
        XCTAssertEqual(
            failingRequests[3].url?.path,
            "/api/v1/conductor/epics/e3/autopilot-chat/sessions"
        )
        XCTAssertTrue(transport.respondJSON(
            at: 3,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await failingTask.value
        XCTAssertNil(core.state.rows.first(where: { $0.id == "e3" })?.repliedAt)
        XCTAssertNil(core.state.error)

        let refailTask = Task { @MainActor in await core.loadReplyTime(for: "e1") }
        let refailRequests = await transport.waitForRequestCount(5)
        XCTAssertEqual(
            refailRequests[4].url?.path,
            "/api/v1/conductor/epics/e1/autopilot-chat/sessions"
        )
        XCTAssertTrue(transport.respondJSON(
            at: 4,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await refailTask.value
        XCTAssertNil(core.state.rows.first(where: { $0.id == "e1" })?.repliedAt)
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testReloadKeepsReplyStateUntilPaused() async throws {
        let projectsJSON = "["
            + ListTestFixtures.project("p1", key: "ONE", title: "One", tracker: "native")
            + "]"
        let autopilotRoadmap = ListTestFixtures.roadmap([
            ListTestFixtures.epic("e1", key: "ONE-1", mode: "autopilot", running: 1),
        ])
        let pausedRoadmap = ListTestFixtures.roadmap([
            ListTestFixtures.epic("e1", key: "ONE-1", mode: "paused", brief: true),
        ])
        let sessionsJSON = """
        [
          {"id": "s1", "status": "open", "turns": 2, "last_turn_at": "2026-12-29T11:58:00Z"}
        ]
        """
        let transport = StubTransport(responses: [
            .success(jsonResponse(200, projectsJSON)),
            .success(jsonResponse(200, autopilotRoadmap)),
            .success(jsonResponse(200, sessionsJSON)),
            .success(jsonResponse(200, projectsJSON)),
            .success(jsonResponse(200, autopilotRoadmap)),
            .success(jsonResponse(200, projectsJSON)),
            .success(jsonResponse(200, pausedRoadmap)),
        ])
        let client = try testClient(transport: transport)
        let core = EpicChatsListCore(client: client)

        await core.load()
        await core.loadReplyTime(for: "e1")
        let replied = try XCTUnwrap(core.state.rows.first?.repliedAt)
        XCTAssertTrue(core.state.rows.first?.hasOpenSession == true)

        await core.load()
        let kept = try XCTUnwrap(core.state.rows.first)
        XCTAssertEqual(kept.repliedAt, replied)
        XCTAssertTrue(kept.hasOpenSession)

        await core.load()
        let cleared = try XCTUnwrap(core.state.rows.first)
        XCTAssertNil(cleared.repliedAt)
        XCTAssertFalse(cleared.hasOpenSession)
    }

    @MainActor
    func testStaleLoadDoesNotOverwriteNewerRows() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatsListCore(client: client)

        let olderTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)

        let newerTask = Task { @MainActor in await core.load() }
        let projectsRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(projectsRequests[0].url?.path, "/api/tracker/v1/projects")
        XCTAssertEqual(projectsRequests[1].url?.path, "/api/tracker/v1/projects")

        XCTAssertTrue(transport.respondJSON(
            at: 1,
            "["
                + ListTestFixtures.project(
                    "p-new",
                    key: "NEW",
                    title: "New",
                    tracker: "native"
                )
                + "]"
        ))
        let newerRoadmapRequests = await transport.waitForRequestCount(3)
        XCTAssertEqual(
            newerRoadmapRequests[2].url?.path,
            "/api/tracker/v1/projects/p-new/roadmap"
        )
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            ListTestFixtures.roadmap([
                ListTestFixtures.epic(
                    "e-new",
                    key: "NEW-1",
                    mode: "autopilot",
                    running: 1
                )
            ])
        ))
        await newerTask.value
        XCTAssertEqual(core.state.rows.map(\.id), ["e-new"])
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.isLoading)

        XCTAssertTrue(transport.respondJSON(
            at: 0,
            "["
                + ListTestFixtures.project(
                    "p-old",
                    key: "OLD",
                    title: "Old",
                    tracker: "native"
                )
                + "]"
        ))
        var staleOlderResponded = false
        for _ in 0..<100 {
            if transport.requests.count > 3 {
                staleOlderResponded = transport.respondJSON(
                    at: 3,
                    ListTestFixtures.roadmap([
                        ListTestFixtures.epic(
                            "e-old",
                            key: "OLD-1",
                            mode: "paused",
                            brief: true
                        )
                    ])
                )
                break
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        await olderTask.value

        XCTAssertFalse(
            staleOlderResponded,
            "The older load must stop after the newer load began"
        )
        XCTAssertEqual(core.state.rows.map(\.id), ["e-new"])
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.isLoading)
        XCTAssertTrue(core.state.hasLoaded)
    }

    @MainActor
    func testOverlappingReplyReadsKeepLatestResult() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicChatsListCore(client: client)

        let loadTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            "[" + ListTestFixtures.project("p1", key: "ONE", title: "One", tracker: "native") + "]"
        ))
        _ = await transport.waitForRequestCount(2)
        XCTAssertTrue(transport.respondJSON(
            at: 1,
            ListTestFixtures.roadmap([
                ListTestFixtures.epic("e1", key: "ONE-1", mode: "autopilot", running: 1)
            ])
        ))
        await loadTask.value

        let olderTask = Task { @MainActor in await core.loadReplyTime(for: "e1") }
        let olderRequests = await transport.waitForRequestCount(3)
        XCTAssertEqual(
            olderRequests[2].url?.path,
            "/api/v1/conductor/epics/e1/autopilot-chat/sessions"
        )

        let newerTask = Task { @MainActor in await core.loadReplyTime(for: "e1") }
        let newerRequests = await transport.waitForRequestCount(4)
        XCTAssertEqual(
            newerRequests[3].url?.path,
            "/api/v1/conductor/epics/e1/autopilot-chat/sessions"
        )

        XCTAssertTrue(transport.respondJSON(
            at: 3,
            """
            [
              {"id": "s2", "status": "closed", "turns": 2, "last_turn_at": "2026-12-29T12:00:00Z"}
            ]
            """
        ))
        await newerTask.value
        let expected = try XCTUnwrap(ConductorJSON.parseDate("2026-12-29T12:00:00Z"))
        XCTAssertEqual(
            core.state.rows.first(where: { $0.id == "e1" })?.repliedAt,
            expected
        )

        XCTAssertTrue(transport.respondJSON(
            at: 2,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await olderTask.value
        XCTAssertEqual(
            core.state.rows.first(where: { $0.id == "e1" })?.repliedAt,
            expected
        )
        XCTAssertNil(core.state.error)

        let olderSuccessTask = Task { @MainActor in await core.loadReplyTime(for: "e1") }
        let thirdRequests = await transport.waitForRequestCount(5)
        XCTAssertEqual(
            thirdRequests[4].url?.path,
            "/api/v1/conductor/epics/e1/autopilot-chat/sessions"
        )

        let newerFailureTask = Task { @MainActor in await core.loadReplyTime(for: "e1") }
        let fourthRequests = await transport.waitForRequestCount(6)
        XCTAssertEqual(
            fourthRequests[5].url?.path,
            "/api/v1/conductor/epics/e1/autopilot-chat/sessions"
        )

        XCTAssertTrue(transport.respondJSON(
            at: 5,
            status: 500,
            "{\"detail\": {\"code\": \"boom\", \"message\": \"bad\"}}"
        ))
        await newerFailureTask.value
        XCTAssertNil(core.state.rows.first(where: { $0.id == "e1" })?.repliedAt)

        XCTAssertTrue(transport.respondJSON(
            at: 4,
            """
            [
              {"id": "s1", "status": "closed", "turns": 1, "last_turn_at": "2026-12-29T11:00:00Z"}
            ]
            """
        ))
        await olderSuccessTask.value
        XCTAssertNil(core.state.rows.first(where: { $0.id == "e1" })?.repliedAt)
        XCTAssertNil(core.state.error)
    }
}
