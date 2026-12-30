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

        // TC2: a decoded live tool line with inputText, then its result line with resultText and
        // resultChars keeps the call's own inputText and takes the event's result values.
        var streamed = LiveTurn()
        streamed.apply(CodingTurnEvent.decode(line: #"{"type":"tool","id":"t2","name":"Read","path":"src/app.swift","inputText":"{\"Path\":\"src/app.swift\"}"}"#))
        streamed.apply(CodingTurnEvent.decode(line: #"{"type":"tool_result","id":"t2","isError":false,"resultText":"hello","resultChars":12,"inputText":"from result"}"#))
        guard let firstMerged = streamed.parts.first,
              case .tool(let merged) = firstMerged
        else {
            return XCTFail("expected a tool part")
        }
        XCTAssertTrue(merged.isFinished)
        XCTAssertEqual(merged.inputText, #"{"Path":"src/app.swift"}"#)
        XCTAssertEqual(merged.resultText, "hello")
        XCTAssertEqual(merged.resultChars, 12)

        // TC3: a tool line without inputText takes the result's inputText.
        var fromResult = LiveTurn()
        fromResult.apply(CodingTurnEvent.decode(line: #"{"type":"tool","id":"t3","name":"Read","path":"a.swift"}"#))
        fromResult.apply(CodingTurnEvent.decode(line: #"{"type":"tool_result","id":"t3","isError":false,"inputText":"from result","resultChars":5}"#))
        guard let firstInput = fromResult.parts.first,
              case .tool(let mergedInput) = firstInput
        else {
            return XCTFail("expected a tool part")
        }
        XCTAssertEqual(mergedInput.inputText, "from result")
        XCTAssertEqual(mergedInput.resultChars, 5)
        XCTAssertNil(mergedInput.resultText)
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

        // A wrong-typed text field is nil, never a decode failure.
        guard case .toolResult(let id, _, let resultText, let resultChars, let inputText) =
            CodingTurnEvent.decode(
                line: #"{"type":"tool_result","id":"t1","isError":false,"resultText":5,"resultChars":"many","inputText":{"a":1}}"#
            )
        else {
            return XCTFail("expected a tool result event")
        }
        XCTAssertEqual(id, "t1")
        XCTAssertNil(resultText)
        XCTAssertNil(resultChars)
        XCTAssertNil(inputText)

        guard case .tool(_, _, _, let toolInput) = CodingTurnEvent.decode(
            line: #"{"type":"tool","id":"t2","name":"Read","path":"a.swift","inputText":42}"#
        ) else {
            return XCTFail("expected a tool event")
        }
        XCTAssertNil(toolInput)
    }
}
