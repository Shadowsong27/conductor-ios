import Foundation

public enum MarkdownBlock: Sendable, Equatable {
    case paragraph(String)
    case code(language: String?, text: String)
}

public enum MarkdownBlocks {
    public static func split(_ text: String) -> [MarkdownBlock] {
        guard !text.isEmpty else {
            return []
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [MarkdownBlock] = []
        var paragraphLines: [String] = []
        var fenceMarker: String?
        var fenceLanguage: String?
        var codeLines: [String] = []

        func flushParagraph() {
            let joined = paragraphLines.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphLines.removeAll()
        }

        for rawLine in lines {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let marker = fenceMarker {
                if trimmed.hasPrefix(marker) {
                    blocks.append(.code(language: fenceLanguage, text: codeLines.joined(separator: "\n")))
                    fenceMarker = nil
                    fenceLanguage = nil
                    codeLines.removeAll()
                } else {
                    codeLines.append(line)
                }
                continue
            }

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let marker = trimmed.hasPrefix("```") ? "```" : "~~~"
                fenceMarker = marker
                let remainder = trimmed.dropFirst(marker.count)
                    .trimmingCharacters(in: .whitespaces)
                fenceLanguage = remainder.isEmpty ? nil : remainder
                codeLines.removeAll()
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
            } else {
                paragraphLines.append(line)
            }
        }

        if fenceMarker != nil {
            blocks.append(.code(language: fenceLanguage, text: codeLines.joined(separator: "\n")))
        } else {
            flushParagraph()
        }
        return blocks
    }
}
