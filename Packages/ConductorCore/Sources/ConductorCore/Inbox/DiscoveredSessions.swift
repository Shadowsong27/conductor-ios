import Foundation

public enum ExternalFilter: String, CaseIterable, Sendable, Equatable {
    case all
    case herdr
    case tmux
}

public struct ExternalFilterCounts: Sendable, Equatable {
    public let all: Int
    public let herdr: Int
    public let tmux: Int

    public init(all: Int, herdr: Int, tmux: Int) {
        self.all = all
        self.herdr = herdr
        self.tmux = tmux
    }

    public subscript(filter: ExternalFilter) -> Int {
        switch filter {
        case .all: return all
        case .herdr: return herdr
        case .tmux: return tmux
        }
    }
}

/// Pure display logic for the `Discovered on Host` section: counts, filtering, order and texts.
public enum DiscoveredSessions {
    public static func counts(_ sessions: [InboxSession]) -> ExternalFilterCounts {
        var herdr = 0
        var tmux = 0
        for session in sessions {
            guard case .external(let terminal) = session.source else {
                continue
            }
            switch terminal.source {
            case .herdr:
                herdr += 1
            case .tmux:
                tmux += 1
            case .unknown:
                break
            }
        }
        return ExternalFilterCounts(all: sessions.count, herdr: herdr, tmux: tmux)
    }

    public static func filter(
        _ sessions: [InboxSession],
        _ filter: ExternalFilter
    ) -> [InboxSession] {
        switch filter {
        case .all:
            return sessions
        case .herdr:
            return sessions.filter { externalSource(of: $0) == .herdr }
        case .tmux:
            return sessions.filter { externalSource(of: $0) == .tmux }
        }
    }

    /// Herdr sessions first, then tmux, each in the inbox priority and activity order.
    public static func ordered(_ sessions: [InboxSession]) -> [InboxSession] {
        sessions.sorted { lhs, rhs in
            let lhsRank = sourceRank(lhs)
            let rhsRank = sourceRank(rhs)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return InboxSession.ordered(lhs, rhs)
        }
    }

    public static func rollupStatus(_ session: InboxSession) -> HerdrAgentStatus {
        guard case .external(let terminal) = session.source else {
            return .unknown("unknown")
        }
        return rollupStatus(workspaces: terminal.workspaces)
    }

    /// `blocked` > `working` > `done` > `idle` > `unknown` over the workspace statuses.
    public static func rollupStatus(workspaces: [HerdrWorkspace]) -> HerdrAgentStatus {
        var best: HerdrAgentStatus = .unknown("unknown")
        var bestRank = -1
        for workspace in workspaces {
            let rank = statusRank(workspace.agentStatus)
            if rank > bestRank {
                bestRank = rank
                best = workspace.agentStatus
            }
        }
        return best
    }

    public static func metaText(_ session: InboxSession) -> String {
        guard case .external(let terminal) = session.source else {
            return ""
        }
        switch terminal.source {
        case .herdr:
            return herdrSessionMeta(terminal)
        case .tmux, .unknown:
            return tmuxSessionMeta(terminal)
        }
    }

    public static func metaText(_ workspace: HerdrWorkspace) -> String {
        let base: String
        if let agentCount = workspace.agentCount, agentCount > 1 {
            base = "\(agentCount) agents"
        } else {
            base = "\(workspace.tabCount) \(workspace.tabCount == 1 ? "tab" : "tabs")"
        }
        guard let first = workspace.agents.first else {
            return base
        }
        let status = first.agentStatus.rawValue
        let kind = first.agent?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if kind.isEmpty {
            return "\(base) · \(status)"
        }
        return "\(base) · \(kind) \(status)"
    }

    private static func herdrSessionMeta(_ terminal: ExternalTerminal) -> String {
        let workspaceCount = terminal.workspaces.count
        let workspaces = "\(workspaceCount) \(workspaceCount == 1 ? "workspace" : "workspaces")"
        if let agents = terminal.agentCount, agents > 0 {
            return "\(workspaces) · \(agents) \(agents == 1 ? "agent" : "agents")"
        }
        let status = rollupStatus(workspaces: terminal.workspaces)
        return "\(workspaces) · \(status.rawValue)"
    }

    private static func tmuxSessionMeta(_ terminal: ExternalTerminal) -> String {
        var parts: [String] = []
        if let command = terminal.paneCommand?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !command.isEmpty
        {
            parts.append(command)
        }
        parts.append("\(terminal.windows) win")
        parts.append("\(terminal.attachedClients) attached")
        return parts.joined(separator: " · ")
    }

    private static func externalSource(of session: InboxSession) -> ExternalTerminalSource? {
        guard case .external(let terminal) = session.source else {
            return nil
        }
        return terminal.source
    }

    private static func sourceRank(_ session: InboxSession) -> Int {
        guard let source = externalSource(of: session) else {
            return 3
        }
        switch source {
        case .herdr:
            return 0
        case .tmux:
            return 1
        case .unknown:
            return 2
        }
    }

    private static func statusRank(_ status: HerdrAgentStatus) -> Int {
        switch status {
        case .blocked:
            return 4
        case .working:
            return 3
        case .done:
            return 2
        case .idle:
            return 1
        case .unknown:
            return 0
        }
    }
}
