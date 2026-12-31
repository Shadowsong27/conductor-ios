import XCTest
import ConductorCore

final class EpicModeFilterTests: XCTestCase {
    private func row(_ id: String, _ mode: EpicMode) -> EpicChatRow {
        EpicChatRow(id: id, projectId: "p1", mode: mode)
    }

    func testChipCountsUseLiveRowsAndDecisionTotals() {
        let rows = [
            row("A1", .autopilot),
            row("A2", .autopilot),
            row("S1", .standard),
            row("S2", .standard),
            row("P1", .paused),
        ]
        let counts = EpicModeFilter.chipCounts(rows: rows, decisionCounts: ["A2": 3, "S1": 1])

        XCTAssertEqual(counts[.all], 5)
        XCTAssertEqual(counts[.needsYou], 4)
        XCTAssertEqual(counts[.autopilot], 2)
        XCTAssertEqual(counts[.standard], 2)
        XCTAssertEqual(counts[.paused], 1)
    }

    func testAllGroupsByModeWaitingFirstAndDropsEmptySections() {
        let rows = [
            row("A1", .autopilot),
            row("A2", .autopilot),
            row("S1", .standard),
            row("S2", .standard),
            row("P1", .paused),
        ]
        let counts = ["A2": 3, "S1": 1]

        let all = EpicModeFilter.sections(rows, filter: .all, decisionCounts: counts)
        XCTAssertEqual(all.map(\.mode), [.autopilot, .standard, .paused])
        XCTAssertEqual(all.map { $0.rows.map(\.id) }, [["A2", "A1"], ["S1", "S2"], ["P1"]])

        let noPaused = EpicModeFilter.sections(
            rows.filter { $0.mode != .paused },
            filter: .all,
            decisionCounts: counts
        )
        XCTAssertEqual(noPaused.map(\.mode), [.autopilot, .standard])
    }

    func testFilteredChipsGiveOneUnlabelledSection() {
        let rows = [
            row("A1", .autopilot),
            row("A2", .autopilot),
            row("S1", .standard),
            row("S2", .standard),
            row("P1", .paused),
        ]
        let counts = ["A2": 3, "S1": 1]

        let needsYou = EpicModeFilter.sections(rows, filter: .needsYou, decisionCounts: counts)
        XCTAssertEqual(needsYou.map(\.mode), [nil])
        XCTAssertEqual(needsYou.map { $0.rows.map(\.id) }, [["A2", "S1"]])

        let paused = EpicModeFilter.sections(rows, filter: .paused, decisionCounts: counts)
        XCTAssertEqual(paused.map { $0.rows.map(\.id) }, [["P1"]])
    }

    func testAllKeepsEveryRowWithoutCap() {
        let rows = (1...12).map { row("S\($0)", .standard) }

        let sections = EpicModeFilter.sections(rows, filter: .all, decisionCounts: [:])

        XCTAssertEqual(sections.count, 1)
        XCTAssertEqual(sections.first?.rows.map(\.id), rows.map(\.id))
    }
}
