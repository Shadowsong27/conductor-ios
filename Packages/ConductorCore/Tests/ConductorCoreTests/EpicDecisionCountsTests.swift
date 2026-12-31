import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Answers by URL path, so the store's two concurrent reads do not depend on call order.
final class PathRoutingTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var routes: [String: HTTPResponse]
    private var recorded: [URLRequest] = []

    init(routes: [String: HTTPResponse]) {
        self.routes = routes
    }

    var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func setRoute(_ path: String, _ response: HTTPResponse) {
        lock.lock()
        defer { lock.unlock() }
        routes[path] = response
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let response: HTTPResponse? = {
            lock.lock()
            defer { lock.unlock() }
            recorded.append(request)
            return routes[request.url?.path ?? ""]
        }()
        guard let response else {
            throw StubError.exhausted
        }
        return response
    }
}

final class EpicDecisionCountsTests: XCTestCase {
    private func decision(_ id: String, epic: String?) -> DeskDecision {
        DeskDecision(
            id: id,
            kind: "approval",
            cardKind: "decision",
            context: nil,
            brief: nil,
            options: [],
            recommendation: nil,
            projectKey: nil,
            members: [],
            oldestFiledAt: nil,
            chat: nil,
            epic: epic.map { DeskEpicRef(id: $0, key: nil, title: "Epic \($0)") }
        )
    }

    private func decisionRow(_ id: String, epic: String?) -> String {
        let epicJSON = epic.map { "{\"id\": \"\($0)\", \"title\": \"Epic \($0)\"}" } ?? "null"
        return "{\"id\": \"\(id)\", \"kind\": \"approval\", \"card_kind\": \"decision\", \"epic\": \(epicJSON)}"
    }

    func testCountsPerEpicDedupeAndSkipRowsWithoutEpic() {
        XCTAssertEqual(EpicDecisionCounts.counts(decisions: [], foreground: []), [:])
        XCTAssertEqual(
            EpicDecisionCounts.counts(decisions: [decision("d1", epic: "e1")], foreground: []),
            ["e1": 1]
        )
        let decisions = [
            decision("d1", epic: "e1"),
            decision("d2", epic: "e1"),
            decision("d3", epic: "e2"),
            decision("d4", epic: nil),
        ]
        let foreground = [decision("d1", epic: "e1"), decision("f1", epic: "e1")]
        XCTAssertEqual(
            EpicDecisionCounts.counts(decisions: decisions, foreground: foreground),
            ["e1": 3, "e2": 1]
        )
        let many = (1...120).map { decision("n\($0)", epic: "e1") }
        XCTAssertEqual(EpicDecisionCounts.counts(decisions: many, foreground: []), ["e1": 120])
        XCTAssertEqual(
            EpicDecisionCounts.counts(decisions: decisions, foreground: foreground, excluding: ["d2"]),
            ["e1": 2, "e2": 1]
        )
    }

    func testRowsOfOneEpicKeepFirstPlaceOfEachId() {
        let decisions = [
            decision("d1", epic: "e1"),
            decision("d2", epic: "e1"),
            decision("d3", epic: "e2"),
            decision("d4", epic: nil),
        ]
        let foreground = [decision("d1", epic: "e1"), decision("f1", epic: "e1")]
        let rows = EpicDecisionCounts.rows(
            decisions: decisions,
            foreground: foreground,
            epicId: "e1"
        )
        XCTAssertEqual(rows.map(\.id), ["d1", "d2", "f1"])
    }

    private func rowJSON(id: String, cardKind: String, members: String, projectKey: String?) -> String {
        let project = projectKey.map { "{\"key\": \"\($0)\"}" } ?? "null"
        return "{\"id\": \"\(id)\", \"kind\": \"approval\", \"card_kind\": \"\(cardKind)\", \"project\": \(project), \"members\": \(members)}"
    }

    func testKindLabelAndFocusKeyTable() throws {
        let cases: [(json: String, kind: String, focus: String)] = [
            (rowJSON(id: "d1", cardKind: "work_order", members: "[{\"question\": \"Q\", \"item\": {\"key\": \"CND-1\"}}]", projectKey: nil), "Your hands", "CND-1"),
            (rowJSON(id: "d2", cardKind: "foreground", members: "[]", projectKey: "CND"), "Your hands", "CND"),
            (rowJSON(id: "d3", cardKind: "approval", members: "[]", projectKey: nil), "Approval", "d3"),
            (rowJSON(id: "abcdef0123456789", cardKind: "decision", members: "[{\"question\": \"Q\", \"item\": {\"key\": \" \"}}]", projectKey: nil), "Decision", "abcdef01"),
        ]
        for testCase in cases {
            let row = try ConductorJSON.decoder().decode(DeskDecision.self, from: Data(testCase.json.utf8))
            XCTAssertEqual(EpicDecisionCounts.kindLabel(row), testCase.kind)
            XCTAssertEqual(EpicDecisionCounts.focusKey(row), testCase.focus)
        }
    }

    func testBadgeTextHidesZeroAndCapsAtNinetyNinePlus() {
        XCTAssertNil(EpicDecisionCounts.badgeText(0))
        XCTAssertEqual(EpicDecisionCounts.badgeText(1), "1")
        XCTAssertEqual(EpicDecisionCounts.badgeText(99), "99")
        XCTAssertEqual(EpicDecisionCounts.badgeText(100), "99+")
        XCTAssertEqual(EpicDecisionCounts.badgeText(120), "99+")
        XCTAssertEqual(EpicDecisionCounts.waitingText(1), "1 decision waiting on you")
        XCTAssertEqual(EpicDecisionCounts.waitingText(3), "3 decisions waiting on you")
    }

    @MainActor
    private func loadedStore(foreground: String? = nil) throws -> (EpicDecisionCountStore, PathRoutingTransport) {
        let defaultForeground = """
        {"foreground": [{"id": "f1", "kind": "approval", "card_kind": "foreground", "epic": {"id": "e1", "title": "Epic e1"}}]}
        """
        let transport = PathRoutingTransport(routes: [
            "/api/v1/conductor/desk/decisions": jsonResponse(200, """
            {"decisions": [\(decisionRow("d1", epic: "e1")), \(decisionRow("d2", epic: "e2"))]}
            """),
            "/api/v1/conductor/desk/foreground": jsonResponse(200, foreground ?? defaultForeground),
        ])
        let store = EpicDecisionCountStore(client: try testClient(transport: transport))
        return (store, transport)
    }

    @MainActor
    func testRefreshReadsBothFeedsAndCountsDedupedRows() async throws {
        let (store, transport) = try loadedStore()

        await store.refresh()

        XCTAssertEqual(store.count(for: "e1"), 2)
        XCTAssertEqual(store.total, 3)
        XCTAssertTrue(store.state.hasLoaded)
        XCTAssertNil(store.state.error)
        XCTAssertEqual(
            Set(transport.requests.compactMap { $0.url?.path }),
            [
                "/api/v1/conductor/desk/decisions",
                "/api/v1/conductor/desk/foreground",
            ]
        )
    }

    @MainActor
    func testFailedReadKeepsLastCountsAndSetsError() async throws {
        let (store, transport) = try loadedStore()
        await store.refresh()

        transport.setRoute(
            "/api/v1/conductor/desk/foreground",
            jsonResponse(500, "{\"detail\": {\"code\": \"boom\", \"message\": \"down\"}}")
        )
        await store.refresh()

        XCTAssertEqual(store.count(for: "e1"), 2)
        XCTAssertNotNil(store.state.error)
    }

    @MainActor
    func testFirstFailedReadLeavesCountsEmpty() async throws {
        let (store, _) = try loadedStore(
            foreground: "{\"detail\": \"not a list\"}"
        )

        await store.refresh()

        XCTAssertEqual(store.count(for: "e1"), 0)
        XCTAssertNil(store.badgeText(for: "e1"))
        XCTAssertNotNil(store.state.error)
    }

    @MainActor
    func testHideDropsCountUntilUnhide() async throws {
        let (store, _) = try loadedStore()
        await store.refresh()

        store.hide(decisionId: "d1")
        XCTAssertEqual(store.count(for: "e1"), 1)
        XCTAssertEqual(store.rows(for: "e1").map(\.id), ["f1"])

        await store.refresh()
        XCTAssertEqual(store.count(for: "e1"), 1, "a refresh that still returns d1 keeps it hidden")

        store.unhide(decisionId: "d1")
        XCTAssertEqual(store.count(for: "e1"), 2)
    }
}
