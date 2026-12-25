import XCTest
import ConductorCore

final class TerminalControlFrameTests: XCTestCase {
    private func decodeFrame(_ json: String) throws -> TerminalControlFrame {
        try ConductorJSON.decoder().decode(
            TerminalControlFrame.self,
            from: Data(json.utf8)
        )
    }

    private func assertTypedError(
        _ json: String,
        _ expected: TerminalControlFrameError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        do {
            _ = try decodeFrame(json)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as TerminalControlFrameError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("expected TerminalControlFrameError, got \(error)", file: file, line: line)
        }
    }

    func testEncodesAndDecodesAllNineFramesWithExactKeys() throws {
        let cases: [(TerminalControlFrame, Set<String>)] = [
            (.resize(cols: 120, rows: 40), ["type", "cols", "rows"]),
            (.claim(cols: 90, rows: 30), ["type", "cols", "rows"]),
            (.mode(observe: true), ["type", "observe"]),
            (.ping, ["type"]),
            (.pong, ["type"]),
            (.meta(session: "fixture-session", cols: 100, rows: 32), ["type", "session", "cols", "rows"]),
            (.ready(cols: 100, rows: 32), ["type", "cols", "rows"]),
            (.closed(reason: .engineLost), ["type", "reason"]),
            (.error(code: "bad_frame", reason: "fixture reason"), ["type", "code", "reason"]),
        ]

        for (frame, expectedKeys) in cases {
            let data = try ConductorJSON.encoder().encode(frame)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(Set(object.keys), expectedKeys, "keys for \(frame)")
            let decoded = try ConductorJSON.decoder().decode(TerminalControlFrame.self, from: data)
            XCTAssertEqual(decoded, frame)
        }
    }

    func testThrowsTypedErrorsForInvalidFrames() {
        assertTypedError("{\"type\": \"future_frame\"}", .unknownType("future_frame"))
        assertTypedError("{\"cols\": 80, \"rows\": 24}", .missingType)
        assertTypedError("{\"type\": \"resize\", \"cols\": 80}", .missingField("rows"))
    }

    func testDecodesClosedFrameWithUnknownReasonRawValue() throws {
        let frame = try decodeFrame("{\"type\": \"closed\", \"reason\": \"server_shutdown\"}")
        XCTAssertEqual(frame, .closed(reason: .unrecognized("server_shutdown")))
        guard case .closed(let reason) = frame else {
            return XCTFail("expected closed frame")
        }
        XCTAssertEqual(reason.rawValue, "server_shutdown")
    }
}
