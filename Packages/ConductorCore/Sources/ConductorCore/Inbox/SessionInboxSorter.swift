import Foundation

public struct InboxSession: Sendable, Equatable, Identifiable {
    public enum Source: Sendable, Equatable {
        case conductor(TerminalRecord)
        case external(ExternalTerminal)
    }

    public let source: Source

    public init(conductor: TerminalRecord) {
        self.source = .conductor(conductor)
    }

    public init(external: ExternalTerminal) {
        self.source = .external(external)
    }

    public var id: String {
        switch source {
        case .conductor(let record):
            return "conductor:\(record.id)"
        case .external(let terminal):
            return "external:\(terminal.source.rawValue):\(terminal.name)"
        }
    }

    public var label: String {
        switch source {
        case .conductor(let record):
            return record.label ?? record.tmuxSession
        case .external(let terminal):
            return terminal.name
        }
    }

    public var agentState: AgentState {
        switch source {
        case .conductor(let record):
            return record.agentState
        case .external(let terminal):
            return terminal.agentState
        }
    }

    public var attentionReason: AttentionReason? {
        switch source {
        case .conductor(let record):
            return record.attentionReason
        case .external(let terminal):
            return terminal.attentionReason
        }
    }

    public var createdAt: Date {
        switch source {
        case .conductor(let record):
            return record.createdAt
        case .external(let terminal):
            return terminal.createdAt
        }
    }

    public var lastActivityAt: Date? {
        switch source {
        case .conductor(let record):
            return record.lastActivityAt
        case .external(let terminal):
            return terminal.lastActivityAt
        }
    }

    public var attachedClients: Int {
        switch source {
        case .conductor(let record):
            return record.attachedClients
        case .external(let terminal):
            return terminal.attachedClients
        }
    }

    public var target: TerminalTarget {
        switch source {
        case .conductor(let record):
            return .conductor(id: record.id)
        case .external(let terminal):
            return .external(name: terminal.name, source: terminal.source)
        }
    }

    public var initialMode: TerminalMode {
        attachedClients > 0 ? .peek : .fit
    }

    public var isExited: Bool {
        if case .conductor(let record) = source, case .exited = record.status {
            return true
        }
        return false
    }

    public var priorityRank: Int {
        if isExited {
            return 5
        }
        switch agentState {
        case .needsYou: return 0
        case .working: return 1
        case .idle: return 2
        case .shell: return 3
        case .unknown: return 4
        }
    }

    private var activityDate: Date {
        lastActivityAt ?? createdAt
    }

    static func ordered(_ lhs: InboxSession, _ rhs: InboxSession) -> Bool {
        if lhs.priorityRank != rhs.priorityRank {
            return lhs.priorityRank < rhs.priorityRank
        }
        let lhsDate = lhs.activityDate
        let rhsDate = rhs.activityDate
        if lhsDate != rhsDate {
            return lhsDate > rhsDate
        }
        return lhs.id < rhs.id
    }
}

public enum SessionInboxSorter {
    public static func sort(_ sessions: [InboxSession]) -> [InboxSession] {
        sessions.sorted(by: InboxSession.ordered)
    }

    public static func sort(
        conductor: [TerminalRecord],
        external: [ExternalTerminal]
    ) -> [InboxSession] {
        let combined = conductor.map(InboxSession.init(conductor:))
            + external.map(InboxSession.init(external:))
        return sort(combined)
    }
}
