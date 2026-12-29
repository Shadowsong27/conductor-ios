import XCTest
import ConductorCore

final class DeskCoreTests: XCTestCase {
    private func decisionJSON(
        id: String,
        options: [(id: String, label: String)] = [],
        recommendation: String? = nil
    ) -> String {
        let optionsJSON = options.map {
            "{\"id\":\"\($0.id)\",\"label\":\"\($0.label)\",\"consequences\":[]}"
        }.joined(separator: ",")
        let recommendationJSON: String
        if let recommendation {
            recommendationJSON = "{\"option_id\":\"\(recommendation)\",\"why\":\"recommended\"}"
        } else {
            recommendationJSON = "null"
        }
        return """
        {
          "id": "\(id)",
          "kind": "approval",
          "card_kind": "decision",
          "context": "context for \(id)",
          "options": [\(optionsJSON)],
          "recommendation": \(recommendationJSON)
        }
        """
    }

    private func listJSON(_ decisions: [String], awaitingBrief: Int = 0) -> String {
        """
        {
          "filter_live": true,
          "awaiting_brief": \(awaitingBrief),
          "decisions": [\(decisions.joined(separator: ","))]
        }
        """
    }

    private func serverError(_ status: Int, code: String, message: String) -> HTTPResponse {
        jsonResponse(status, "{\"detail\": {\"code\": \"\(code)\", \"message\": \"\(message)\"}}")
    }

    @MainActor
    private func makeCore(
        responses: [Result<HTTPResponse, any Error>],
        onSummaryRefresh: (() -> Void)? = nil
    ) throws -> (DeskCore, StubTransport) {
        let transport = StubTransport(responses: responses)
        let client = try testClient(transport: transport)
        let core = DeskCore(client: client, onSummaryRefresh: onSummaryRefresh)
        return (core, transport)
    }

    @MainActor
    func testLoadKeepsRowsOnFailedRefresh() async throws {
        let firstList = listJSON([
            decisionJSON(id: "d1", options: [("approve", "Approve")]),
            decisionJSON(id: "d2"),
        ], awaitingBrief: 1)
        let (core, _) = try makeCore(responses: [
            .success(jsonResponse(200, firstList)),
            .success(serverError(500, code: "boom", message: "bad")),
        ])

        await core.load()
        XCTAssertEqual(core.state.decisions.map(\.id), ["d1", "d2"])
        XCTAssertEqual(core.state.awaitingBrief, 1)
        XCTAssertTrue(core.state.hasLoaded)
        XCTAssertNil(core.state.error)

        await core.load()
        XCTAssertEqual(core.state.decisions.map(\.id), ["d1", "d2"])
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
    func testDraftSeedsRecommendationOnlyWhenOptionExists() async throws {
        let list = listJSON([
            decisionJSON(
                id: "d1",
                options: [("approve", "Approve"), ("deny", "Deny")],
                recommendation: "approve"
            ),
            decisionJSON(
                id: "d2",
                options: [("approve", "Approve")],
                recommendation: "missing"
            ),
        ])
        let (core, _) = try makeCore(responses: [.success(jsonResponse(200, list))])
        await core.load()

        XCTAssertEqual(core.state.drafts["d1"]?.picked, "approve")
        XCTAssertNil(core.state.drafts["d2"]?.picked)
    }

    @MainActor
    func testTypingWordsClearsSeededPickButNotManualPick() async throws {
        let list = listJSON([
            decisionJSON(
                id: "d1",
                options: [("approve", "Approve")],
                recommendation: "approve"
            )
        ])
        let (core, _) = try makeCore(responses: [.success(jsonResponse(200, list))])
        await core.load()

        core.setWords("hold off", for: "d1")
        XCTAssertNil(core.state.drafts["d1"]?.picked)

        core.setPicked("approve", for: "d1")
        core.setWords("x", for: "d1")
        XCTAssertEqual(core.state.drafts["d1"]?.picked, "approve")
    }

    @MainActor
    func testAnswerBodyCombinesWordsAndPickOrReturnsNil() async throws {
        let list = listJSON([
            decisionJSON(
                id: "d1",
                options: [("approve", "Approve")],
                recommendation: "approve"
            ),
            decisionJSON(id: "d-empty"),
        ])
        let (core, _) = try makeCore(responses: [.success(jsonResponse(200, list))])
        await core.load()

        core.setWords(" ", for: "d1")
        let pickedBody = core.answerBody(for: "d1")
        XCTAssertEqual(pickedBody?.text, "Approve")
        XCTAssertEqual(pickedBody?.optionId, "approve")
        XCTAssertTrue(core.canSend(for: "d1"))

        core.setWords("later", for: "d1")
        let wordsBody = core.answerBody(for: "d1")
        XCTAssertEqual(wordsBody?.text, "later")
        XCTAssertNil(wordsBody?.optionId)
        XCTAssertTrue(core.canSend(for: "d1"))

        XCTAssertNil(core.answerBody(for: "d-empty"))
        XCTAssertFalse(core.canSend(for: "d-empty"))
    }

    @MainActor
    func testAnswerSuccessRemovesDecisionAndRefreshesSummaryOnce() async throws {
        let list = listJSON([
            decisionJSON(
                id: "d1",
                options: [("approve", "Approve")],
                recommendation: "approve"
            )
        ])
        var refreshCount = 0
        let (core, transport) = try makeCore(
            responses: [
                .success(jsonResponse(200, list)),
                .success(jsonResponse(200, "{}")),
            ],
            onSummaryRefresh: { refreshCount += 1 }
        )
        await core.load()
        await core.answer(id: "d1")

        XCTAssertTrue(core.state.decisions.isEmpty)
        XCTAssertNil(core.state.drafts["d1"])
        XCTAssertEqual(refreshCount, 1)
        XCTAssertEqual(transport.requests.count, 2)
        let request = transport.requests[1]
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://conductor.example.test/api/v1/conductor/desk/decisions/d1/answer"
        )
    }

    @MainActor
    func testAnswerAlreadyAnsweredRemovesDecision() async throws {
        let cases: [(status: Int, code: String)] = [
            (409, "group_answered"),
            (404, "unknown_decision"),
        ]
        for testCase in cases {
            let list = listJSON([
                decisionJSON(
                    id: "d1",
                    options: [("approve", "Approve")],
                    recommendation: "approve"
                )
            ])
            let (core, _) = try makeCore(responses: [
                .success(jsonResponse(200, list)),
                .success(serverError(testCase.status, code: testCase.code, message: "gone")),
            ])
            await core.load()
            await core.answer(id: "d1")

            XCTAssertTrue(core.state.decisions.isEmpty, testCase.code)
            XCTAssertEqual(core.state.notice, "Already answered.", testCase.code)
            XCTAssertNil(core.state.drafts["d1"], testCase.code)
        }
    }

    @MainActor
    func testAnswerRefusalKeepsDecisionAndDraftWithServerMessage() async throws {
        let list = listJSON([
            decisionJSON(
                id: "d1",
                options: [("approve", "Approve")],
                recommendation: "approve"
            )
        ])
        let expectedError = "Server error 409: option required."
        let (core, _) = try makeCore(responses: [
            .success(jsonResponse(200, list)),
            .success(serverError(409, code: "option_required", message: "option required")),
        ])
        await core.load()
        core.setWords("own words", for: "d1")
        await core.answer(id: "d1")

        XCTAssertEqual(core.state.decisions.map(\.id), ["d1"])
        XCTAssertEqual(core.state.drafts["d1"]?.words, "own words")
        XCTAssertEqual(core.state.drafts["d1"]?.error, expectedError)
        XCTAssertEqual(core.state.drafts["d1"]?.isSending, false)
        XCTAssertNil(core.state.notice)
    }

    @MainActor
    func testAnswerIgnoresSecondCallWhileFirstIsInFlight() async throws {
        let list = listJSON([
            decisionJSON(
                id: "d1",
                options: [("approve", "Approve")],
                recommendation: "approve"
            )
        ])
        let transport = ControlledTransport()
        let client = try testClient(transport: transport)
        let core = DeskCore(client: client)

        let loadTask = Task { @MainActor in await core.load() }
        _ = await transport.waitForRequestCount(1)
        XCTAssertTrue(transport.respondJSON(at: 0, list))
        await loadTask.value

        let firstAnswer = Task { @MainActor in await core.answer(id: "d1") }
        _ = await transport.waitForRequestCount(2)
        await core.answer(id: "d1")
        XCTAssertEqual(transport.requests.count, 2)

        XCTAssertTrue(transport.respondJSON(at: 1, "{}"))
        await firstAnswer.value
        XCTAssertTrue(core.state.decisions.isEmpty)
    }

    @MainActor
    func testLoadAutopilotStoresBlockAndIgnoresEmptyOrFailedRead() async throws {
        let blockJSON = """
        {
          "paused": false,
          "autopilot": {
            "gate_mode": "act",
            "epics": [
              {"id": "e1", "key": "HARN-1", "project_key": "HARN", "title": "One", "running": 2, "decisions": 5},
              {"id": "e2", "key": "HARN-2", "project_key": "HARN", "title": "Two", "running": 0, "decisions": 1}
            ]
          }
        }
        """
        let (core, _) = try makeCore(responses: [
            .success(jsonResponse(200, blockJSON)),
            .success(jsonResponse(200, "{\"paused\": false, \"autopilot\": {\"gate_mode\": \"act\", \"epics\": []}}")),
            .success(serverError(500, code: "boom", message: "bad")),
        ])

        await core.loadAutopilot()
        let block = try XCTUnwrap(core.state.autopilot)
        XCTAssertEqual(block.gateMode, "act")
        XCTAssertEqual(block.epics.map(\.id), ["e1", "e2"])
        XCTAssertEqual(block.stripTitle, "Autopilot: HARN-1, HARN-2")
        XCTAssertEqual(block.stripMeta, "2 running · 5 decisions · Gate: Act")
        XCTAssertNil(core.state.error)

        await core.loadAutopilot()
        XCTAssertNil(core.state.autopilot)
        XCTAssertNil(core.state.error)

        await core.loadAutopilot()
        XCTAssertNil(core.state.autopilot)
        XCTAssertNil(core.state.error)
        XCTAssertFalse(core.state.hasLoaded)
    }
}
