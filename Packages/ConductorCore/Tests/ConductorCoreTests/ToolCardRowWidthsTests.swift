import XCTest
import ConductorCore

final class ToolCardRowWidthsTests: XCTestCase {
    func testWidthsMatchTheD14Table() {
        let rows: [
            (nameIdeal: Double, summaryIdeal: Double, available: Double, name: Double, summary: Double)
        ] = [
            (nameIdeal: 40, summaryIdeal: 400, available: 320, name: 40, summary: 280),
            (nameIdeal: 40, summaryIdeal: 400, available: 222, name: 40, summary: 182),
            (nameIdeal: 600, summaryIdeal: 400, available: 320, name: 180, summary: 140),
            (nameIdeal: 600, summaryIdeal: 400, available: 222, name: 150, summary: 72),
            (nameIdeal: 600, summaryIdeal: 20, available: 222, name: 180, summary: 42),
            (nameIdeal: 600, summaryIdeal: 0, available: 222, name: 180, summary: 42),
            (nameIdeal: 600, summaryIdeal: 400, available: 0, name: 0, summary: 0),
        ]
        for row in rows {
            let widths = ToolCardRowWidths.widths(
                nameIdeal: row.nameIdeal,
                summaryIdeal: row.summaryIdeal,
                available: row.available
            )
            XCTAssertEqual(widths.name, row.name, "name width for \(row)")
            XCTAssertEqual(widths.summary, row.summary, "summary width for \(row)")
            XCTAssertGreaterThanOrEqual(widths.name, 0, "name width never negative for \(row)")
            XCTAssertGreaterThanOrEqual(widths.summary, 0, "summary width never negative for \(row)")
        }
    }
}
