import XCTest
import ConductorCore

final class MarkdownBlocksTests: XCTestCase {
    func testSplitsParagraphsAndBacktickCodeBlock() {
        let blocks = MarkdownBlocks.split("intro\n```swift\nlet a = 1\n```\noutro")
        XCTAssertEqual(blocks, [
            .paragraph("intro"),
            .code(language: "swift", text: "let a = 1"),
            .paragraph("outro"),
        ])

        let crlf = MarkdownBlocks.split("intro\r\n```swift\r\nlet a = 1\r\n```\r\noutro")
        XCTAssertEqual(crlf, [
            .paragraph("intro"),
            .code(language: "swift", text: "let a = 1"),
            .paragraph("outro"),
        ])

        let nested = MarkdownBlocks.split("````md\n```\ninner\n```\n````\nout")
        XCTAssertEqual(nested, [
            .code(language: "md", text: "```\ninner\n```"),
            .paragraph("out"),
        ])

        let infoInside = MarkdownBlocks.split("```\n```swift\nlet a = 1\n```\nafter")
        XCTAssertEqual(infoInside, [
            .code(language: nil, text: "```swift\nlet a = 1"),
            .paragraph("after"),
        ])

        let backtickInInfo = MarkdownBlocks.split("```make test``` runs the suite.\nsecond line")
        XCTAssertEqual(backtickInInfo, [
            .paragraph("```make test``` runs the suite.\nsecond line"),
        ])
    }

    func testSplitsTildeFenceAndUnclosedFenceToEnd() {
        let tilde = MarkdownBlocks.split("before\n~~~\nline one\nline two\n~~~\nafter")
        XCTAssertEqual(tilde, [
            .paragraph("before"),
            .code(language: nil, text: "line one\nline two"),
            .paragraph("after"),
        ])

        let longerClosing = MarkdownBlocks.split("~~~js\nconst a = 1\n  ~~~~  \nafter")
        XCTAssertEqual(longerClosing, [
            .code(language: "js", text: "const a = 1"),
            .paragraph("after"),
        ])

        let unclosed = MarkdownBlocks.split("lead\n```js\nconst a = 1\nconst b = 2")
        XCTAssertEqual(unclosed, [
            .paragraph("lead"),
            .code(language: "js", text: "const a = 1\nconst b = 2"),
        ])
    }

    func testSplitsEmptyAndPlainText() {
        XCTAssertTrue(MarkdownBlocks.split("").isEmpty)
        XCTAssertEqual(MarkdownBlocks.split("just a paragraph"), [.paragraph("just a paragraph")])
    }
}
