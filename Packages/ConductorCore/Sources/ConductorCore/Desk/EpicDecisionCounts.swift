import Foundation

/// Human-decision counts per epic, ported from Web `epic-desk-rows.ts` (HARN-5336).
/// Inputs are the Desk decisions read and the foreground (Your hands) read; a decision id seen
/// in both counts once.
public enum EpicDecisionCounts {
    /// The rows of one epic, decisions first then foreground, each decision id kept once.
    public static func rows(
        decisions: [DeskDecision],
        foreground: [DeskDecision],
        epicId: String
    ) -> [DeskDecision] {
        var seen = Set<String>()
        var result: [DeskDecision] = []
        for decision in decisions + foreground {
            guard seen.insert(decision.id).inserted else {
                continue
            }
            guard decision.epic?.id == epicId else {
                continue
            }
            result.append(decision)
        }
        return result
    }

    /// Open decisions per epic id. Rows without an epic are skipped, and so are ids in `excluding`.
    public static func counts(
        decisions: [DeskDecision],
        foreground: [DeskDecision],
        excluding: Set<String> = []
    ) -> [String: Int] {
        var seen = Set<String>()
        var counts: [String: Int] = [:]
        for decision in decisions + foreground {
            guard let epicId = decision.epic?.id else {
                continue
            }
            guard !excluding.contains(decision.id) else {
                continue
            }
            guard seen.insert(decision.id).inserted else {
                continue
            }
            counts[epicId, default: 0] += 1
        }
        return counts
    }

    /// Web `isHandsRow`: a work order or foreground item is "Your hands", not a decision.
    public static func isHands(_ row: DeskDecision) -> Bool {
        row.cardKind == "work_order" || row.cardKind == "foreground"
    }

    /// Kind pill text: "Your hands", "Approval" or "Decision" (Web `kindLabelOf`).
    public static func kindLabel(_ row: DeskDecision) -> String {
        if isHands(row) {
            return "Your hands"
        }
        return row.cardKind == "approval" ? "Approval" : "Decision"
    }

    /// The key a row is about: the first member item key, then the project key, then the first
    /// eight characters of the decision id (Web `focusKeyOf`).
    public static func focusKey(_ row: DeskDecision) -> String {
        if let key = row.members.lazy.compactMap({ trimmedNonEmpty($0.itemKey) }).first {
            return key
        }
        if let project = trimmedNonEmpty(row.projectKey) {
            return project
        }
        return String(row.id.prefix(8))
    }

    /// Badge text: hidden at zero (a muted healthy zero), `99+` above 99, else the number.
    public static func badgeText(_ count: Int) -> String? {
        guard count > 0 else {
            return nil
        }
        return count > 99 ? "99+" : String(count)
    }

    /// Accessibility label for a count, e.g. "1 decision waiting on you".
    public static func waitingText(_ count: Int) -> String {
        count == 1 ? "1 decision waiting on you" : "\(count) decisions waiting on you"
    }
}

/// Shared human-decision counts for the Desk badge, the Roadmap cards and the Conductor rows.
/// The Desk decisions read and the foreground read run in parallel. Counts change only when both
/// answer, so a half-failed refresh never shows a wrong badge.
@MainActor
public final class EpicDecisionCountStore {
    public struct State: Equatable, Sendable {
        public var decisions: [DeskDecision]
        public var foreground: [DeskDecision]
        public var counts: [String: Int]
        /// Decisions hidden while their answer is held for Undo (see `QuickViewCore`).
        public var hidden: Set<String>
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var error: String?

        public init(
            decisions: [DeskDecision] = [],
            foreground: [DeskDecision] = [],
            counts: [String: Int] = [:],
            hidden: Set<String> = [],
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            error: String? = nil
        ) {
            self.decisions = decisions
            self.foreground = foreground
            self.counts = counts
            self.hidden = hidden
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.error = error
        }
    }

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
            }
        }
    }

    public var onChange: ((State) -> Void)?

    private let client: ConductorAPIClient
    private var loadGeneration = 0

    public init(client: ConductorAPIClient) {
        self.client = client
        self.state = State()
    }

    /// Reloads both reads in parallel. Call it from its own task, never from the chat load.
    public func refresh() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        state.isLoading = true
        do {
            async let decisionList = client.deskDecisions()
            async let foregroundList = client.deskForeground()
            let list = try await decisionList
            let foreground = try await foregroundList
            guard generation == loadGeneration else {
                return
            }
            update { next in
                next.decisions = list.decisions
                next.foreground = foreground
                let present = Set(list.decisions.map(\.id)).union(foreground.map(\.id))
                next.hidden = next.hidden.intersection(present)
                next.isLoading = false
                next.hasLoaded = true
                next.error = nil
            }
        } catch is CancellationError {
            guard generation == loadGeneration else {
                return
            }
            state.isLoading = false
        } catch {
            guard generation == loadGeneration else {
                return
            }
            state.isLoading = false
            state.error = conductorErrorMessage(for: error)
        }
    }

    public func count(for epicId: String) -> Int {
        state.counts[epicId] ?? 0
    }

    public func badgeText(for epicId: String) -> String? {
        EpicDecisionCounts.badgeText(count(for: epicId))
    }

    /// Visible rows of one epic: the decisions and foreground items minus hidden ones.
    public func rows(for epicId: String) -> [DeskDecision] {
        EpicDecisionCounts.rows(
            decisions: state.decisions,
            foreground: state.foreground,
            epicId: epicId
        ).filter { !state.hidden.contains($0.id) }
    }

    /// Open decisions across every epic (the Desk tab badge).
    public var total: Int {
        state.counts.values.reduce(0, +)
    }

    /// Hides a decision at once, so every badge drops while its answer is held.
    public func hide(decisionId: String) {
        guard !state.hidden.contains(decisionId) else {
            return
        }
        update { next in
            next.hidden.insert(decisionId)
        }
    }

    public func unhide(decisionId: String) {
        guard state.hidden.contains(decisionId) else {
            return
        }
        update { next in
            next.hidden.remove(decisionId)
        }
    }

    /// Applies a change and recomputes the counts from the result, in one state write.
    private func update(_ change: (inout State) -> Void) {
        var next = state
        change(&next)
        next.counts = EpicDecisionCounts.counts(
            decisions: next.decisions,
            foreground: next.foreground,
            excluding: next.hidden
        )
        state = next
    }
}
