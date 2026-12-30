import Foundation

/// Everything the expanded tool row draws, parsed from the stored or streamed tool call.
public struct CodingToolDetail: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        public let label: String
        public let value: String

        public init(label: String, value: String) {
            self.label = label
            self.value = value
        }
    }

    public let name: String
    public let target: String
    public let rangeBadge: String?
    public let rows: [Row]
    public let preview: String?

    public init(_ tool: CodingToolCall) {
        let kind = CodingToolKind.kind(tool.name)
        name = CodingToolKind.displayName(tool.name)
        let input = ParsedInput(tool.inputText)
        let fallbackPath = trimmedNonEmpty(tool.path)
        let fallbackSummary = trimmedNonEmpty(tool.inputSummary)
        let rawInput = trimmedNonEmpty(tool.inputText)

        let range: (badge: String, text: String)?
        if kind == .read || kind == .edit {
            range = Self.lineRange(in: input)
        } else {
            range = nil
        }

        var builtTarget = ""
        var builtRows: [Row] = []

        switch kind {
        case .read, .edit:
            if kind == .edit, !input.changes.isEmpty {
                let paths = input.changes
                let first = Self.fileName(paths[0])
                builtTarget = paths.count > 1 ? "\(first) +\(paths.count - 1)" : first
                builtRows.append(Row(label: "Path", value: paths.joined(separator: "\n")))
            } else {
                let path = input.string(["path", "absolutepath", "filepath", "targetfile"])
                    ?? fallbackPath
                    ?? fallbackSummary
                if let path {
                    builtTarget = Self.fileName(path)
                    builtRows.append(Row(label: "Path", value: path))
                }
                if let range {
                    builtRows.append(Row(label: "Range", value: range.text))
                }
            }

        case .command:
            let command = input.string(["command", "cmd", "commandline"])
                ?? input.raw
                ?? fallbackPath
                ?? fallbackSummary
            if let command {
                builtTarget = Self.firstLine(command)
                builtRows.append(Row(label: "Cmd", value: command))
            }

        case .search:
            let explicitQueries = input.queries()
            let inputPath = input.string(["path", "absolutepath", "filepath", "targetfile"])
            if explicitQueries.isEmpty {
                if let single = inputPath ?? fallbackPath ?? fallbackSummary {
                    builtTarget = single
                    builtRows.append(Row(label: "Query", value: single))
                }
            } else {
                let searchPath = inputPath ?? fallbackPath
                if let first = explicitQueries.first {
                    var targetText = first
                    if let searchPath {
                        targetText += " in \(searchPath)"
                    }
                    if explicitQueries.count > 1 {
                        targetText += " +\(explicitQueries.count - 1)"
                    }
                    builtTarget = targetText
                    let rowValue: String
                    if explicitQueries.count == 1 {
                        rowValue = searchPath.map { "\(first) (path: \($0))" } ?? first
                    } else {
                        let list = explicitQueries.joined(separator: "\n")
                        rowValue = searchPath.map { "\(list)\n(path: \($0))" } ?? list
                    }
                    builtRows.append(Row(label: "Query", value: rowValue))
                }
            }

        case .fetch:
            if let url = input.string(["url"]) {
                builtTarget = url
                builtRows.append(Row(label: "URL", value: url))
            } else if let first = input.queries().first {
                builtTarget = first
                builtRows.append(Row(label: "Query", value: first))
            } else if let raw = input.raw {
                builtTarget = raw
                builtRows.append(Row(label: "Query", value: raw))
            } else if let fallback = fallbackPath ?? fallbackSummary {
                builtTarget = fallback
                builtRows.append(Row(label: "Query", value: fallback))
            }

        case .other:
            builtTarget = fallbackSummary ?? ""
            if let raw = rawInput {
                builtRows.append(Row(label: "Input", value: raw))
            }
        }

        if !tool.isFinished {
            builtRows.append(Row(label: "Status", value: "Running…"))
        } else if tool.isError {
            builtRows.append(Row(label: "Status", value: "Failed"))
        }

        if let resultChars = tool.resultChars {
            var value: String
            if resultChars == 0 {
                value = "No output"
            } else {
                value = "\(Self.grouped(resultChars)) \(resultChars == 1 ? "char" : "chars")"
            }
            if resultChars != 0,
               let resultText = tool.resultText,
               !resultText.isEmpty,
               !resultText.hasSuffix("…")
            {
                let lines = Self.lineCount(resultText)
                value += " · \(lines) \(lines == 1 ? "line" : "lines")"
            }
            builtRows.append(Row(label: "Result", value: value))
        }

        target = builtTarget
        rangeBadge = range?.badge
        rows = builtRows
        if let resultText = tool.resultText, !resultText.isEmpty {
            preview = resultText
        } else {
            preview = nil
        }
    }

    private static func lineRange(in input: ParsedInput) -> (badge: String, text: String)? {
        guard let start = input.number(["startline", "start", "offset"]), start >= 0 else {
            return nil
        }
        var end: Int?
        if let explicitEnd = input.number(["endline", "end"]) {
            end = explicitEnd
        } else if let limit = input.number(["limit"]) {
            end = start + limit - 1
        }
        if let end {
            guard end >= 0, end >= start else {
                return nil
            }
            return ("L\(start)–\(end)", "Lines \(start)–\(end)")
        }
        return ("L\(start)+", "From line \(start)")
    }

    private static func fileName(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return last.isEmpty ? path : last
    }

    private static func firstLine(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar == "\n" || scalar == "\r" {
                break
            }
            result.append(scalar)
        }
        return String(result)
    }

    private static func lineCount(_ text: String) -> Int {
        let scalars = text.unicodeScalars
        var breaks = 0
        var index = scalars.startIndex
        while index < scalars.endIndex {
            let scalar = scalars[index]
            if scalar == "\n" {
                breaks += 1
            } else if scalar == "\r" {
                let next = scalars.index(after: index)
                if next == scalars.endIndex || scalars[next] != "\n" {
                    breaks += 1
                }
            }
            index = scalars.index(after: index)
        }
        guard let last = scalars.last else {
            return 1
        }
        let endsWithBreak = last == "\n" || last == "\r"
        return endsWithBreak ? breaks : breaks + 1
    }

    private static func grouped(_ value: Int) -> String {
        let negative = value < 0
        let digits = Array(String(abs(value)))
        var result = ""
        for (index, digit) in digits.enumerated() {
            if index > 0 && (digits.count - index) % 3 == 0 {
                result.append(",")
            }
            result.append(digit)
        }
        return negative ? "-" + result : result
    }
}

private struct ParsedInput {
    var strings: [String: String] = [:]
    var numbers: [String: Int] = [:]
    var lists: [String: [String]] = [:]
    var changes: [String] = []
    var raw: String?

    init(_ text: String?) {
        guard let trimmed = trimmedNonEmpty(text) else {
            return
        }
        if trimmed.hasPrefix("{") {
            if let object = Self.decodeObject(trimmed) {
                absorb(object)
            } else {
                absorbCutJSON(trimmed)
            }
        } else {
            raw = trimmed
        }
    }

    func string(_ keys: [String]) -> String? {
        for key in keys {
            if let value = strings[key], let trimmed = trimmedNonEmpty(value) {
                return trimmed
            }
        }
        return nil
    }

    func number(_ keys: [String]) -> Int? {
        for key in keys {
            if let value = numbers[key] {
                return value
            }
        }
        return nil
    }

    func queries() -> [String] {
        if let list = lists["queries"] {
            let cleaned = list.compactMap { trimmedNonEmpty($0) }
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        if let single = string(["queries"]) {
            return [single]
        }
        if let pattern = string(["pattern", "query"]) {
            return [pattern]
        }
        return []
    }

    private static func normalize(_ key: String) -> String {
        key.lowercased().replacingOccurrences(of: "_", with: "")
    }

    private static func decodeObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data),
              let object = value as? [String: Any]
        else {
            return nil
        }
        return object
    }

    private mutating func absorb(_ object: [String: Any]) {
        for (key, value) in object {
            let normalized = Self.normalize(key)
            if let text = value as? String {
                strings[normalized] = text
            } else if let number = value as? NSNumber {
                numbers[normalized] = number.intValue
            } else if let array = value as? [Any] {
                if normalized == "changes" {
                    changes = array.compactMap { entry -> String? in
                        guard let entry = entry as? [String: Any] else {
                            return nil
                        }
                        return Self.pathFromDictionary(entry)
                    }
                } else if let values = array as? [String] {
                    lists[normalized] = values
                }
            }
        }
    }

    private static func pathFromDictionary(_ object: [String: Any]) -> String? {
        for key in ["path", "absolutepath", "filepath", "targetfile"] {
            if let value = object.first(where: { normalize($0.key) == key })?.value as? String,
               let trimmed = trimmedNonEmpty(value)
            {
                return trimmed
            }
        }
        return nil
    }

    /// Reads every complete top-level `"key":"value"` and `"key":number` pair from JSON that
    /// was cut before its closing brace. A string value cut mid-way is skipped.
    private mutating func absorbCutJSON(_ text: String) {
        let chars = Array(text)
        var index = 0
        while index < chars.count {
            while index < chars.count, chars[index] != "\"" {
                if chars[index] == "…" {
                    return
                }
                index += 1
            }
            guard index < chars.count else {
                return
            }
            guard let key = Self.readString(chars, from: index) else {
                return
            }
            index = key.end
            var cursor = index
            while cursor < chars.count, chars[cursor].isWhitespace {
                cursor += 1
            }
            guard cursor < chars.count, chars[cursor] == ":" else {
                continue
            }
            cursor += 1
            while cursor < chars.count, chars[cursor].isWhitespace {
                cursor += 1
            }
            guard cursor < chars.count else {
                return
            }
            let first = chars[cursor]
            if first == "\"" {
                guard let value = Self.readString(chars, from: cursor) else {
                    return
                }
                strings[Self.normalize(key.value)] = value.value
                index = value.end
            } else if first == "[", Self.normalize(key.value) == "changes" {
                let parsed = Self.parseCutChanges(chars, from: cursor)
                changes = parsed.paths
                index = parsed.end
            } else if first == "-" || first.isNumber {
                var end = cursor
                if chars[end] == "-" {
                    end += 1
                }
                while end < chars.count, chars[end].isNumber {
                    end += 1
                }
                let token = String(chars[cursor..<end])
                let terminated = end < chars.count && (
                    chars[end] == ","
                        || chars[end] == "}"
                        || chars[end] == "]"
                        || chars[end].isWhitespace
                )
                if terminated, let number = Int(token) {
                    numbers[Self.normalize(key.value)] = number
                }
                index = end
            } else {
                index = cursor + 1
            }
        }
    }

    /// Collects the complete `path` value of each entry in a cut `changes` array, in order.
    private static func parseCutChanges(
        _ chars: [Character],
        from start: Int
    ) -> (paths: [String], end: Int) {
        let pathKeys: Set<String> = ["path", "absolutepath", "filepath", "targetfile"]
        var paths: [String] = []
        var index = start + 1
        while index < chars.count {
            let character = chars[index]
            if character == "…" {
                return (paths, chars.count)
            }
            if character == "]" {
                return (paths, index + 1)
            }
            if character != "\"" {
                index += 1
                continue
            }
            guard let key = Self.readString(chars, from: index) else {
                return (paths, chars.count)
            }
            index = key.end
            var cursor = index
            while cursor < chars.count, chars[cursor].isWhitespace {
                cursor += 1
            }
            guard cursor < chars.count, chars[cursor] == ":" else {
                continue
            }
            cursor += 1
            while cursor < chars.count, chars[cursor].isWhitespace {
                cursor += 1
            }
            guard cursor < chars.count else {
                return (paths, chars.count)
            }
            let first = chars[cursor]
            if first == "\"" {
                guard let value = Self.readString(chars, from: cursor) else {
                    return (paths, chars.count)
                }
                if pathKeys.contains(Self.normalize(key.value)) {
                    let trimmed = value.value.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        paths.append(trimmed)
                    }
                }
                index = value.end
            } else if first == "-" || first.isNumber {
                var end = cursor
                if chars[end] == "-" {
                    end += 1
                }
                while end < chars.count, chars[end].isNumber {
                    end += 1
                }
                index = end
            } else {
                index = cursor + 1
            }
        }
        return (paths, chars.count)
    }

    private static func readString(
        _ chars: [Character],
        from start: Int
    ) -> (value: String, end: Int)? {
        guard start < chars.count, chars[start] == "\"" else {
            return nil
        }
        var index = start + 1
        var result = String()
        while index < chars.count {
            let character = chars[index]
            if character == "\\" {
                index += 1
                guard index < chars.count else {
                    return nil
                }
                let escaped = chars[index]
                switch escaped {
                case "\"":
                    result.append("\"")
                case "\\":
                    result.append("\\")
                case "/":
                    result.append("/")
                case "n":
                    result.append("\n")
                case "r":
                    result.append("\r")
                case "t":
                    result.append("\t")
                case "b":
                    result.append("\u{08}")
                case "f":
                    result.append("\u{0C}")
                case "u":
                    guard index + 4 < chars.count else {
                        return nil
                    }
                    let hex = String(chars[(index + 1)...(index + 4)])
                    if let code = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(code) {
                        result.unicodeScalars.append(scalar)
                    } else {
                        result.append("u")
                    }
                    index += 4
                default:
                    result.append(escaped)
                }
            } else if character == "\"" {
                return (result, index + 1)
            } else {
                result.append(character)
            }
            index += 1
        }
        return nil
    }
}
