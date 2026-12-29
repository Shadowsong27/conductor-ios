import XCTest
import ConductorCore

final class CodingToolGroupsTests: XCTestCase {
    private func tool(
        _ name: String,
        path: String? = nil,
        isError: Bool = false,
        isFinished: Bool = true,
        inputSummary: String = ""
    ) -> CodingToolCall {
        CodingToolCall(
            id: name,
            name: name,
            path: path,
            isError: isError,
            isFinished: isFinished,
            inputSummary: inputSummary
        )
    }

    func testGroupsConsecutiveToolsAndKeepsOtherParts() {
        let parts: [CodingPart] = [
            .text("hello"),
            .tool(tool("Read")),
            .tool(tool("Bash")),
            .text("after"),
            .tool(tool("Edit")),
            .compact(trigger: "auto"),
        ]
        XCTAssertEqual(CodingToolGroups.group(parts), [
            .text("hello", partIndex: 0),
            .tools([tool("Read"), tool("Bash")], firstPartIndex: 1),
            .text("after", partIndex: 3),
            .tools([tool("Edit")], firstPartIndex: 4),
            .compact(trigger: "auto", partIndex: 5),
        ])
        XCTAssertEqual(CodingToolGroups.group([]), [])
    }

    func testSummarisesFinishedAndRunningToolsAndDetectsRunning() {
        XCTAssertEqual(
            CodingToolGroups.summary([tool("Read"), tool("Read"), tool("Read"), tool("Bash")]),
            "Read 3 files, ran 1 command"
        )
        XCTAssertEqual(CodingToolGroups.summary([tool("Edit")]), "Edited 1 file")
        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Edit", path: "a.swift"), tool("Edit", path: "a.swift"),
                tool("Edit", path: "b.swift"), tool("Edit", path: "a.swift"),
                tool("Read", path: "a.swift"), tool("Read", path: "a.swift"),
            ]),
            "Edited 2 files, read 1 file"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([tool("Grep"), tool("Glob"), tool("WebFetch")]),
            "Searched 2 times, fetched 1 page"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([tool("Task"), tool("Task")]),
            "Used Task 2×"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Read"),
                tool("Edit", path: "Tests/SnapshotTests.swift", isFinished: false),
            ]),
            "Editing SnapshotTests.swift · 2 steps"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Bash", isFinished: false, inputSummary: "swift test"),
            ]),
            "Running swift test"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([tool("Foo", isFinished: false)]),
            "Running Foo"
        )

        XCTAssertTrue(CodingToolGroups.isRunning([
            tool("Read"),
            tool("Edit", isFinished: false),
        ]))
        XCTAssertFalse(CodingToolGroups.isRunning([
            tool("Read"),
            tool("Edit"),
        ]))
    }

    func testTurnStatusLabelsAndFormatsElapsedText() {
        var editing = LiveTurn()
        editing.apply(.tool(id: "t1", name: "Edit", path: "Tests/SnapshotTests.swift"))
        XCTAssertEqual(CodingTurnStatus.label(for: editing), "Running Edit…")

        var writing = LiveTurn()
        writing.apply(.text("hello"))
        XCTAssertEqual(CodingTurnStatus.label(for: writing), "Writing…")

        XCTAssertEqual(CodingTurnStatus.label(for: LiveTurn()), "Working…")
        XCTAssertEqual(CodingTurnStatus.label(for: nil), "Working…")

        XCTAssertEqual(
            [-3, 0, 8, 59, 60, 65, 3599, 3600, 3725].map {
                CodingTurnStatus.elapsedText(TimeInterval($0))
            },
            ["0s", "0s", "8s", "59s", "1m 00s", "1m 05s", "59m 59s", "1h 00m", "1h 02m"]
        )
    }
}
