import Foundation
import SwiftUI
import ConductorCore

/// Holds the answer hook outside the model, so the Undo timer in `QuickViewCore` can post and
/// refresh after the chat screen is gone, without a retain cycle through the model.
@MainActor
final class QuickViewAnswerHooks {
    var afterAnswer: (() -> Void)?
}

/// One Quick-View model per Epic Chat screen (HARN-5397 D2). It owns the decision store, the
/// Quick-View stack and the ticket read, and publishes their states to SwiftUI.
@MainActor
final class QuickViewModel: ObservableObject {
    @Published private(set) var counts: EpicDecisionCountStore.State
    @Published private(set) var quickView: QuickViewCore.State
    @Published private(set) var ticket: TicketQuickViewCore.State

    let store: EpicDecisionCountStore
    private let core: QuickViewCore
    private let ticketCore: TicketQuickViewCore
    private let hooks: QuickViewAnswerHooks

    /// Runs after an answer is accepted and the counts are refreshed (the Desk tab badge).
    var afterAnswer: (() -> Void)? {
        get { hooks.afterAnswer }
        set { hooks.afterAnswer = newValue }
    }

    init(client: ConductorAPIClient) {
        let store = EpicDecisionCountStore(client: client)
        let hooks = QuickViewAnswerHooks()
        self.hooks = hooks
        let core = QuickViewCore(
            client: client,
            store: store,
            onAnswered: {
                Task { @MainActor in
                    await store.refresh()
                    hooks.afterAnswer?()
                }
            }
        )
        let ticketCore = TicketQuickViewCore(client: client)
        self.store = store
        self.core = core
        self.ticketCore = ticketCore
        self.counts = store.state
        self.quickView = core.state
        self.ticket = ticketCore.state
        store.onChange = { [weak self] state in
            self?.storeChanged(state)
        }
        core.onChange = { [weak self] state in
            self?.quickView = state
        }
        ticketCore.onChange = { [weak self] state in
            self?.ticket = state
        }
    }

    var canGoBack: Bool {
        core.canGoBack
    }

    // MARK: - Stack

    func open(_ entry: QuickViewEntry) {
        core.open(entry)
        syncTicket()
    }

    func drill(_ entry: QuickViewEntry) {
        core.drill(entry)
        syncTicket()
    }

    func back() {
        core.back()
        syncTicket()
    }

    /// Empties the stack. A held answer stays held and still posts.
    func close() {
        core.close()
    }

    // MARK: - Desk answers

    func decision(id: String) -> DeskDecision? {
        counts.decisions.first { $0.id == id } ?? counts.foreground.first { $0.id == id }
    }

    /// Visible Inbox rows of one epic, in store order.
    func rows(for epicId: String) -> [DeskDecision] {
        store.rows(for: epicId)
    }

    func setPicked(_ optionId: String?, for decisionId: String) {
        core.setPicked(optionId, for: decisionId)
    }

    func setWords(_ words: String, for decisionId: String) {
        core.setWords(words, for: decisionId)
    }

    func send() async {
        await core.send()
    }

    func undo() {
        core.undo()
    }

    func flush() async {
        await core.flush()
    }

    func refresh() async {
        await store.refresh()
    }

    // MARK: - Private

    /// Loads the ticket on top of the stack when the ticket read is not already for it (open,
    /// drill and back). A ticket that was read earlier stays cached.
    private func syncTicket() {
        guard case .ticket(let top)? = core.state.stack.last,
              ticketCore.state.ticket != top
        else {
            return
        }
        Task { @MainActor in
            await ticketCore.load(top)
        }
    }

    /// A Desk entry opened before the store loaded has no draft. Once the decision is in the
    /// store, open it again so the draft is seeded (Desk rule).
    private func storeChanged(_ state: EpicDecisionCountStore.State) {
        counts = state
        guard core.state.stack.count == 1,
              case .desk(let decisionId)? = core.state.stack.first,
              core.state.drafts[decisionId] == nil
        else {
            return
        }
        let present = state.decisions.contains { $0.id == decisionId }
            || state.foreground.contains { $0.id == decisionId }
        if present {
            core.open(.desk(decisionId: decisionId))
        }
    }
}
