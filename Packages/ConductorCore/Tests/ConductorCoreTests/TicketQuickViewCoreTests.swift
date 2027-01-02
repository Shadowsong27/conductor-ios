import XCTest
import ConductorCore

final class TicketQuickViewCoreTests: XCTestCase {
    private func item(
        _ id: String,
        key: String? = nil,
        level: String = "feature",
        outcome: String? = nil,
        status: String = "running",
        parent: String? = nil,
        links: String = "[]"
    ) -> String {
        let keyJSON = key.map { "\"\($0)\"" } ?? "null"
        let outcomeJSON = outcome.map { "\"\($0)\"" } ?? "null"
        let parentJSON = parent.map { "\"\($0)\"" } ?? "null"
        return """
        {"id": "\(id)", "level": "\(level)", "key": \(keyJSON), "title": "T \(id)", "status": "\(status)", "outcome": \(outcomeJSON), "parent_id": \(parentJSON), "links": \(links)}
        """
    }

    private func decodeItem(_ json: String) throws -> TicketItem {
        try ConductorJSON.decoder().decode(TicketItem.self, from: Data(json.utf8))
    }

    private func link(_ from: String, _ to: String, _ kind: String) -> String {
        "{\"from_item_id\": \"\(from)\", \"to_item_id\": \"\(to)\", \"kind\": \"\(kind)\"}"
    }

    @MainActor
    func testLoadReadsItemParentAndOpenBlockersOnly() async throws {
        let links = "[\(link("b1", "i2", "blocks")), \(link("i2", "b2", "waits_on")), \(link("i2", "x9", "blocks"))]"
        let transport = PathRoutingTransport(routes: [
            "/api/tracker/v1/items/by-key/CND-2": jsonResponse(200, item("i2", key: "CND-2", parent: "e1", links: links)),
            "/api/tracker/v1/items/e1": jsonResponse(200, item("e1", key: "CND-1", level: "epic")),
            "/api/tracker/v1/items/b1": jsonResponse(200, item("b1", status: "running")),
            "/api/tracker/v1/items/b2": jsonResponse(200, item("b2", outcome: "done")),
        ])
        let core = TicketQuickViewCore(client: try testClient(transport: transport))

        await core.load(QuickViewTicket(level: .feature, id: "CND-2", key: "CND-2", title: "T"))

        XCTAssertEqual(core.state.parent?.id, "e1")
        XCTAssertEqual(core.state.blockers.map(\.id), ["b1"])
        XCTAssertNil(core.state.error)
        XCTAssertFalse(transport.requests.contains { $0.url?.path == "/api/tracker/v1/items/x9" })
    }

    @MainActor
    func testParentFailureKeepsItemAndBlockersWithoutError() async throws {
        let transport = PathRoutingTransport(routes: [
            "/api/tracker/v1/items/i2": jsonResponse(200, item("i2", parent: "e1")),
            "/api/tracker/v1/items/e1": jsonResponse(500, "{\"detail\": \"boom\"}"),
        ])
        let core = TicketQuickViewCore(client: try testClient(transport: transport))

        await core.load(QuickViewTicket(level: .feature, id: "i2", key: nil, title: "T"))

        XCTAssertEqual(core.state.item?.id, "i2")
        XCTAssertNil(core.state.parent)
        XCTAssertNil(core.state.error)
    }

    @MainActor
    func testItemNotFoundSetsErrorAndKeepsTicket() async throws {
        let transport = PathRoutingTransport(routes: [
            "/api/tracker/v1/items/by-key/CND-7": jsonResponse(404, "{\"detail\": \"missing\"}"),
        ])
        let core = TicketQuickViewCore(client: try testClient(transport: transport))
        let ticket = QuickViewTicket(level: .task, id: "CND-7", key: "CND-7", title: "Known title")

        await core.load(ticket)

        XCTAssertNotNil(core.state.error)
        XCTAssertNil(core.state.item)
        XCTAssertEqual(core.state.ticket, ticket)
        XCTAssertFalse(core.state.isLoading)
    }

    @MainActor
    func testLoadPathUsesKeyWhenPresentElseId() async throws {
        let transport = PathRoutingTransport(routes: [
            "/api/tracker/v1/items/by-key/CND-1": jsonResponse(200, item("i1", key: "CND-1")),
            "/api/tracker/v1/items/i1": jsonResponse(200, item("i1")),
        ])
        let core = TicketQuickViewCore(client: try testClient(transport: transport))

        await core.load(QuickViewTicket(level: .feature, id: "i1", key: "CND-1"))
        await core.load(QuickViewTicket(level: .feature, id: "i1", key: ""))

        XCTAssertEqual(
            transport.requests.compactMap { $0.url?.path },
            [
                "/api/tracker/v1/items/by-key/CND-1",
                "/api/tracker/v1/items/i1",
            ]
        )
    }

    @MainActor
    func testOnlyFirstFiveBlockersAreRead() async throws {
        let links = "[" + (1...7).map { link("b\($0)", "i3", "blocks") }.joined(separator: ", ") + "]"
        var routes: [String: HTTPResponse] = [:]
        for index in 1...7 {
            routes["/api/tracker/v1/items/b\(index)"] = jsonResponse(200, item("b\(index)"))
        }
        routes["/api/tracker/v1/items/i3"] = jsonResponse(200, item("i3", links: links))
        let transport = PathRoutingTransport(routes: routes)
        let core = TicketQuickViewCore(client: try testClient(transport: transport))

        let ticketItem = try decodeItem(item("i3", links: links))
        XCTAssertEqual(TicketQuickViewCore.blockerIds(of: ticketItem).count, 7)

        await core.load(QuickViewTicket(level: .feature, id: "i3"))

        let blockerReads = transport.requests.compactMap { $0.url?.path }.filter { $0.hasPrefix("/api/tracker/v1/items/b") }
        XCTAssertEqual(blockerReads.count, TicketQuickViewCore.blockerReadLimit)
        XCTAssertEqual(core.state.blockers.count, 5)
    }

    @MainActor
    func testStatusPillTable() throws {
        let cases: [(json: String, label: String, tone: TicketStatusPill.Tone)] = [
            ("{\"id\": \"a\", \"status\": \"running\"}", "Running", .primary),
            ("{\"id\": \"a\", \"status\": \"waiting_external\"}", "Running", .primary),
            ("{\"id\": \"a\", \"status\": \"waiting_on_you\"}", "Needs you", .warning),
            ("{\"id\": \"a\", \"status\": \"your_hands\"}", "Needs you", .warning),
            ("{\"id\": \"a\", \"status\": \"blocked\"}", "Blocked", .warning),
            ("{\"id\": \"a\", \"status\": \"done\"}", "Done", .success),
            ("{\"id\": \"a\", \"status\": \"waiting_on_you\", \"outcome\": \"done\"}", "Done", .success),
            ("{\"id\": \"a\", \"status\": \"closed\", \"outcome\": \"failed\"}", "Failed", .destructive),
            ("{\"id\": \"a\", \"status\": \"cancelled\"}", "Closed", .neutral),
            ("{\"id\": \"a\", \"status\": \"planned\"}", "Planned", .neutral),
        ]
        for testCase in cases {
            let pill = TicketQuickViewCore.statusPill(for: try decodeItem(testCase.json))
            XCTAssertEqual(pill.label, testCase.label, testCase.json)
            XCTAssertEqual(pill.tone, testCase.tone, testCase.json)
        }
    }

    @MainActor
    func testLinkedDecisionMatchesMemberKeyOrEpicId() throws {
        func row(_ id: String, member: String? = nil, epic: String? = nil) throws -> DeskDecision {
            let members = member.map { "[{\"question\": \"Q\", \"item\": {\"key\": \"\($0)\"}}]" } ?? "[]"
            let epicJSON = epic.map { "{\"id\": \"\($0)\", \"title\": \"E\"}" } ?? "null"
            return try ConductorJSON.decoder().decode(
                DeskDecision.self,
                from: Data("{\"id\": \"\(id)\", \"card_kind\": \"decision\", \"members\": \(members), \"epic\": \(epicJSON)}".utf8)
            )
        }
        let feature = try decodeItem(item("f1", key: "CND-2"))
        let epic = try decodeItem(item("e1", key: "CND-1", level: "epic"))
        let state = EpicDecisionCountStore.State(
            decisions: [try row("d1", member: "CND-9"), try row("d2", member: "CND-2")],
            foreground: [try row("d3", epic: "e2"), try row("d4", epic: "e1")]
        )

        XCTAssertEqual(TicketQuickViewCore.linkedDecision(for: feature, store: state)?.id, "d2")
        XCTAssertEqual(TicketQuickViewCore.linkedDecision(for: epic, store: state)?.id, "d4")

        var hidden = state
        hidden.hidden = ["d2"]
        XCTAssertNil(TicketQuickViewCore.linkedDecision(for: feature, store: hidden))
    }
}
