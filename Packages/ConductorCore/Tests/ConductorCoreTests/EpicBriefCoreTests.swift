import XCTest
import ConductorCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private enum BriefTestFixtures {
    static let epicID = "epic-1"

    static func success(_ json: String, status: Int = 200) -> Result<HTTPResponse, any Error> {
        .success(jsonResponse(status, json))
    }

    static func failure(_ status: Int, code: String, message: String) -> Result<HTTPResponse, any Error> {
        .success(
            jsonResponse(
                status,
                "{\"detail\": {\"code\": \"\(code)\", \"message\": \"\(message)\"}}"
            )
        )
    }

    static func policy(epicMode: String = "autopilot") -> String {
        """
        {
          "epic_mode": "\(epicMode)",
          "revision": 1,
          "auto_drive_policy": {
            "ui_design_board": "required",
            "release_closeout": "manual"
          }
        }
        """
    }

    static func decision(
        _ id: String,
        status: String = "active",
        overrideDecision: String? = nil
    ) -> String {
        let overrideJSON = overrideDecision.map { "\"\($0)\"" } ?? "null"
        return """
        {"id": "\(id)", "question": "Question \(id)", "decision": "Decision \(id)", "rationale": "Because", "status": "\(status)", "override_decision": \(overrideJSON), "created_at": "2026-12-29T09:00:00Z"}
        """
    }

    static func page(_ count: Int, prefix: String = "d") -> String {
        "[" + (0..<count).map { decision("\(prefix)\($0)") }.joined(separator: ",") + "]"
    }
}

final class EpicBriefCoreTests: XCTestCase {
    @MainActor
    private func makeCore(
        _ responses: [Result<HTTPResponse, any Error>]
    ) throws -> (EpicBriefCore, StubTransport) {
        let transport = StubTransport(responses: responses)
        let client = try testClient(transport: transport)
        let core = EpicBriefCore(epicId: BriefTestFixtures.epicID, client: client)
        return (core, transport)
    }

    @MainActor
    func testTC1LoadReadsDecisionPagesUntilShortPage() async throws {
        let (core, transport) = try makeCore([
            BriefTestFixtures.success(BriefTestFixtures.policy()),
            BriefTestFixtures.success(BriefTestFixtures.page(200, prefix: "a")),
            BriefTestFixtures.success(BriefTestFixtures.page(3, prefix: "b")),
        ])

        await core.load()

        XCTAssertEqual(core.state.decisions.count, 203)
        XCTAssertEqual(core.state.decisions.first?.number, 203)
        XCTAssertEqual(core.state.decisions.first?.label, "#D-203")
        XCTAssertEqual(core.state.decisions.first?.decision.id, "a0")
        XCTAssertEqual(core.state.decisions.last?.number, 1)
        XCTAssertNil(core.state.decisionsError)
        XCTAssertNil(core.state.policyError)

        let requests = transport.requests
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(
            requests[1].url?.absoluteString,
            "https://conductor.example.test/api/tracker/v1/items/epic-1/decisions?limit=200&offset=0"
        )
        XCTAssertEqual(
            requests[2].url?.absoluteString,
            "https://conductor.example.test/api/tracker/v1/items/epic-1/decisions?limit=200&offset=200"
        )
    }

    @MainActor
    func testLoadDropsDecisionRepeatedAcrossPageBoundary() async throws {
        let firstPage = BriefTestFixtures.page(200, prefix: "a")
        let repeated = BriefTestFixtures.decision("a199")
        let secondPage = "[" + repeated + "," + BriefTestFixtures.decision("b0") + "]"
        let (core, _) = try makeCore([
            BriefTestFixtures.success(BriefTestFixtures.policy()),
            BriefTestFixtures.success(firstPage),
            BriefTestFixtures.success(secondPage),
        ])

        await core.load()

        XCTAssertEqual(core.state.decisions.count, 201)
        XCTAssertEqual(core.state.decisions.filter { $0.decision.id == "a199" }.count, 1)
        XCTAssertEqual(core.state.decisions.first?.number, 201)
        XCTAssertEqual(core.state.decisions.last?.number, 1)
    }

    @MainActor
    func testTC2OverrideSendsReopenAndHandlesBlankAndPromotedRefusal() async throws {
        let (core, transport) = try makeCore([
            BriefTestFixtures.success(BriefTestFixtures.policy()),
            BriefTestFixtures.success("[\(BriefTestFixtures.decision("d1"))]"),
            BriefTestFixtures.success(
                BriefTestFixtures.decision(
                    "d1",
                    status: "overridden",
                    overrideDecision: "Use O2"
                )
            ),
            BriefTestFixtures.failure(409, code: "decision_promoted", message: "already promoted"),
        ])
        var actionsChanged = 0
        core.onActionsChanged = { actionsChanged += 1 }

        await core.load()
        await core.`override`(id: "d1", reason: "Use O2")

        XCTAssertEqual(actionsChanged, 1)
        XCTAssertEqual(core.state.decisions.first?.decision.status, "overridden")
        XCTAssertEqual(core.state.decisions.first?.decision.overrideDecision, "Use O2")
        XCTAssertNil(core.state.actionError)
        let overrideRequest = transport.requests[2]
        XCTAssertEqual(overrideRequest.httpMethod, "POST")
        XCTAssertEqual(
            overrideRequest.url?.path,
            "/api/tracker/v1/items/epic-1/decisions/d1/override"
        )
        let body = try XCTUnwrap(overrideRequest.httpBody)
        let bodyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(Set(bodyObject.keys), ["decision", "reopen"])
        XCTAssertEqual(bodyObject["decision"] as? String, "Use O2")
        XCTAssertEqual(bodyObject["reopen"] as? Bool, true)

        let beforeBlank = transport.requests.count
        await core.`override`(id: "d1", reason: "   ")
        XCTAssertEqual(transport.requests.count, beforeBlank)

        await core.`override`(id: "d1", reason: "Another")
        XCTAssertEqual(core.state.actionError, "Retire its standing rule first.")
        XCTAssertEqual(core.state.decisions.first?.decision.status, "overridden")

        core.clearActionError()
        XCTAssertNil(core.state.actionError)
    }

    @MainActor
    func testTC3PromoteAsksForTextAndRejectsOverlongText() async throws {
        let (core, transport) = try makeCore([
            BriefTestFixtures.success(BriefTestFixtures.policy()),
            BriefTestFixtures.success("[\(BriefTestFixtures.decision("d1"))]"),
            BriefTestFixtures.success(
                "{\"id\": \"order-1\", \"decision_id\": \"d1\", \"text\": \"rule\"}",
                status: 201
            ),
            BriefTestFixtures.failure(422, code: "text_required", message: "send text"),
            BriefTestFixtures.success(
                "{\"id\": \"order-2\", \"decision_id\": \"d1\", \"text\": \"Standing rule text\"}",
                status: 201
            ),
            BriefTestFixtures.failure(409, code: "decision_promoted", message: "already promoted"),
            BriefTestFixtures.success("[\(BriefTestFixtures.decision("d1"))]"),
        ])
        var actionsChanged = 0
        core.onActionsChanged = { actionsChanged += 1 }

        await core.load()
        await core.promote(id: "d1")

        XCTAssertTrue(core.state.promotedIds.contains("d1"))
        XCTAssertNil(core.state.promoteTextFor)
        XCTAssertEqual(actionsChanged, 1)
        let firstBody = try XCTUnwrap(transport.requests[2].httpBody)
        let firstObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: firstBody) as? [String: Any]
        )
        XCTAssertEqual(Set(firstObject.keys), ["decision_id"])
        XCTAssertEqual(firstObject["decision_id"] as? String, "d1")

        await core.promote(id: "d1")
        XCTAssertEqual(core.state.promoteTextFor, "d1")

        await core.promote(id: "d1", text: "Standing rule text")
        XCTAssertNil(core.state.promoteTextFor)
        XCTAssertTrue(core.state.promotedIds.contains("d1"))
        XCTAssertEqual(actionsChanged, 2)
        let textBody = try XCTUnwrap(transport.requests[4].httpBody)
        let textObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: textBody) as? [String: Any]
        )
        XCTAssertEqual(Set(textObject.keys), ["decision_id", "text"])
        XCTAssertEqual(textObject["text"] as? String, "Standing rule text")

        let beforeOverlong = transport.requests.count
        await core.promote(id: "d1", text: String(repeating: "x", count: 501))
        XCTAssertEqual(transport.requests.count, beforeOverlong)

        await core.promote(id: "d1", text: "Again")
        XCTAssertEqual(transport.requests.count, 7)
        XCTAssertEqual(core.state.decisions.count, 1)
        XCTAssertNil(core.state.actionError)
        XCTAssertEqual(
            transport.requests[6].url?.path,
            "/api/tracker/v1/items/epic-1/decisions"
        )
    }

    @MainActor
    func testTC4PolicyFailureStillLoadsDecisions() async throws {
        let (core, _) = try makeCore([
            BriefTestFixtures.failure(500, code: "boom", message: "bad"),
            BriefTestFixtures.success("[\(BriefTestFixtures.decision("d1"))]"),
        ])

        await core.load()

        XCTAssertNil(core.state.policy)
        XCTAssertEqual(
            core.state.policyError,
            AppSessionCore.message(
                for: ConductorAPIError.server(status: 500, code: "boom", message: "bad")
            )
        )
        XCTAssertEqual(core.state.decisions.map(\.id), ["d1"])
        XCTAssertNil(core.state.decisionsError)
    }

    @MainActor
    func testStaleDecisionsLoadReadsAgainAfterOverride() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicBriefCore(epicId: BriefTestFixtures.epicID, client: client)

        let firstLoad = Task { @MainActor in await core.loadDecisions() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(
            at: 0,
            "[" + BriefTestFixtures.decision("d1") + "]"
        ))
        await firstLoad.value
        XCTAssertEqual(core.state.decisions.map(\.id), ["d1"])

        let staleLoad = Task { @MainActor in await core.loadDecisions() }
        let staleRequests = await transport.waitForRequestCount(2)
        XCTAssertEqual(
            staleRequests[1].url?.path,
            "/api/tracker/v1/items/epic-1/decisions"
        )

        let overrideTask = Task { @MainActor in
            await core.override(id: "d1", reason: "Use O2")
        }
        let overrideRequests = await transport.waitForRequestCount(3)
        XCTAssertEqual(
            overrideRequests[2].url?.path,
            "/api/tracker/v1/items/epic-1/decisions/d1/override"
        )
        XCTAssertTrue(transport.respondJSON(
            at: 2,
            BriefTestFixtures.decision(
                "d1",
                status: "overridden",
                overrideDecision: "Use O2"
            )
        ))
        await overrideTask.value
        XCTAssertEqual(core.state.decisions.first?.decision.status, "overridden")

        XCTAssertTrue(transport.respondJSON(
            at: 1,
            "[" + BriefTestFixtures.decision("d1") + ","
                + BriefTestFixtures.decision("d2") + "]"
        ))

        var rereadResponded = false
        for _ in 0..<100 {
            if transport.requests.count > 3 {
                rereadResponded = transport.respondJSON(
                    at: 3,
                    "[" + BriefTestFixtures.decision(
                        "d1",
                        status: "overridden",
                        overrideDecision: "Use O2"
                    ) + "," + BriefTestFixtures.decision("d2") + "]"
                )
                break
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        await staleLoad.value

        XCTAssertTrue(
            rereadResponded,
            "A decisions load that overlapped an override must read again"
        )
        XCTAssertEqual(core.state.decisions.map(\.id), ["d1", "d2"])
        XCTAssertEqual(core.state.decisions.first?.decision.status, "overridden")
        XCTAssertEqual(core.state.decisions.first?.decision.overrideDecision, "Use O2")
        XCTAssertNil(core.state.decisionsError)
    }

    @MainActor
    func testSecondPromoteWhileFirstInFlightSendsNoRequest() async throws {
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = EpicBriefCore(epicId: BriefTestFixtures.epicID, client: client)

        let firstPromote = Task { @MainActor in
            await core.promote(id: "d1")
        }
        let requests = await transport.waitForRequestCount(1)
        XCTAssertEqual(
            requests[0].url?.path,
            "/api/v1/judgments/orders/promote"
        )
        XCTAssertEqual(core.state.promotingIds, ["d1"])

        let secondPromote = Task { @MainActor in
            await core.promote(id: "d1")
        }
        var secondSent = false
        for _ in 0..<50 {
            if transport.requests.count > 1 {
                secondSent = true
                _ = transport.respondJSON(
                    at: 1,
                    status: 201,
                    "{\"id\": \"order-2\", \"decision_id\": \"d1\", \"text\": \"rule\"}"
                )
                break
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        if secondSent {
            await secondPromote.value
        }
        XCTAssertFalse(secondSent, "A second promote for the same id must send no request")
        XCTAssertEqual(transport.requests.count, 1)
        XCTAssertEqual(core.state.promotingIds, ["d1"])

        XCTAssertTrue(transport.respondJSON(
            at: 0,
            status: 201,
            "{\"id\": \"order-1\", \"decision_id\": \"d1\", \"text\": \"rule\"}"
        ))
        await firstPromote.value

        XCTAssertTrue(core.state.promotedIds.contains("d1"))
        XCTAssertTrue(core.state.promotingIds.isEmpty)
        XCTAssertNil(core.state.actionError)
        XCTAssertEqual(transport.requests.count, 1)
    }

    @MainActor
    func testLoadAdvancePastFullDecisionPageWithMalformedRow() async throws {
        let malformed = """
        {"question": "No id", "decision": "D", "status": "active"}
        """
        let firstPage = "[" + (0..<199).map {
            BriefTestFixtures.decision("a\($0)")
        }.joined(separator: ",") + "," + malformed + "]"
        let secondPage = "[" + [
            BriefTestFixtures.decision("b0"),
            BriefTestFixtures.decision("b1"),
            BriefTestFixtures.decision("b2"),
        ].joined(separator: ",") + "]"
        let (core, transport) = try makeCore([
            BriefTestFixtures.success(BriefTestFixtures.policy()),
            BriefTestFixtures.success(firstPage),
            BriefTestFixtures.success(secondPage),
        ])

        await core.load()

        XCTAssertEqual(core.state.decisions.count, 202)
        XCTAssertEqual(core.state.decisions.first?.decision.id, "a0")
        XCTAssertEqual(core.state.decisions.first?.number, 202)
        XCTAssertEqual(core.state.decisions.last?.decision.id, "b2")
        XCTAssertEqual(core.state.decisions.last?.number, 1)
        XCTAssertNil(core.state.decisionsError)

        let requests = transport.requests
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(
            requests[1].url?.absoluteString,
            "https://conductor.example.test/api/tracker/v1/items/epic-1/decisions?limit=200&offset=0"
        )
        XCTAssertEqual(
            requests[2].url?.absoluteString,
            "https://conductor.example.test/api/tracker/v1/items/epic-1/decisions?limit=200&offset=200"
        )
    }
}
