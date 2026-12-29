import XCTest
import ConductorCore

final class ImportedHistoryTests: XCTestCase {
    private func message(role: String, imported: Bool) -> CodingMessage {
        CodingMessage(role: role, text: role, imported: imported)
    }

    func testMarkersFindImportedStartCountAndFirstLiveMessageAfterImport() {
        let cases: [([CodingMessage], importedStart: Int?, importedCount: Int, resumedAt: Int?)] = [
            (
                [
                    message(role: "user", imported: true),
                    message(role: "assistant", imported: true),
                    message(role: "user", imported: false),
                    message(role: "assistant", imported: false),
                ],
                importedStart: 0,
                importedCount: 2,
                resumedAt: 2
            ),
            (
                [
                    message(role: "user", imported: true),
                    message(role: "assistant", imported: true),
                ],
                importedStart: 0,
                importedCount: 2,
                resumedAt: nil
            ),
            (
                [
                    message(role: "user", imported: false),
                    message(role: "assistant", imported: false),
                ],
                importedStart: nil,
                importedCount: 0,
                resumedAt: nil
            ),
            (
                [],
                importedStart: nil,
                importedCount: 0,
                resumedAt: nil
            ),
        ]

        for (messages, expectedStart, expectedCount, expectedResumed) in cases {
            let markers = ImportedHistory.markers(messages)
            XCTAssertEqual(markers.importedStart, expectedStart)
            XCTAssertEqual(markers.importedCount, expectedCount)
            XCTAssertEqual(markers.resumedAt, expectedResumed)
        }
    }
}
