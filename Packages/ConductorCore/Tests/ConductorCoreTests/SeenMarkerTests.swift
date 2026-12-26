import XCTest
import ConductorCore

final class SeenMarkerTests: XCTestCase {
    func testMarksOnceWhenActiveAndRemarksOnlyWhenLastTurnChanges() throws {
        var marker = SeenMarker()
        let first = Date(timeIntervalSince1970: 1_000)
        let second = Date(timeIntervalSince1970: 2_000)

        let initial = try XCTUnwrap(
            marker.nextMark(isActive: true, chatId: "c1", lastTurnAt: first)
        )
        XCTAssertEqual(initial.id, "c1")
        XCTAssertEqual(initial.lastTurnAt, first)
        XCTAssertTrue(marker.hasMarked)
        XCTAssertEqual(marker.lastMarkedTurnAt, first)

        XCTAssertNil(marker.nextMark(isActive: true, chatId: "c1", lastTurnAt: first))

        let changed = try XCTUnwrap(
            marker.nextMark(isActive: true, chatId: "c1", lastTurnAt: second)
        )
        XCTAssertEqual(changed.id, "c1")
        XCTAssertEqual(changed.lastTurnAt, second)
        XCTAssertNil(marker.nextMark(isActive: true, chatId: "c1", lastTurnAt: second))

        let cleared = try XCTUnwrap(
            marker.nextMark(isActive: true, chatId: "c1", lastTurnAt: nil)
        )
        XCTAssertNil(cleared.lastTurnAt)
        XCTAssertNil(marker.nextMark(isActive: true, chatId: "c1", lastTurnAt: nil))
    }

    func testNeverMarksWhenInactive() throws {
        var marker = SeenMarker()
        let turn = Date(timeIntervalSince1970: 1_000)

        XCTAssertNil(marker.nextMark(isActive: false, chatId: "c1", lastTurnAt: turn))
        XCTAssertFalse(marker.hasMarked)
        XCTAssertNil(marker.lastMarkedTurnAt)

        let marked = try XCTUnwrap(
            marker.nextMark(isActive: true, chatId: "c1", lastTurnAt: turn)
        )
        XCTAssertEqual(marked.id, "c1")
        XCTAssertEqual(marked.lastTurnAt, turn)
    }
}
