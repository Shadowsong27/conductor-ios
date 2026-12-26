import Foundation

public enum MarkdownBlock: Sendable, Equatable {
    case paragraph(String)
    case code(language: String?, text: String)
}

public enum MarkdownBlocks {
    private struct Fence {
        let character: Character
        let length: Int
    }

    public static func split(_ text: String) -> [MarkdownBlock] {
        guard !text.isEmpty else {
            return []
        }
        let lines = text
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map(String.init)
        var blocks: [MarkdownBlock] = []
        var paragraphLines: [String] = []
        var fence: Fence?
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

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if let current = fence {
                if Self.isClosingFence(trimmed, fence: current) {
                    blocks.append(.code(language: fenceLanguage, text: codeLines.joined(separator: "\n")))
                    fence = nil
                    fenceLanguage = nil
                    codeLines.removeAll()
                } else {
                    codeLines.append(line)
                }
                continue
            }

            if let opened = Self.openingFence(trimmed) {
                flushParagraph()
                fence = opened.fence
                fenceLanguage = opened.language
                codeLines.removeAll()
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
            } else {
                paragraphLines.append(line)
            }
        }

        if fence != nil {
            blocks.append(.code(language: fenceLanguage, text: codeLines.joined(separator: "\n")))
        } else {
            flushParagraph()
        }
        return blocks
    }

    private static func openingFence(
        _ trimmed: String
    ) -> (fence: Fence, language: String?)? {
        guard let first = trimmed.first, first == "`" || first == "~" else {
            return nil
        }
        let length = trimmed.prefix { $0 == first }.count
        guard length >= 3 else {
            return nil
        }
        let remainder = trimmed.dropFirst(length)
            .trimmingCharacters(in: .whitespaces)
        if first == "`" && remainder.contains("`") {
            return nil
        }
        return (
            Fence(character: first, length: length),
            remainder.isEmpty ? nil : remainder
        )
    }

    private static func isClosingFence(_ trimmed: String, fence: Fence) -> Bool {
        guard !trimmed.isEmpty else {
            return false
        }
        var count = 0
        for character in trimmed {
            guard character == fence.character else {
                return false
            }
            count += 1
        }
        return count >= fence.length
    }
}
