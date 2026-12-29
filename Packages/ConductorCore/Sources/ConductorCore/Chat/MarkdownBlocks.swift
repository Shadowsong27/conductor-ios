import Foundation

public enum MarkdownTableAlignment: Sendable, Equatable {
    case leading
    case center
    case trailing
}

public struct MarkdownListItem: Sendable, Equatable {
    public let level: Int
    public let number: Int?
    public let text: String

    public init(level: Int, number: Int? = nil, text: String) {
        self.level = level
        self.number = number
        self.text = text
    }
}

public enum MarkdownBlock: Sendable, Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case list(ordered: Bool, items: [MarkdownListItem])
    case quote(String)
    case table(header: [String], alignments: [MarkdownTableAlignment], rows: [[String]])
    case rule
    case code(language: String?, text: String)
}

public enum MarkdownBlocks {
    private struct Fence {
        let character: Character
        let length: Int
    }

    private struct ListState {
        let ordered: Bool
        var items: [MarkdownListItem]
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
        var listState: ListState?
        var quoteLines: [String]?

        func flushParagraph() {
            let joined = paragraphLines.joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphLines.removeAll()
        }

        func flushList() {
            guard let current = listState else {
                return
            }
            blocks.append(.list(ordered: current.ordered, items: current.items))
            listState = nil
        }

        func flushQuote() {
            guard let current = quoteLines else {
                return
            }
            blocks.append(.quote(current.joined(separator: "\n")))
            quoteLines = nil
        }

        var index = 0
        while index < lines.count {
            let line = lines[index]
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
                index += 1
                continue
            }

            if let opened = Self.openingFence(trimmed) {
                flushParagraph()
                flushList()
                flushQuote()
                fence = opened.fence
                fenceLanguage = opened.language
                codeLines.removeAll()
                index += 1
                continue
            }

            if trimmed.isEmpty {
                flushParagraph()
                flushList()
                flushQuote()
                index += 1
                continue
            }

            if let heading = Self.heading(trimmed) {
                flushParagraph()
                flushList()
                flushQuote()
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if Self.isRule(trimmed) {
                flushParagraph()
                flushList()
                flushQuote()
                blocks.append(.rule)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                flushList()
                if quoteLines == nil {
                    quoteLines = []
                }
                quoteLines?.append(Self.quoteText(trimmed))
                index += 1
                continue
            }
            flushQuote()

            if let table = Self.table(at: index, in: lines) {
                flushParagraph()
                flushList()
                blocks.append(table.block)
                index = table.nextIndex
                continue
            }

            if let parsed = Self.listItem(line) {
                flushParagraph()
                if let current = listState, current.ordered != parsed.ordered {
                    flushList()
                }
                if listState == nil {
                    listState = ListState(ordered: parsed.ordered, items: [])
                }
                listState?.items.append(parsed.item)
                index += 1
                continue
            }

            if var current = listState {
                let indentation = Self.leadingSpaces(line)
                if indentation > 0, !current.items.isEmpty {
                    let lastIndex = current.items.count - 1
                    let last = current.items[lastIndex]
                    let joinedText = last.text.isEmpty ? trimmed : "\(last.text) \(trimmed)"
                    current.items[lastIndex] = MarkdownListItem(
                        level: last.level,
                        number: last.number,
                        text: joinedText
                    )
                    listState = current
                    index += 1
                    continue
                }
                flushList()
            }

            paragraphLines.append(line)
            index += 1
        }

        if fence != nil {
            blocks.append(.code(language: fenceLanguage, text: codeLines.joined(separator: "\n")))
        } else {
            flushParagraph()
        }
        flushList()
        flushQuote()
        return blocks
    }

    private static func heading(_ trimmed: String) -> (level: Int, text: String)? {
        let chars = Array(trimmed)
        var count = 0
        while count < chars.count, chars[count] == "#" {
            count += 1
        }
        guard count >= 1, count <= 6 else {
            return nil
        }
        let rest = String(chars[count...])
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else {
            return nil
        }
        var text = rest.trimmingCharacters(in: .whitespaces)
        let textChars = Array(text)
        var trailingHashStart = textChars.count
        while trailingHashStart > 0, textChars[trailingHashStart - 1] == "#" {
            trailingHashStart -= 1
        }
        if trailingHashStart < textChars.count {
            let prefix = String(textChars[..<trailingHashStart])
            if prefix.isEmpty || prefix.last?.isWhitespace == true {
                text = prefix.trimmingCharacters(in: .whitespaces)
            }
        }
        return (count, text)
    }

    private static func isRule(_ trimmed: String) -> Bool {
        var marker: Character?
        var count = 0
        for character in trimmed {
            if character == " " || character == "\t" {
                continue
            }
            if let marker {
                if character != marker {
                    return false
                }
            } else if character == "-" || character == "*" || character == "_" {
                marker = character
            } else {
                return false
            }
            count += 1
        }
        return marker != nil && count >= 3
    }

    private static func quoteText(_ trimmed: String) -> String {
        var chars = Array(trimmed)
        guard chars.first == ">" else {
            return trimmed
        }
        chars.removeFirst()
        if let first = chars.first, first == " " || first == "\t" {
            chars.removeFirst()
        }
        return String(chars)
    }

    private static func listItem(_ line: String) -> (item: MarkdownListItem, ordered: Bool)? {
        let level = min(leadingSpaces(line) / 2, 3)
        let chars = Array(line)
        var start = 0
        while start < chars.count, chars[start] == " " || chars[start] == "\t" {
            start += 1
        }
        guard start < chars.count else {
            return nil
        }
        if chars[start].isNumber {
            var end = start
            while end < chars.count, chars[end].isNumber {
                end += 1
            }
            guard end > start, end < chars.count else {
                return nil
            }
            let marker = chars[end]
            guard marker == "." || marker == ")" else {
                return nil
            }
            guard end + 1 < chars.count, chars[end + 1] == " " else {
                return nil
            }
            let digits = String(chars[start..<end])
            guard let number = Int(digits) else {
                return nil
            }
            let text = String(chars[(end + 2)...]).trimmingCharacters(in: .whitespaces)
            return (MarkdownListItem(level: level, number: number, text: text), true)
        }
        guard chars[start] == "-" || chars[start] == "*" || chars[start] == "+" else {
            return nil
        }
        guard start + 1 < chars.count, chars[start + 1] == " " else {
            return nil
        }
        let text = String(chars[(start + 2)...]).trimmingCharacters(in: .whitespaces)
        return (MarkdownListItem(level: level, text: text), false)
    }

    private static func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for character in line {
            if character == " " {
                count += 1
            } else if character == "\t" {
                count += 4
            } else {
                break
            }
        }
        return count
    }

    private static func table(
        at index: Int,
        in lines: [String]
    ) -> (block: MarkdownBlock, nextIndex: Int)? {
        let headerLine = lines[index]
        guard hasStructuralPipe(headerLine), index + 1 < lines.count else {
            return nil
        }
        let header = parseTableRow(headerLine)
        guard !header.isEmpty else {
            return nil
        }
        let delimiterLine = lines[index + 1]
        guard let alignments = tableAlignments(delimiterLine, columns: header.count) else {
            return nil
        }
        var rows: [[String]] = []
        var cursor = index + 2
        while cursor < lines.count {
            let raw = lines[cursor]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || !hasStructuralPipe(raw) {
                break
            }
            var cells = parseTableRow(raw)
            if cells.count < header.count {
                cells.append(contentsOf: Array(repeating: "", count: header.count - cells.count))
            } else if cells.count > header.count {
                cells = Array(cells.prefix(header.count))
            }
            rows.append(cells)
            cursor += 1
        }
        return (.table(header: header, alignments: alignments, rows: rows), cursor)
    }

    private static func hasStructuralPipe(_ line: String) -> Bool {
        let chars = Array(line)
        var index = 0
        while index < chars.count {
            if chars[index] == "\\" {
                index += 2
                continue
            }
            if chars[index] == "|" {
                return true
            }
            index += 1
        }
        return false
    }

    private static func hasTrailingUnescapedPipe(_ chars: [Character]) -> Bool {
        guard let last = chars.last, last == "|" else {
            return false
        }
        var backslashes = 0
        var index = chars.count - 2
        while index >= 0, chars[index] == "\\" {
            backslashes += 1
            index -= 1
        }
        return backslashes % 2 == 0
    }

    private static func parseTableRow(_ line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var chars = Array(trimmed)
        let leadingPipe = chars.first == "|"
        let trailingPipe = hasTrailingUnescapedPipe(chars)
        if leadingPipe, !chars.isEmpty {
            chars.removeFirst()
        }
        if trailingPipe, !chars.isEmpty {
            chars.removeLast()
        }
        var cells: [String] = []
        var current = ""
        var index = 0
        while index < chars.count {
            let character = chars[index]
            if character == "\\" {
                if index + 1 < chars.count {
                    let next = chars[index + 1]
                    if next == "|" {
                        current.append("|")
                    } else {
                        current.append("\\")
                        current.append(next)
                    }
                    index += 2
                    continue
                }
                current.append("\\")
                index += 1
                continue
            }
            if character == "|" {
                cells.append(current)
                current = ""
                index += 1
                continue
            }
            current.append(character)
            index += 1
        }
        cells.append(current)
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func tableAlignments(
        _ line: String,
        columns: Int
    ) -> [MarkdownTableAlignment]? {
        guard columns > 0 else {
            return nil
        }
        let cells = parseTableRow(line)
        guard cells.count == columns else {
            return nil
        }
        var alignments: [MarkdownTableAlignment] = []
        for cell in cells {
            guard !cell.isEmpty else {
                return nil
            }
            var chars = Array(cell)
            let leading = chars.first == ":"
            let trailing = chars.last == ":"
            if leading {
                chars.removeFirst()
            }
            if trailing, !chars.isEmpty {
                chars.removeLast()
            }
            guard !chars.isEmpty, chars.allSatisfy({ $0 == "-" }) else {
                return nil
            }
            if leading && trailing {
                alignments.append(.center)
            } else if leading {
                alignments.append(.leading)
            } else if trailing {
                alignments.append(.trailing)
            } else {
                alignments.append(.leading)
            }
        }
        return alignments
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
