import Foundation

public enum CodingPartGroup: Sendable, Equatable {
    case text(String, partIndex: Int)
    case tools([CodingToolCall], firstPartIndex: Int)
    case compact(trigger: String, partIndex: Int)
}

public struct CodingToolSummary: Sendable, Equatable {
    public let count: String
    public let detail: String

    public var text: String {
        detail.isEmpty ? count : "\(count) · \(detail)"
    }

    public init(count: String, detail: String) {
        self.count = count
        self.detail = detail
    }
}

public enum CodingToolGroups {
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

    public static func summary(_ tools: [CodingToolCall], isRunning: Bool) -> CodingToolSummary {
        guard !tools.isEmpty else {
            return CodingToolSummary(count: "", detail: "")
        }
        let count = "\(tools.count) \(tools.count == 1 ? "step" : "steps")"
        let detail = isRunning ? liveDetail(tools) : kindDetail(tools)
        return CodingToolSummary(count: count, detail: detail)
    }

    private static func liveDetail(_ tools: [CodingToolCall]) -> String {
        let done = tools.filter { $0.isFinished || $0.isError }.count
        let running = tools.count - done
        var parts: [String] = []
        if done > 0 {
            parts.append("\(done) done")
        }
        if running > 0 {
            parts.append("\(running) running")
        }
        return parts.joined(separator: ", ")
    }

    private static func kindDetail(_ tools: [CodingToolCall]) -> String {
        var order: [CodingToolKind] = []
        var counts: [CodingToolKind: Int] = [:]
        for tool in tools {
            let kind = CodingToolKind.kind(tool.name)
            if counts[kind] == nil {
                order.append(kind)
            }
            counts[kind, default: 0] += 1
        }
        order.removeAll { $0 == .other }
        if (counts[.other] ?? 0) > 0 {
            order.append(.other)
        }
        return order.map { kind in
            let count = counts[kind] ?? 0
            return "\(count) \(noun(for: kind, count: count))"
        }.joined(separator: ", ")
    }

    private static func noun(for kind: CodingToolKind, count: Int) -> String {
        switch kind {
        case .read:
            return count == 1 ? "read" : "reads"
        case .edit:
            return count == 1 ? "edit" : "edits"
        case .command:
            return count == 1 ? "command" : "commands"
        case .search:
            return count == 1 ? "search" : "searches"
        case .fetch:
            return count == 1 ? "fetch" : "fetches"
        case .other:
            return "other"
        }
    }
}
