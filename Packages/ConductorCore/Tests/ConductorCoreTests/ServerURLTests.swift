import XCTest
import ConductorCore

final class ServerURLTests: XCTestCase {
    func testParsesHTTPSOriginsKeepingOnlyHostAndPort() throws {
        let cases: [(String, String, Int?)] = [
            ("conductor.example.test", "https://conductor.example.test", nil),
            ("  https://conductor.example.test  ", "https://conductor.example.test", nil),
            ("https://conductor.example.test:8443", "https://conductor.example.test:8443", 8443),
            (
                "https://conductor.example.test/some/path?x=1&y=2",
                "https://conductor.example.test",
                nil
            ),
        ]
        for (text, expectedOrigin, expectedPort) in cases {
            let parsed = try ServerURL(text)
            XCTAssertEqual(parsed.origin, expectedOrigin)
            XCTAssertEqual(parsed.url.absoluteString, expectedOrigin)
            XCTAssertEqual(parsed.host, "conductor.example.test")
            XCTAssertEqual(parsed.port, expectedPort)
        }
    }

    func testRejectsNonHTTPSMalformedAndUserInfoURLs() {
        let invalid = [
            "http://conductor.example.test",
            "",
            "   ",
            "https://",
            "https://user:secret@conductor.example.test",
            "https://user@conductor.example.test",
        ]
        for text in invalid {
            XCTAssertThrowsError(try ServerURL(text), "input: \(text)") { error in
                XCTAssertEqual(error as? ServerURLError, .invalidURL)
            }
        }
    }
}
