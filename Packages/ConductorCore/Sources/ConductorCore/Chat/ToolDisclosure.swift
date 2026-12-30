import Foundation

/// Open state for tool groups and single tool rows. Both start closed.
public struct ToolDisclosure: Sendable, Equatable {
    private var openGroups: Set<String>
    private var openTools: Set<String>

    public init() {
        openGroups = []
        openTools = []
    }

    public func isGroupOpen(_ key: String) -> Bool {
        openGroups.contains(key)
    }

    public func isToolOpen(_ key: String) -> Bool {
        openTools.contains(key)
    }

    public mutating func toggleGroup(_ key: String) {
        if openGroups.contains(key) {
            openGroups.remove(key)
        } else {
            openGroups.insert(key)
        }
    }

    public mutating func toggleTool(_ key: String) {
        if openTools.contains(key) {
            openTools.remove(key)
        } else {
            openTools.insert(key)
        }
    }
}
