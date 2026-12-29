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

        let markersInside = MarkdownBlocks.split("```md\n# x\n- y\n| a | b |\n| --- | --- |\n```")
        XCTAssertEqual(markersInside, [
            .code(language: "md", text: "# x\n- y\n| a | b |\n| --- | --- |"),
        ])
    }

    func testSplitsHeadingsListsQuotesTablesAndRules() {
        XCTAssertEqual(MarkdownBlocks.split("# Title\n### Sub ##\ntext"), [
            .heading(level: 1, text: "Title"),
            .heading(level: 3, text: "Sub"),
            .paragraph("text"),
        ])
        XCTAssertEqual(MarkdownBlocks.split("#nospace"), [.paragraph("#nospace")])
        XCTAssertEqual(MarkdownBlocks.split("####### seven"), [.paragraph("####### seven")])

        XCTAssertEqual(MarkdownBlocks.split("- a\n  - b\n- c"), [
            .list(ordered: false, items: [
                MarkdownListItem(level: 0, text: "a"),
                MarkdownListItem(level: 1, text: "b"),
                MarkdownListItem(level: 0, text: "c"),
            ]),
        ])
        XCTAssertEqual(MarkdownBlocks.split("1. one\n2) two"), [
            .list(ordered: true, items: [
                MarkdownListItem(level: 0, number: 1, text: "one"),
                MarkdownListItem(level: 0, number: 2, text: "two"),
            ]),
        ])
        XCTAssertEqual(MarkdownBlocks.split("- a\n  continued text\n- c"), [
            .list(ordered: false, items: [
                MarkdownListItem(level: 0, text: "a continued text"),
                MarkdownListItem(level: 0, text: "c"),
            ]),
        ])
        XCTAssertEqual(MarkdownBlocks.split("- a\n1. b"), [
            .list(ordered: false, items: [MarkdownListItem(level: 0, text: "a")]),
            .list(ordered: true, items: [MarkdownListItem(level: 0, number: 1, text: "b")]),
        ])

        XCTAssertEqual(MarkdownBlocks.split("> q1\n> q2\nafter"), [
            .quote("q1\nq2"),
            .paragraph("after"),
        ])

        XCTAssertEqual(
            MarkdownBlocks.split("| A | B |\n|:--|--:|\n| 1 | 2 \\| x |\n| 3 |"),
            [
                .table(
                    header: ["A", "B"],
                    alignments: [.leading, .trailing],
                    rows: [
                        ["1", "2 | x"],
                        ["3", ""],
                    ]
                ),
            ]
        )
        XCTAssertEqual(
            MarkdownBlocks.split("| A | B |\nnot a delimiter"),
            [.paragraph("| A | B |\nnot a delimiter")]
        )
        XCTAssertEqual(
            MarkdownBlocks.split("A | B\n:-- | --:\n1 | 2"),
            [
                .table(
                    header: ["A", "B"],
                    alignments: [.leading, .trailing],
                    rows: [["1", "2"]]
                ),
            ]
        )

        XCTAssertEqual(MarkdownBlocks.split("a\n\n---\n\n***"), [
            .paragraph("a"),
            .rule,
            .rule,
        ])
        XCTAssertEqual(MarkdownBlocks.split("text\n---"), [
            .paragraph("text"),
            .rule,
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
