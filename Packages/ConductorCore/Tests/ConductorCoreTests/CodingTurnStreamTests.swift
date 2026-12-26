import XCTest
import ConductorCore

final class CodingTurnStreamTests: XCTestCase {
    func testFoldsTextMergesToolResultAndDone() {
        var live = LiveTurn()
        let events: [CodingTurnEvent] = [
            .text("Hello "),
            .text("world"),
            .tool(id: "t1", name: "Read", path: "src/app.swift"),
            .toolResult(id: "t1", isError: false),
            .text(" done"),
            .done(sessionId: "s1", isError: false, result: ""),
        ]
        for event in events {
            live.apply(event)
        }

        XCTAssertEqual(live.parts.count, 3)
        XCTAssertEqual(live.parts[0], .text("Hello world"))
        guard case .tool(let tool) = live.parts[1] else {
            return XCTFail("expected a tool part")
        }
        XCTAssertEqual(tool.id, "t1")
        XCTAssertEqual(tool.name, "Read")
        XCTAssertEqual(tool.path, "src/app.swift")
        XCTAssertFalse(tool.isError)
        XCTAssertTrue(tool.isFinished)
        XCTAssertEqual(live.parts[2], .text(" done"))
        XCTAssertTrue(live.isEnded)
        XCTAssertEqual(live.message.parts, live.parts)
        XCTAssertEqual(live.message.text, "Hello world done")
    }

    func testUnfinishedToolAndErrorEventAddErrorText() {
        var live = LiveTurn()
        live.apply(.tool(id: "t1", name: "Bash", path: nil))
        live.apply(.error(code: "run_error", message: "boom"))

        XCTAssertEqual(live.parts.count, 2)
        guard case .tool(let tool) = live.parts[0] else {
            return XCTFail("expected a tool part")
        }
        XCTAssertFalse(tool.isFinished)
        XCTAssertEqual(live.parts[1], .text("boom"))
        XCTAssertTrue(live.isEnded)
    }

    func testDoneWithErrorAddsResultTextAndCleanDoneAddsNoPart() {
        var failed = LiveTurn()
        failed.apply(.done(sessionId: "s1", isError: true, result: "boom"))
        XCTAssertEqual(failed.parts, [.text("boom")])
        XCTAssertTrue(failed.isEnded)

        var clean = LiveTurn()
        clean.apply(.done(sessionId: "s1", isError: false, result: "ok"))
        XCTAssertTrue(clean.parts.isEmpty)
        XCTAssertTrue(clean.isEnded)
    }

    func testDecodingInvalidUnknownAndQueuedLinesIsOther() {
        XCTAssertEqual(CodingTurnEvent.decode(line: "not json"), .other)
        XCTAssertEqual(CodingTurnEvent.decode(line: "{\"type\":\"mystery\"}"), .other)
        XCTAssertEqual(
            CodingTurnEvent.decode(line: "{\"type\":\"queued\",\"position\":1}"),
            .other
        )
        XCTAssertEqual(CodingTurnEvent.decode(line: ""), .other)
    }
}
