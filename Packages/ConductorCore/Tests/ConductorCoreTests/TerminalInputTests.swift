import XCTest
import ConductorCore

final class TerminalInputTests: XCTestCase {
    func testKeybarBytesWithApplicationCursorOnAndOff() {
        let expectedNormal: [(TerminalKey, [UInt8])] = [
            (.escape, [0x1B]),
            (.tab, [0x09]),
            (.controlC, [0x03]),
            (.controlL, [0x0C]),
            (.up, [0x1B, 0x5B, 0x41]),
            (.down, [0x1B, 0x5B, 0x42]),
            (.enter, [0x0D]),
        ]
        for (key, bytes) in expectedNormal {
            XCTAssertEqual(
                Array(TerminalInput.bytes(for: key, applicationCursor: false)),
                bytes,
                "key \(key)"
            )
        }

        XCTAssertEqual(
            Array(TerminalInput.bytes(for: .up, applicationCursor: true)),
            [0x1B, 0x4F, 0x41]
        )
        XCTAssertEqual(
            Array(TerminalInput.bytes(for: .down, applicationCursor: true)),
            [0x1B, 0x4F, 0x42]
        )
        for key in [TerminalKey.escape, .tab, .controlC, .controlL, .enter] {
            XCTAssertEqual(
                TerminalInput.bytes(for: key, applicationCursor: true),
                TerminalInput.bytes(for: key, applicationCursor: false),
                "key \(key) should ignore application cursor mode"
            )
        }
    }

    func testClampedForPeekCapsSizeAtPeekLimit() {
        let cases: [(input: TerminalSize, expected: TerminalSize)] = [
            (TerminalSize(cols: 1000, rows: 1000), TerminalSize(cols: 240, rows: 120)),
            (TerminalSize(cols: 300, rows: 50), TerminalSize(cols: 240, rows: 50)),
            (TerminalSize(cols: 200, rows: 500), TerminalSize(cols: 200, rows: 120)),
            (TerminalSize(cols: 240, rows: 120), TerminalSize(cols: 240, rows: 120)),
            (TerminalSize(cols: 45, rows: 40), TerminalSize(cols: 45, rows: 40)),
            (TerminalSize(cols: 0, rows: 0), TerminalSize(cols: 2, rows: 2)),
        ]
        for testCase in cases {
            XCTAssertEqual(
                testCase.input.clampedForPeek,
                testCase.expected,
                "input \(testCase.input.cols)x\(testCase.input.rows)"
            )
        }
    }

    func testComposerStripsEscapesConvertsLineBreaksAndWrapsOnlyForBracketedPaste() throws {
        let text = "first line\nsecond \u{1B}[201~line\nthird\r\nfourth"
        let expectedText = "first line\rsecond [201~line\rthird\rfourth"
        let expectedReturn = Data([0x0D])

        let plain = TerminalInput.composerItems(for: text, bracketedPaste: false)
        XCTAssertEqual(plain.count, 2)
        XCTAssertEqual(String(decoding: plain[0], as: UTF8.self), expectedText)
        XCTAssertFalse(plain[0].contains(0x1B))
        XCTAssertEqual(plain[1], expectedReturn)

        let bracketed = TerminalInput.composerItems(for: text, bracketedPaste: true)
        XCTAssertEqual(bracketed.count, 2)
        XCTAssertEqual(bracketed[1], expectedReturn)
        let body = bracketed[0]
        let prefix = Data([0x1B, 0x5B]) + Data("200~".utf8)
        let suffix = Data([0x1B, 0x5B]) + Data("201~".utf8)
        XCTAssertTrue(body.starts(with: prefix))
        XCTAssertTrue(body.suffix(suffix.count) == suffix)
        let inner = body.dropFirst(prefix.count).dropLast(suffix.count)
        XCTAssertEqual(String(decoding: inner, as: UTF8.self), expectedText)
        XCTAssertFalse(inner.contains(0x1B))
        XCTAssertEqual(body.filter { $0 == 0x1B }.count, 2)

        XCTAssertTrue(TerminalInput.composerItems(for: "", bracketedPaste: false).isEmpty)
        XCTAssertTrue(TerminalInput.composerItems(for: "\u{1B}", bracketedPaste: true).isEmpty)
    }
}
