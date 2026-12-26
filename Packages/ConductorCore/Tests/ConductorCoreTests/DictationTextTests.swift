import XCTest
import ConductorCore

final class DictationTextTests: XCTestCase {
    func testUpdatesOverBaseKeepEndedSegmentsAndMergeNewTranscript() {
        var growing = DictationText(base: "Hello")
        growing.update(transcript: "wor", endsSegment: false)
        XCTAssertEqual(growing.text, "Hello wor")
        growing.update(transcript: "world", endsSegment: false)
        XCTAssertEqual(growing.text, "Hello world")

        var ended = DictationText(base: "Hello")
        ended.update(transcript: "first", endsSegment: true)
        XCTAssertEqual(ended.text, "Hello first")
        ended.update(transcript: "second", endsSegment: false)
        XCTAssertEqual(ended.text, "Hello first second")
        ended.update(transcript: "second part", endsSegment: false)
        XCTAssertEqual(ended.text, "Hello first second part")

        var continued = DictationText(base: "Hello")
        continued.update(transcript: "first", endsSegment: true)
        continued.update(transcript: "first longer", endsSegment: false)
        XCTAssertEqual(continued.text, "Hello first longer")

        var emptyBase = DictationText(base: "")
        emptyBase.update(transcript: "hi", endsSegment: false)
        XCTAssertEqual(emptyBase.text, "hi")
    }

    func testShortKeptSegmentsAreNotSwallowedByCharacterPrefixMatch() {
        var ended = DictationText(base: "")
        ended.update(transcript: "no", endsSegment: true)
        ended.update(transcript: "now run the tests", endsSegment: true)
        XCTAssertEqual(ended.text, "no now run the tests")

        var partial = DictationText(base: "")
        partial.update(transcript: "no", endsSegment: true)
        partial.update(transcript: "now run the tests", endsSegment: false)
        XCTAssertEqual(partial.text, "no now run the tests")

        var shortSegment = DictationText(base: "")
        shortSegment.update(transcript: "I", endsSegment: true)
        shortSegment.update(transcript: "It fails", endsSegment: false)
        XCTAssertEqual(shortSegment.text, "I It fails")

        var shortEnded = DictationText(base: "")
        shortEnded.update(transcript: "I", endsSegment: true)
        shortEnded.update(transcript: "It fails", endsSegment: true)
        XCTAssertEqual(shortEnded.text, "I It fails")
    }
}
