import XCTest
import ConductorCore

final class TicketKeyLinksTests: XCTestCase {
    func testLinkifyLinksOnlyBareKeysAndLeavesTheRestUnchanged() {
        let text = "See CND-4911 now, not `CND-1`, [docs](https://x.example/CND-2) or https://x.example/CND-3."
        XCTAssertEqual(
            TicketKeyLinks.linkify(text),
            "See [CND-4911](conductor-ticket://CND-4911) now, not `CND-1`, [docs](https://x.example/CND-2) or https://x.example/CND-3."
        )
    }

    func testLinkifyLeavesNonTicketTokensUnchanged() {
        XCTAssertEqual(TicketKeyLinks.linkify("utf-8 and A-B"), "utf-8 and A-B")
    }

    func testKeyFromSchemeURLOnly() throws {
        XCTAssertEqual(
            TicketKeyLinks.key(from: try XCTUnwrap(URL(string: "conductor-ticket://CND-4911"))),
            "CND-4911"
        )
        XCTAssertNil(TicketKeyLinks.key(from: try XCTUnwrap(URL(string: "https://CND-4911"))))
        XCTAssertNil(TicketKeyLinks.key(from: try XCTUnwrap(URL(string: "conductor-ticket://not-a-key"))))
    }
}
