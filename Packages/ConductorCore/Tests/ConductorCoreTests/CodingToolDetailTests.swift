import XCTest
import ConductorCore

final class CodingToolDetailTests: XCTestCase {
    private func tool(
        _ name: String,
        path: String? = nil,
        isError: Bool = false,
        isFinished: Bool = true,
        inputSummary: String = "",
        resultChars: Int? = nil,
        inputText: String? = nil,
        resultText: String? = nil
    ) -> CodingToolCall {
        CodingToolCall(
            id: name,
            name: name,
            path: path,
            isError: isError,
            isFinished: isFinished,
            inputSummary: inputSummary,
            resultChars: resultChars,
            inputText: inputText,
            resultText: resultText
        )
    }

    private func rows(_ detail: CodingToolDetail) -> [String: String] {
        var result: [String: String] = [:]
        for row in detail.rows {
            result[row.label] = row.value
        }
        return result
    }

    func testReadFileWithRangeAndResultSize() {
        let detail = CodingToolDetail(tool(
            "read_file",
            resultChars: 4812,
            inputText: #"{"Path":"/w/App/A.swift","StartLine":1,"EndLine":172}"#
        ))
        XCTAssertEqual(detail.name, "read_file")
        XCTAssertEqual(detail.target, "A.swift")
        XCTAssertEqual(detail.rangeBadge, "L1–172")
        XCTAssertEqual(detail.rows, [
            CodingToolDetail.Row(label: "Path", value: "/w/App/A.swift"),
            CodingToolDetail.Row(label: "Range", value: "Lines 1–172"),
            CodingToolDetail.Row(label: "Result", value: "4,812 chars"),
        ])
        XCTAssertNil(detail.preview)
    }

    func testRangeFormsAndInvalidRanges() {
        let absolute = CodingToolDetail(tool(
            "read_file",
            inputText: #"{"AbsolutePath":"/w/App/A.swift","StartLine":40}"#
        ))
        XCTAssertEqual(absolute.rangeBadge, "L40+")
        XCTAssertEqual(rows(absolute)["Range"], "From line 40")
        XCTAssertEqual(absolute.target, "A.swift")

        let offsetLimit = CodingToolDetail(tool(
            "Read",
            inputText: #"{"file_path":"/w/App/A.swift","offset":10,"limit":20}"#
        ))
        XCTAssertEqual(offsetLimit.rangeBadge, "L10–29")
        XCTAssertEqual(rows(offsetLimit)["Range"], "Lines 10–29")

        let noRange = CodingToolDetail(tool(
            "read_file",
            inputText: #"{"Path":"/w/App/A.swift"}"#
        ))
        XCTAssertNil(noRange.rangeBadge)
        XCTAssertNil(rows(noRange)["Range"])

        let inverted = CodingToolDetail(tool(
            "read_file",
            inputText: #"{"Path":"/w/App/A.swift","StartLine":10,"EndLine":5}"#
        ))
        XCTAssertNil(inverted.rangeBadge)
        XCTAssertNil(rows(inverted)["Range"])

        let negative = CodingToolDetail(tool(
            "read_file",
            inputText: #"{"Path":"/w/App/A.swift","StartLine":-2,"EndLine":5}"#
        ))
        XCTAssertNil(negative.rangeBadge)
        XCTAssertNil(rows(negative)["Range"])
    }

    func testCutJSONStillReadsEarlierFieldsWithEscapesAndSkipsCutValues() {
        let cut = "{\"Path\":\"/w/App/A.swift\",\"Note\":\"escaped \\\"quote\\\" \\\\ slash \\/ newline \\n done\",\"StartLine\":10,\"Later\":\"cut in the middle…"
        let detail = CodingToolDetail(tool("edit_file", inputText: cut))
        XCTAssertEqual(detail.target, "A.swift")
        XCTAssertEqual(detail.rangeBadge, "L10+")
        XCTAssertEqual(detail.rows, [
            CodingToolDetail.Row(label: "Path", value: "/w/App/A.swift"),
            CodingToolDetail.Row(label: "Range", value: "From line 10"),
        ])

        let cutNumber = "{\"Path\":\"/w/App/A.swift\",\"StartLine\":10,\"Limit\":20…"
        let skippedEnd = CodingToolDetail(tool("read_file", inputText: cutNumber))
        XCTAssertEqual(skippedEnd.rangeBadge, "L10+")
        XCTAssertEqual(rows(skippedEnd)["Range"], "From line 10")
    }

    func testCommandRawAndFinishedErrorStatus() {
        let running = CodingToolDetail(tool(
            "run_command",
            isFinished: false,
            inputText: "swift test --filter CodingToolGroups"
        ))
        XCTAssertEqual(running.target, "swift test --filter CodingToolGroups")
        XCTAssertEqual(running.rows, [
            CodingToolDetail.Row(label: "Cmd", value: "swift test --filter CodingToolGroups"),
            CodingToolDetail.Row(label: "Status", value: "Running…"),
        ])

        let failed = CodingToolDetail(tool(
            "command_execution",
            isError: true,
            inputText: #"{"command":"swift build"}"#
        ))
        XCTAssertEqual(failed.target, "swift build")
        XCTAssertEqual(rows(failed)["Cmd"], "swift build")
        XCTAssertEqual(rows(failed)["Status"], "Failed")

        let crlf = CodingToolDetail(tool(
            "run_command",
            inputText: "echo one\r\necho two"
        ))
        XCTAssertEqual(crlf.target, "echo one")
        XCTAssertEqual(rows(crlf)["Cmd"], "echo one\r\necho two")
    }

    func testSearchQueryPathAndMultipleQueries() {
        let grep = CodingToolDetail(tool(
            "Grep",
            inputText: #"{"pattern":"p","path":"src"}"#
        ))
        XCTAssertEqual(grep.name, "Grep")
        XCTAssertEqual(grep.target, "p in src")
        XCTAssertEqual(rows(grep)["Query"], "p (path: src)")
        XCTAssertNil(grep.rangeBadge)

        let noPath = CodingToolDetail(tool(
            "Grep",
            inputText: #"{"pattern":"p"}"#
        ))
        XCTAssertEqual(noPath.target, "p")
        XCTAssertEqual(rows(noPath)["Query"], "p")

        let pathOnly = CodingToolDetail(tool(
            "list_dir",
            path: "src",
            inputText: #"{"path":"src"}"#
        ))
        XCTAssertEqual(pathOnly.target, "src")
        XCTAssertEqual(rows(pathOnly)["Query"], "src")

        let batch = CodingToolDetail(tool(
            "mcp__conductor__batch_search",
            inputText: #"{"queries":["alpha","beta","gamma"]}"#
        ))
        XCTAssertEqual(batch.name, "batch_search")
        XCTAssertEqual(batch.target, "alpha +2")
        XCTAssertEqual(rows(batch)["Query"], "alpha\nbeta\ngamma")

        let offsetGrep = CodingToolDetail(tool(
            "Grep",
            inputText: #"{"pattern":"TODO","offset":10,"head_limit":20}"#
        ))
        XCTAssertEqual(offsetGrep.target, "TODO")
        XCTAssertNil(offsetGrep.rangeBadge)
        XCTAssertNil(rows(offsetGrep)["Range"])
    }

    func testFileChangeListsEveryPath() {
        let detail = CodingToolDetail(tool(
            "file_change",
            inputText: #"{"changes":[{"path":"docs/a.swift"},{"path":"App/b.swift"}]}"#
        ))
        XCTAssertEqual(detail.target, "a.swift +1")
        XCTAssertEqual(detail.rows, [
            CodingToolDetail.Row(label: "Path", value: "docs/a.swift\nApp/b.swift"),
        ])
        XCTAssertNil(detail.rangeBadge)

        let cut = CodingToolDetail(tool(
            "file_change",
            inputText: "{\"changes\":[{\"path\":\"a.swift\",\"diff\":\"x\"},{\"path\":\"b.swift\",\"diff\":\"cut…"
        ))
        XCTAssertEqual(cut.target, "a.swift +1")
        XCTAssertEqual(cut.rows, [
            CodingToolDetail.Row(label: "Path", value: "a.swift\nb.swift"),
        ])
        XCTAssertNil(cut.rangeBadge)
    }

    func testResultLineCountOnlyWhenNotCutAndZeroIsNoOutput() {
        let counted = CodingToolDetail(tool(
            "read_file",
            resultChars: 4812,
            inputText: #"{"Path":"a.swift"}"#,
            resultText: "one\ntwo\nthree"
        ))
        XCTAssertEqual(rows(counted)["Result"], "4,812 chars · 3 lines")
        XCTAssertEqual(counted.preview, "one\ntwo\nthree")

        let cut = CodingToolDetail(tool(
            "read_file",
            resultChars: 4812,
            inputText: #"{"Path":"a.swift"}"#,
            resultText: "one\ntwo\n…"
        ))
        XCTAssertEqual(rows(cut)["Result"], "4,812 chars")

        let empty = CodingToolDetail(tool(
            "read_file",
            resultChars: 0,
            inputText: #"{"Path":"a.swift"}"#
        ))
        XCTAssertEqual(rows(empty)["Result"], "No output")

        let crlf = CodingToolDetail(tool(
            "read_file",
            resultChars: 4812,
            inputText: #"{"Path":"a.swift"}"#,
            resultText: "one\r\ntwo\r\nthree"
        ))
        XCTAssertEqual(rows(crlf)["Result"], "4,812 chars · 3 lines")

        let crlfTrailing = CodingToolDetail(tool(
            "read_file",
            resultChars: 4812,
            inputText: #"{"Path":"a.swift"}"#,
            resultText: "one\r\ntwo\r\nthree\r\n"
        ))
        XCTAssertEqual(rows(crlfTrailing)["Result"], "4,812 chars · 3 lines")
    }

    func testPathFallbackAndUnknownToolInput() {
        let fallback = CodingToolDetail(tool(
            "read_file",
            path: "App/Theme.swift"
        ))
        XCTAssertEqual(fallback.target, "Theme.swift")
        XCTAssertEqual(rows(fallback)["Path"], "App/Theme.swift")

        let summaryFallback = CodingToolDetail(tool(
            "read_file",
            inputSummary: "fallback.swift"
        ))
        XCTAssertEqual(summaryFallback.target, "fallback.swift")
        XCTAssertEqual(rows(summaryFallback)["Path"], "fallback.swift")

        let unknown = CodingToolDetail(tool(
            "Custom",
            inputSummary: "Custom summary",
            inputText: "do the thing"
        ))
        XCTAssertEqual(unknown.target, "Custom summary")
        XCTAssertEqual(unknown.rows, [
            CodingToolDetail.Row(label: "Input", value: "do the thing"),
        ])
    }
}
