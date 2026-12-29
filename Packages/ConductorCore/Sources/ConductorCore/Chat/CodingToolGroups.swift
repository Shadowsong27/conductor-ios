import Foundation

public enum CodingPartGroup: Sendable, Equatable {
    case text(String, partIndex: Int)
    case tools([CodingToolCall], firstPartIndex: Int)
    case compact(trigger: String, partIndex: Int)
}

public enum CodingToolGroups {
    private enum VerbClass: Hashable {
        case read
        case edit
        case bash
        case search
        case fetch
        case other(String)
    }

    public static func group(_ parts: [CodingPart]) -> [CodingPartGroup] {
        var groups: [CodingPartGroup] = []
        var index = 0
        while index < parts.count {
            switch parts[index] {
            case .text(let text):
                groups.append(.text(text, partIndex: index))
                index += 1
            case .compact(let trigger):
                groups.append(.compact(trigger: trigger, partIndex: index))
                index += 1
            case .tool(_):
                let firstPartIndex = index
                var tools: [CodingToolCall] = []
                while index < parts.count, case .tool(let tool) = parts[index] {
                    tools.append(tool)
                    index += 1
                }
                groups.append(.tools(tools, firstPartIndex: firstPartIndex))
            }
        }
        return groups
    }

    public static func isRunning(_ tools: [CodingToolCall]) -> Bool {
        tools.contains { !$0.isFinished }
    }

    public static func summary(_ tools: [CodingToolCall]) -> String {
        guard !tools.isEmpty else {
            return ""
        }
        if isRunning(tools) {
            return runningSummary(tools)
        }
        return finishedSummary(tools)
    }

    private static func finishedSummary(_ tools: [CodingToolCall]) -> String {
        var order: [VerbClass] = []
        var counts: [VerbClass: Int] = [:]
        var seenPaths: [VerbClass: Set<String>] = [:]
        for tool in tools {
            let cls = verbClass(tool.name)
            if counts[cls] == nil {
                order.append(cls)
            }
            switch cls {
            case .read, .edit:
                // Repeated reads or edits of one file count as one file.
                if let path = tool.path, !path.isEmpty {
                    if seenPaths[cls, default: []].insert(path).inserted {
                        counts[cls, default: 0] += 1
                    }
                } else {
                    counts[cls, default: 0] += 1
                }
            default:
                counts[cls, default: 0] += 1
            }
        }
        let phrases = order.map { cls -> String in
            phrase(for: cls, count: counts[cls] ?? 0)
        }
        let joined = phrases.joined(separator: ", ")
        guard !joined.isEmpty else {
            return ""
        }
        return String(joined.prefix(1)).uppercased() + String(joined.dropFirst())
    }

    private static func phrase(for cls: VerbClass, count: Int) -> String {
        switch cls {
        case .read:
            return "read \(count) \(count == 1 ? "file" : "files")"
        case .edit:
            return "edited \(count) \(count == 1 ? "file" : "files")"
        case .bash:
            return "ran \(count) \(count == 1 ? "command" : "commands")"
        case .search:
            return "searched \(count) \(count == 1 ? "time" : "times")"
        case .fetch:
            return "fetched \(count) \(count == 1 ? "page" : "pages")"
        case .other(let name):
            if count > 1 {
                return "used \(name) \(count)×"
            }
            return "used \(name)"
        }
    }

    private static func runningSummary(_ tools: [CodingToolCall]) -> String {
        guard let tool = tools.last(where: { !$0.isFinished }) else {
            return ""
        }
        let gerund: String
        switch verbClass(tool.name) {
        case .read:
            gerund = "Reading"
        case .edit:
            gerund = "Editing"
        case .bash:
            gerund = "Running"
        case .search:
            gerund = "Searching"
        case .fetch:
            gerund = "Fetching"
        case .other(let name):
            gerund = "Running \(name)"
        }
        let target = runningTarget(for: tool)
        var header = target.isEmpty ? gerund : "\(gerund) \(target)"
        if tools.count > 1 {
            header += " · \(tools.count) steps"
        }
        return header
    }

    private static func runningTarget(for tool: CodingToolCall) -> String {
        if let path = trimmedNonEmpty(tool.path) {
            let last = (path as NSString).lastPathComponent
            return last.isEmpty ? path : last
        }
        if let input = trimmedNonEmpty(tool.inputSummary) {
            return String(input.prefix(40))
        }
        return ""
    }

    private static func verbClass(_ name: String) -> VerbClass {
        switch name {
        case "Read":
            return .read
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            return .edit
        case "Bash":
            return .bash
        case "Grep", "Glob":
            return .search
        case "WebFetch", "WebSearch":
            return .fetch
        default:
            return .other(name)
        }
    }
}
