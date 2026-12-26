import Foundation

/// Merges on-device dictation transcripts into the composer's existing text.
///
/// On-device results can restart from empty after a pause. An ended segment
/// (a result with speechRecognitionMetadata) is kept. A later transcript that
/// begins with the kept segment replaces it; any other transcript is added
/// after a space.
public struct DictationText: Sendable, Equatable {
    private let base: String
    private var segments: [String] = []
    private var live: String = ""

    public init(base: String = "") {
        self.base = base
    }

    public mutating func update(transcript: String, endsSegment: Bool) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if endsSegment {
            if let last = segments.last, isContinuation(trimmed, of: last) {
                segments[segments.count - 1] = trimmed
            } else if !trimmed.isEmpty {
                segments.append(trimmed)
            }
            live = ""
            return
        }
        if let last = segments.last, !trimmed.isEmpty, isContinuation(trimmed, of: last) {
            segments.removeLast()
        }
        live = trimmed
    }

    /// True when `transcript` is the same utterance as `segment` or continues
    /// it on a word boundary. A bare character prefix is not a continuation:
    /// kept "no" followed by "now run the tests" must keep both.
    private func isContinuation(_ transcript: String, of segment: String) -> Bool {
        guard !segment.isEmpty else {
            return false
        }
        if transcript == segment {
            return true
        }
        guard transcript.hasPrefix(segment) else {
            return false
        }
        guard let next = transcript.dropFirst(segment.count).first else {
            return false
        }
        return next.isWhitespace
    }

    public var text: String {
        var result = ""
        append(base, to: &result)
        for segment in segments {
            append(segment, to: &result)
        }
        append(live, to: &result)
        return result
    }

    private func append(_ piece: String, to result: inout String) {
        guard !piece.isEmpty else {
            return
        }
        if result.isEmpty {
            result = piece
            return
        }
        if let last = result.last, last.isWhitespace {
            result.append(piece)
        } else {
            result.append(" ")
            result.append(piece)
        }
    }
}
