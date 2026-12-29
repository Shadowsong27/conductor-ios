import XCTest
import ConductorCore

final class EpicChatTextTests: XCTestCase {
    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(ConductorJSON.parseDate(text))
    }

    func testCardWordsMatchWebText() throws {
        let answer = EpicAction(
            id: "a1",
            kind: .answer,
            itemKey: "HARN-4948",
            decision: EpicDecision(
                id: "d1",
                question: "Finish as is?",
                decision: "O1 Finish as is",
                rationale: "PR passed all unit tests and review on a CLEAN head."
            )
        )
        let answerCard = EpicChatText.card(for: answer)
        XCTAssertEqual(answerCard.title, "Answered HARN-4948 · O1 Finish as is")
        XCTAssertEqual(answerCard.summary, "PR passed all unit tests and review on a CLEAN head.")

        let bareAnswer = EpicAction(
            id: "a2",
            kind: .answer,
            decision: EpicDecision(id: "d2", question: "Q", decision: "Do it", rationale: "Because")
        )
        XCTAssertEqual(EpicChatText.card(for: bareAnswer).title, "Answered a Desk card · Do it")

        let waveZero = EpicAction(
            id: "w0",
            kind: .wave,
            filed: [],
            decision: EpicDecision(
                id: "d3",
                decision: "Next wave plan:\n- First item\n- Second item",
                rationale: "Rationale"
            )
        )
        let zeroCard = EpicChatText.card(for: waveZero)
        XCTAssertEqual(zeroCard.title, "Planned a next wave")
        XCTAssertEqual(zeroCard.summary, "Next wave plan:")

        let waveTwo = EpicAction(
            id: "w2",
            kind: .wave,
            filed: ["HARN-1", "HARN-2"],
            decision: EpicDecision(id: "d4", decision: "Plan\n1. one", rationale: "R")
        )
        XCTAssertEqual(
            EpicChatText.card(for: waveTwo).title,
            "Filed HARN-1 / HARN-2 for next wave"
        )

        let waveFive = EpicAction(
            id: "w5",
            kind: .wave,
            filed: ["HARN-1", "HARN-2", "HARN-3", "HARN-4", "HARN-5"],
            decision: EpicDecision(id: "d5", decision: "Plan", rationale: "R")
        )
        XCTAssertEqual(
            EpicChatText.card(for: waveFive).title,
            "Filed HARN-1 / HARN-2 / HARN-3 +2 more for next wave"
        )

        let decision = EpicAction(
            id: "d6",
            kind: .decision,
            decision: EpicDecision(
                id: "dec-6",
                question: "Pick the layout",
                decision: "Use the stacked layout",
                rationale: "It is easier to scan."
            )
        )
        let decisionCard = EpicChatText.card(for: decision)
        XCTAssertEqual(decisionCard.title, "Decided · Use the stacked layout")
        XCTAssertEqual(decisionCard.summary, "It is easier to scan.")

        let operatorWave = EpicAction(
            id: "d7",
            kind: .decision,
            decision: EpicDecision(
                id: "dec-7",
                question: "[OPERATOR] Next wave for HARN-1",
                decision: "Filed HARN-2, HARN-3",
                rationale: "Operator asked for it."
            )
        )
        let operatorCard = EpicChatText.card(for: operatorWave)
        XCTAssertEqual(operatorCard.title, "Filed the next wave you asked for")
        XCTAssertEqual(operatorCard.summary, "Operator asked for it.")

        let longLine = String(repeating: "a", count: 95)
        let longDecision = "\(longLine)\nsecond line"
        let longAction = EpicAction(
            id: "d8",
            kind: .decision,
            decision: EpicDecision(
                id: "dec-8",
                question: "Long one",
                decision: longDecision,
                rationale: "Detailed rationale"
            )
        )
        let longCard = EpicChatText.card(for: longAction)
        let expectedLine = String(repeating: "a", count: 90) + "…"
        XCTAssertEqual(longCard.title, "Decided · \(expectedLine)")
        XCTAssertEqual(longCard.summary, "\(longDecision)\n\nDetailed rationale")
    }

    func testHandoffSentenceForRedLinesGateReasonsDeclinedAndSettled() {
        let redLines: [(String, String)] = [
            ("secrets_or_access", "It touches secrets or access."),
            ("money", "It involves money."),
            ("irreversible_production", "It would change production in a way that cannot be undone."),
            ("self_deploy_or_live_host", "It would deploy or change a live host."),
            ("circuit_breaker", "A safety circuit breaker tripped."),
        ]
        for (redLine, expected) in redLines {
            XCTAssertEqual(
                EpicChatText.handoffSentence(redLine: redLine, reason: nil),
                expected,
                redLine
            )
        }
        XCTAssertEqual(
            EpicChatText.handoffSentence(redLine: "unknown", reason: "approval_gate"),
            "Autopilot was not sure, so it left this to you."
        )

        let gateReasons: [(String, String)] = [
            ("approval_gate", "It needs your approval."),
            ("release_closeout_manual", "Release closeout is set to manual."),
            ("shadow", "The gate only logs for now, so every decision stays with you."),
            ("gate_off", "The gate only logs for now, so every decision stays with you."),
            ("guard_disabled", "The gate only logs for now, so every decision stays with you."),
        ]
        for (reason, expected) in gateReasons {
            XCTAssertEqual(
                EpicChatText.handoffSentence(redLine: nil, reason: reason),
                expected,
                reason
            )
        }
        XCTAssertEqual(
            EpicChatText.handoffSentence(redLine: nil, reason: "something_else"),
            "Autopilot was not sure, so it left this to you."
        )
        XCTAssertEqual(
            EpicChatText.handoffSentence(redLine: nil, reason: nil),
            "Autopilot was not sure, so it left this to you."
        )
        XCTAssertEqual(
            EpicChatText.handoffSentence(redLine: nil, reason: "declined: operator chose otherwise"),
            "operator chose otherwise"
        )
        XCTAssertEqual(
            EpicChatText.handoffSentence(redLine: nil, reason: "declined:   "),
            "Autopilot was not sure, so it left this to you."
        )

        let handoff = EpicAction(
            id: "h1",
            kind: .handoff,
            itemKey: "HARN-4911",
            itemTitle: "Quota exhausted",
            redLine: "money",
            settled: true
        )
        let card = EpicChatText.card(for: handoff)
        XCTAssertEqual(card.title, "Passed HARN-4911 to your Desk")
        XCTAssertEqual(
            card.summary,
            "Quota exhausted: It involves money. It is settled."
        )

        let bareHandoff = EpicAction(
            id: "h2",
            kind: .handoff,
            reason: "approval_gate",
            settled: false
        )
        let bareCard = EpicChatText.card(for: bareHandoff)
        XCTAssertEqual(bareCard.title, "Passed a card to your Desk")
        XCTAssertEqual(bareCard.summary, "It needs your approval.")
    }

    func testListLineProjectLineAndDrafts() throws {
        let now = try date("2026-12-29T12:00:00Z")
        let replied = now.addingTimeInterval(-120)

        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .autopilot,
                running: 2,
                done: 0,
                counted: 0,
                decisions: 5,
                hasBrief: true,
                hasOpenSession: false,
                repliedAt: replied,
                now: now
            ),
            "2 running · 5 decisions · replied 2m ago"
        )
        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .autopilot,
                running: 2,
                done: 0,
                counted: 0,
                decisions: 1,
                hasBrief: true,
                hasOpenSession: false,
                repliedAt: nil,
                now: now
            ),
            "2 running · 1 decision"
        )
        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .autopilot,
                running: 0,
                done: 14,
                counted: 15,
                decisions: 5,
                hasBrief: true,
                hasOpenSession: false,
                repliedAt: replied,
                now: now
            ),
            "0 running · 14/15 done · idle"
        )
        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .autopilot,
                running: 0,
                done: 0,
                counted: 0,
                decisions: 3,
                hasBrief: true,
                hasOpenSession: false,
                repliedAt: nil,
                now: now,
                countsKnown: false
            ),
            "0 running · 3 decisions"
        )
        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .standard,
                running: 4,
                done: 0,
                counted: 0,
                decisions: 0,
                hasBrief: true,
                hasOpenSession: true,
                repliedAt: nil,
                now: now
            ),
            "4 running · co-pilot chat open"
        )
        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .standard,
                running: 4,
                done: 0,
                counted: 0,
                decisions: 0,
                hasBrief: true,
                hasOpenSession: false,
                repliedAt: nil,
                now: now
            ),
            "4 running · no chat yet"
        )
        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .paused,
                running: 0,
                done: 3,
                counted: 7,
                decisions: 0,
                hasBrief: false,
                hasOpenSession: false,
                repliedAt: nil,
                now: now
            ),
            "draft brief in chat before starting"
        )
        XCTAssertEqual(
            EpicChatText.listLine(
                mode: .paused,
                running: 0,
                done: 3,
                counted: 7,
                decisions: 0,
                hasBrief: true,
                hasOpenSession: false,
                repliedAt: nil,
                now: now
            ),
            "paused · 3/7 done"
        )

        XCTAssertEqual(
            EpicChatText.projectLine(status: "in_progress", running: 4, done: 0, counted: 0),
            "in_progress · 4 running"
        )
        XCTAssertEqual(
            EpicChatText.projectLine(status: "in_progress", running: 0, done: 10, counted: 10),
            "in_progress · 10/10 features done"
        )
        XCTAssertEqual(
            EpicChatText.projectLine(status: "planned", running: 0, done: 14, counted: 15),
            "planned · 14/15 features done"
        )
        XCTAssertEqual(
            EpicChatText.projectLine(status: "", running: 0, done: 1, counted: 2),
            "1/2 features done"
        )

        XCTAssertEqual(
            EpicChatText.briefChangeText(key: "HARN-4897"),
            "Update the North-Star Brief for HARN-4897: "
        )
        XCTAssertEqual(
            EpicChatText.briefDraftText(key: "HARN-4897"),
            "Draft a North-Star Brief for HARN-4897 so we can enable Autopilot: "
        )
        XCTAssertEqual(EpicChatText.addDraftText("", "Update the brief"), "Update the brief")
        XCTAssertEqual(
            EpicChatText.addDraftText("Existing draft", "Update the brief"),
            "Existing draft\nUpdate the brief"
        )
        XCTAssertEqual(
            EpicChatText.addDraftText("Existing draft  \n", "Update the brief"),
            "Existing draft\nUpdate the brief"
        )
        XCTAssertEqual(
            EpicChatText.addDraftText("Existing\nUpdate the brief", "Update the brief"),
            "Existing\nUpdate the brief"
        )
    }

    func testDecisionRowTitleAndSummary() {
        let keyed = EpicDecisionRow(
            number: 5,
            decision: EpicDecision(
                id: "d5",
                question: "[HARN-4948] approval: Finish?",
                decision: "Finish as is",
                rationale: "PR #2287 100% green and CLEAN after await_pr cap."
            )
        )
        let keyedRow = EpicChatText.decisionRow(keyed)
        XCTAssertEqual(keyedRow.title, "#D-5 · HARN-4948 Finish as is")
        XCTAssertEqual(
            keyedRow.summary,
            "PR #2287 100% green and CLEAN after await_pr cap."
        )

        let noKey = EpicDecisionRow(
            number: 4,
            decision: EpicDecision(
                id: "d4",
                question: "Should the wave skip CI?",
                decision: "Keep CI",
                rationale: ""
            )
        )
        let noKeyRow = EpicChatText.decisionRow(noKey)
        XCTAssertEqual(noKeyRow.title, "#D-4 · Keep CI")
        XCTAssertEqual(noKeyRow.summary, "Should the wave skip CI?")

        let twoLines = EpicDecisionRow(
            number: 3,
            decision: EpicDecision(
                id: "d3",
                question: "[HARN-4911] category: Resume?",
                decision: "Resume after public flip\nDo not wait for the label.",
                rationale: ""
            )
        )
        let twoLineRow = EpicChatText.decisionRow(twoLines)
        XCTAssertEqual(twoLineRow.title, "#D-3 · HARN-4911 Resume after public flip")
        XCTAssertEqual(twoLineRow.summary, "[HARN-4911] category: Resume?")
    }

    func testActionPlacementByTurnAndMissingReplyOrTime() throws {
        let t0 = try date("2026-12-29T10:00:00Z")
        let messages = [
            CodingMessage(role: "user", text: "first", createdAt: t0),
            CodingMessage(role: "assistant", text: "reply 1", createdAt: t0.addingTimeInterval(10)),
            CodingMessage(role: "assistant", text: "reply 2", createdAt: t0.addingTimeInterval(20)),
            CodingMessage(role: "user", text: "second", createdAt: t0.addingTimeInterval(60)),
            CodingMessage(role: "assistant", text: "reply 3", createdAt: t0.addingTimeInterval(70)),
            CodingMessage(role: "user", text: "third", createdAt: t0.addingTimeInterval(120)),
        ]
        let before = EpicAction(id: "before", kind: .answer, at: t0.addingTimeInterval(-10))
        let turnOne = EpicAction(id: "turn1", kind: .answer, at: t0.addingTimeInterval(15))
        let turnTwo = EpicAction(id: "turn2", kind: .answer, at: t0.addingTimeInterval(65))
        let atSecondStart = EpicAction(id: "at-start", kind: .answer, at: t0.addingTimeInterval(60))
        let noReply = EpicAction(id: "no-reply", kind: .answer, at: t0.addingTimeInterval(130))
        let noTime = EpicAction(id: "no-time", kind: .answer, at: nil)

        let placed = EpicActionPlacement.place(
            messages: messages,
            actions: [before, turnOne, turnTwo, atSecondStart, noReply, noTime]
        )

        XCTAssertEqual(placed.header.map(\.id), ["before", "no-time"])
        XCTAssertEqual(Set(placed.anchored.keys), [2, 4])
        XCTAssertEqual(placed.anchored[2]?.map(\.id), ["turn1"])
        XCTAssertEqual(placed.anchored[4]?.map(\.id), ["turn2", "at-start"])
        XCTAssertEqual(placed.footer.map(\.id), ["no-reply"])
    }
}
