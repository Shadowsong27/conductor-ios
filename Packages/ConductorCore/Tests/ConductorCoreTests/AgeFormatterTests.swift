import XCTest
import ConductorCore

final class AgeFormatterTests: XCTestCase {
    func testBoundaries() {
        let cases: [(TimeInterval, String)] = [
            (0, "0s"),
            (59, "59s"),
            (60, "1m"),
            (3599, "59m"),
            (3600, "1h"),
            (86399, "23h"),
            (86400, "1d"),
            (172800, "2d"),
            (-5, "0s"),
            (59.9, "59s"),
        ]
        for (interval, expected) in cases {
            XCTAssertEqual(AgeFormatter.text(for: interval), expected, "interval \(interval)")
        }
    }

    func testTextFromDateUsesNow() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(AgeFormatter.text(from: now.addingTimeInterval(-90), now: now), "1m")
        XCTAssertEqual(AgeFormatter.text(from: now.addingTimeInterval(30), now: now), "0s")
    }

    func testNonFiniteIntervalsDoNotCrash() {
        XCTAssertEqual(AgeFormatter.text(for: .nan), "0s")
        let huge = "\(Int.max / 86_400)d"
        XCTAssertEqual(AgeFormatter.text(for: .infinity), huge)
        XCTAssertEqual(AgeFormatter.text(for: .greatestFiniteMagnitude), huge)
    }
}
