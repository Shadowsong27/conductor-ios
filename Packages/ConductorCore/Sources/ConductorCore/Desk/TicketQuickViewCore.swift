import Foundation

/// The status pill of a ticket: its label and the colour family the view maps to a theme token.
public struct TicketStatusPill: Equatable, Sendable {
    public enum Tone: Equatable, Sendable {
        case neutral
        case primary
        case warning
        case success
        case destructive
    }

    public let label: String
    public let tone: Tone

    public init(label: String, tone: Tone) {
        self.label = label
        self.tone = tone
    }
}

/// Ticket Quick-View state: one tracker item, its parent and its open blockers (HARN-5397 D5).
/// Web `readTicketContext` (`desk-quick-view.ts`): blockers come from links, at most
/// `blockerReadLimit` are read, and only open ones are kept.
@MainActor
public final class TicketQuickViewCore {
    /// Web `BLOCKER_READ_LIMIT`: how many blocker items a ticket read fetches.
    public static let blockerReadLimit = 5

    public struct State: Equatable, Sendable {
        public var ticket: QuickViewTicket?
        public var item: TicketItem?
        public var parent: TicketItem?
        public var blockers: [TicketItem]
        public var isLoading: Bool
        public var error: String?

        public init(
            ticket: QuickViewTicket? = nil,
            item: TicketItem? = nil,
            parent: TicketItem? = nil,
            blockers: [TicketItem] = [],
            isLoading: Bool = false,
            error: String? = nil
        ) {
            self.ticket = ticket
            self.item = item
            self.parent = parent
            self.blockers = blockers
            self.isLoading = isLoading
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

    /// Reads the item by key when the ticket has one, else by id. A failed item read sets the
    /// error and keeps the ticket, so the header still shows its key and title. The parent and
    /// the blockers are read in parallel, and each drops only its own part when it fails.
    public func load(_ ticket: QuickViewTicket) async {
        loadGeneration &+= 1
        let generation = loadGeneration
        state = State(ticket: ticket, isLoading: true)
        let client = self.client
        do {
            let item: TicketItem
            if let key = ticket.key, !key.isEmpty {
                item = try await client.trackerItem(key: key)
            } else {
                item = try await client.trackerItem(id: ticket.id)
            }
            guard generation == loadGeneration else {
                return
            }
            let blockerIds = Array(Self.blockerIds(of: item).prefix(Self.blockerReadLimit))
            async let parent = Self.readParent(item.parentId, client: client)
            async let blockers = Self.readBlockers(blockerIds, client: client)
            let (parentItem, blockerItems) = await (parent, blockers)
            guard generation == loadGeneration else {
                return
            }
            state = State(
                ticket: ticket,
                item: item,
                parent: parentItem,
                blockers: blockerItems.filter { $0.outcome == nil },
                isLoading: false,
                error: nil
            )
        } catch is CancellationError {
            guard generation == loadGeneration else {
                return
            }
            state.isLoading = false
        } catch {
            guard generation == loadGeneration else {
                return
            }
            state = State(
                ticket: ticket,
                item: nil,
                parent: nil,
                blockers: [],
                isLoading: false,
                error: conductorErrorMessage(for: error)
            )
        }
    }

    /// Blocker ids of an item, deduped in link order (Web `afterAndBlocks`): a `blocks` link into
    /// the item gives its source, and a `waits_on` link out of it gives its target.
    public static func blockerIds(of item: TicketItem) -> [String] {
        var seen = Set<String>()
        var ids: [String] = []
        for link in item.links {
            let candidate: String?
            if link.kind == "blocks", link.toItemId == item.id {
                candidate = link.fromItemId
            } else if link.kind == "waits_on", link.fromItemId == item.id {
                candidate = link.toItemId
            } else {
                candidate = nil
            }
            if let candidate, seen.insert(candidate).inserted {
                ids.append(candidate)
            }
        }
        return ids
    }

    /// The open decision that belongs to the item (Web `memberOf`). An epic matches by its epic
    /// id; any other item matches a member with its key. Hidden decisions are skipped.
    public static func linkedDecision(
        for item: TicketItem,
        store state: EpicDecisionCountStore.State
    ) -> DeskDecision? {
        let rows = (state.decisions + state.foreground).filter { !state.hidden.contains($0.id) }
        if item.level == "epic" {
            return rows.first { $0.epic?.id == item.id }
        }
        guard let key = item.key else {
            return nil
        }
        return rows.first { row in
            row.members.contains { $0.itemKey == key }
        }
    }

    /// The status pill (Web `quickViewStatus`, with the board's labels).
    public nonisolated static func statusPill(for item: TicketItem) -> TicketStatusPill {
        statusPill(status: item.status, outcome: item.outcome)
    }

    /// The pill of a status and outcome, shared by tickets, roadmap features and tasks (HARN-5398 D6).
    public nonisolated static func statusPill(status: TrackerItemStatus, outcome: String?) -> TicketStatusPill {
        if outcome == "done" || status == .done {
            return TicketStatusPill(label: "Done", tone: .success)
        }
        if outcome == "failed" || status == .failed {
            return TicketStatusPill(label: "Failed", tone: .destructive)
        }
        if outcome != nil {
            return TicketStatusPill(label: "Closed", tone: .neutral)
        }
        switch status {
        case .cancelled, .split, .closed:
            return TicketStatusPill(label: "Closed", tone: .neutral)
        case .running, .inProgress, .unknown("waiting_external"):
            return TicketStatusPill(label: "Running", tone: .primary)
        case .waitingOnYou, .yourHands:
            return TicketStatusPill(label: "Needs you", tone: .warning)
        case .blocked:
            return TicketStatusPill(label: "Blocked", tone: .warning)
        case .done, .failed, .unknown:
            return TicketStatusPill(label: "Planned", tone: .neutral)
        }
    }

    private static func readParent(_ parentId: String?, client: ConductorAPIClient) async -> TicketItem? {
        guard let parentId else {
            return nil
        }
        return try? await client.trackerItem(id: parentId)
    }

    private static func readBlockers(_ ids: [String], client: ConductorAPIClient) async -> [TicketItem] {
        let reads: [(Int, TicketItem?)] = await withTaskGroup(of: (Int, TicketItem?).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask {
                    (index, try? await client.trackerItem(id: id))
                }
            }
            var collected: [(Int, TicketItem?)] = []
            for await read in group {
                collected.append(read)
            }
            return collected
        }
        return reads.sorted { $0.0 < $1.0 }.compactMap(\.1)
    }
}
