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
    }

    func testSplitsTildeFenceAndUnclosedFenceToEnd() {
        let tilde = MarkdownBlocks.split("before\n~~~\nline one\nline two\n~~~\nafter")
        XCTAssertEqual(tilde, [
            .paragraph("before"),
            .code(language: nil, text: "line one\nline two"),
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
