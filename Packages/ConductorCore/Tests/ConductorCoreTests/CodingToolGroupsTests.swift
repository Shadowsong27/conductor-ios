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
        let fiveWithOneRunning = CodingToolGroups.summary([
            tool("Read"),
            tool("Read"),
            tool("Read"),
            tool("Edit"),
            tool("Bash", isFinished: false),
        ], isRunning: true)
        XCTAssertEqual(fiveWithOneRunning.count, "5 steps")
        XCTAssertEqual(fiveWithOneRunning.detail, "4 done, 1 running")
        XCTAssertEqual(fiveWithOneRunning.text, "5 steps · 4 done, 1 running")

        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Read"),
                tool("Edit"),
                tool("Grep"),
                tool("Bash"),
            ], isRunning: true).text,
            "4 steps · 4 done"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Bash", isFinished: false),
            ], isRunning: true).text,
            "1 step · 1 running"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Edit", isError: true),
                tool("Read"),
            ], isRunning: true).text,
            "2 steps · 2 done"
        )

        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Read"),
                tool("read_file"),
                tool("view_file"),
                tool("mcp__conductor__batch_search"),
            ], isRunning: false).text,
            "4 steps · 3 reads, 1 search"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("run_command"),
                tool("command_execution"),
                tool("Bash"),
                tool("file_change"),
                tool("edit_file"),
                tool("Edit"),
            ], isRunning: false).text,
            "6 steps · 3 commands, 3 edits"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([
                tool("Task"),
                tool("mcp_my_server_batch_search"),
                tool("WebFetch"),
            ], isRunning: false).text,
            "3 steps · 1 search, 1 fetch, 1 other"
        )
        XCTAssertEqual(
            CodingToolGroups.summary([], isRunning: false).text,
            ""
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

    func testLiveTurnPlaceholderCountsOnlyFinishedToolsAsDone() {
        var live = LiveTurn()
        live.apply(.tool(id: "t1", name: "Read", path: "a.swift"))
        live.apply(.tool(id: "t2", name: "Read", path: "b.swift"))
        live.apply(.tool(id: "t3", name: "Edit", path: "c.swift"))
        live.apply(.toolResult(id: "t1", isError: false))
        live.apply(.toolResult(id: "t2", isError: true))

        let tools = live.parts.compactMap { part -> CodingToolCall? in
            if case .tool(let tool) = part {
                return tool
            }
            return nil
        }
        XCTAssertEqual(
            CodingToolGroups.summary(tools, isRunning: true).text,
            "3 steps · 2 done, 1 running"
        )
    }

    func testToolDisclosureStartsClosedAndTogglesGroupsAndTools() {
        var disclosure = ToolDisclosure()
        XCTAssertFalse(disclosure.isGroupOpen("group-0-1"))
        XCTAssertFalse(disclosure.isToolOpen("t1"))

        disclosure.toggleGroup("group-0-1")
        XCTAssertTrue(disclosure.isGroupOpen("group-0-1"))
        XCTAssertFalse(disclosure.isGroupOpen("group-0-2"))
        XCTAssertFalse(disclosure.isToolOpen("group-0-1"))

        disclosure.toggleTool("t1")
        XCTAssertTrue(disclosure.isToolOpen("t1"))
        XCTAssertTrue(disclosure.isGroupOpen("group-0-1"))
        XCTAssertFalse(disclosure.isToolOpen("t2"))

        disclosure.toggleGroup("group-0-1")
        XCTAssertFalse(disclosure.isGroupOpen("group-0-1"))
        XCTAssertTrue(disclosure.isToolOpen("t1"))

        disclosure.toggleTool("t1")
        XCTAssertFalse(disclosure.isToolOpen("t1"))
    }

    func testTurnStatusLabelsAndFormatsElapsedText() {
        XCTAssertEqual(CodingTurnStatus.label(for: LiveTurn()), "Working")
        XCTAssertEqual(CodingTurnStatus.label(for: nil), "Working")

        var oneTool = LiveTurn()
        oneTool.apply(.tool(id: "t1", name: "Edit", path: "Tests/SnapshotTests.swift"))
        XCTAssertEqual(CodingTurnStatus.label(for: oneTool), "Working · 1 tool call")

        var fiveTools = LiveTurn()
        for index in 0..<5 {
            fiveTools.apply(.tool(id: "t\(index)", name: "Read", path: nil))
        }
        XCTAssertEqual(CodingTurnStatus.label(for: fiveTools), "Working · 5 tool calls")

        var textOnly = LiveTurn()
        textOnly.apply(.text("hello"))
        XCTAssertEqual(CodingTurnStatus.label(for: textOnly), "Working")

        XCTAssertEqual(
            [-3, 0, 14, 65, 3599, 3600, 3725].map {
                CodingTurnStatus.elapsedText(TimeInterval($0))
            },
            ["0:00", "0:00", "0:14", "1:05", "59:59", "1:00:00", "1:02:05"]
        )
    }
}
