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
            if let last = segments.last, trimmed.hasPrefix(last) {
                segments[segments.count - 1] = trimmed
            } else if !trimmed.isEmpty {
                segments.append(trimmed)
            }
            live = ""
            return
        }
        if let last = segments.last, !trimmed.isEmpty, trimmed.hasPrefix(last) {
            segments.removeLast()
        }
        live = trimmed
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
