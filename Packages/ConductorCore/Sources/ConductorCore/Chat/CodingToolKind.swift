import Foundation

/// One verb class shared by tool-group summaries and tool details.
public enum CodingToolKind: String, Sendable, Equatable, Hashable {
    case read
    case edit
    case command
    case search
    case fetch
    case other

    public static func kind(_ name: String) -> CodingToolKind {
        let split = splitMCPName(name)
        let lookup = split.isMCP ? split.shortName : name
        switch lookup {
        case "Read", "read_file", "view_file":
            return .read
        case "Edit", "MultiEdit", "Write", "NotebookEdit", "edit_file", "write_file",
             "write_to_file", "replace_file_content", "file_change":
            return .edit
        case "Bash", "run_command", "command_execution":
            return .command
        case "Grep", "Glob", "grep_search", "find_by_name", "list_dir", "search", "batch_search":
            return .search
        case "WebFetch", "WebSearch", "search_web":
            return .fetch
        default:
            if split.isMCP && name.hasSuffix("_search") {
                return .search
            }
            return .other
        }
    }

    /// MCP tools show their short name; every other tool shows its raw name.
    public static func displayName(_ name: String) -> String {
        let split = splitMCPName(name)
        return split.isMCP ? split.shortName : name
    }

    private static func splitMCPName(_ name: String) -> (shortName: String, isMCP: Bool) {
        if name.hasPrefix("mcp__") {
            let rest = String(name.dropFirst(5))
            if let range = rest.range(of: "__", options: .backwards) {
                return (String(rest[range.upperBound...]), true)
            }
            return (rest, true)
        }
        if name.hasPrefix("mcp_") {
            let rest = String(name.dropFirst(4))
            if let underscore = rest.firstIndex(of: "_") {
                return (String(rest[rest.index(after: underscore)...]), true)
            }
            return (rest, true)
        }
        return (name, false)
    }
}
