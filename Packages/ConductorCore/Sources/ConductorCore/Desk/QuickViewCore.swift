import Foundation

/// A ticket shown in the Quick-View stack. The body is decided by the view (HARN-5397).
public struct QuickViewTicket: Equatable, Sendable {
    public enum Level: String, Equatable, Sendable {
        case epic
        case feature
        case task
    }

    public let level: Level
    public let id: String
    public let key: String?
    public let title: String

    public init(level: Level, id: String, key: String? = nil, title: String = "") {
        self.level = level
        self.id = id
        self.key = key
        self.title = title
    }
}

/// One screen of the Quick-View stack: an epic inbox, a Desk decision or a ticket.
public enum QuickViewEntry: Equatable, Sendable {
    case inbox(epicId: String)
    case desk(decisionId: String)
    case ticket(QuickViewTicket)
}

/// Quick-View state: a navigation stack (open, drill, back, close) and a Desk answer held for a
/// 5-second Undo window before it is posted (Web HARN-5307 D7).
@MainActor
public final class QuickViewCore {
    /// Web `UNDO_MS`: how long a sent answer can be undone before it is posted.
    public static let undoWindow: TimeInterval = 5

    public struct PendingAnswer: Equatable, Sendable {
        public let decisionId: String
        public let text: String
        public let optionId: String?
        public let draft: DeskCore.AnswerDraft
        public let expiresAt: Date
    }

    public struct State: Equatable, Sendable {
        public var stack: [QuickViewEntry]
        public var drafts: [String: DeskCore.AnswerDraft]
        public var pending: PendingAnswer?
        public var answeredVersion: Int
        public var error: String?

        public init(
            stack: [QuickViewEntry] = [],
            drafts: [String: DeskCore.AnswerDraft] = [:],
            pending: PendingAnswer? = nil,
            answeredVersion: Int = 0,
            error: String? = nil
        ) {
            self.stack = stack
            self.drafts = drafts
            self.pending = pending
            self.answeredVersion = answeredVersion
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
    private let store: EpicDecisionCountStore
    private let clock: PollClock
    /// Called after an answer is accepted (or was already answered); bind it to `store.refresh()`.
    private let onAnswered: (() -> Void)?
    private var timer: Task<Void, Never>?

    public init(
        client: ConductorAPIClient,
        store: EpicDecisionCountStore,
        clock: PollClock = SystemPollClock(),
        onAnswered: (() -> Void)? = nil
    ) {
        self.client = client
        self.store = store
        self.clock = clock
        self.onAnswered = onAnswered
        self.state = State()
    }

    public var canGoBack: Bool {
        state.stack.count > 1
    }

    /// Replaces the stack with one entry.
    public func open(_ entry: QuickViewEntry) {
        state.stack = [entry]
        seedDraft(for: entry)
    }

    /// Pushes an entry, unless it is already on top.
    public func drill(_ entry: QuickViewEntry) {
        guard state.stack.last != entry else {
            return
        }
        state.stack.append(entry)
        seedDraft(for: entry)
    }

    /// Pops one entry. A no-op when only one entry is open.
    public func back() {
        guard canGoBack else {
            return
        }
        state.stack.removeLast()
    }

    /// Empties the stack. A held answer stays held and still posts when its window ends.
    public func close() {
        state.stack = []
    }

    public func setPicked(_ optionId: String?, for decisionId: String) {
        guard var draft = state.drafts[decisionId] else {
            return
        }
        draft.picked = optionId
        draft.seeded = false
        state.drafts[decisionId] = draft
    }

    public func setWords(_ words: String, for decisionId: String) {
        guard var draft = state.drafts[decisionId] else {
            return
        }
        let clearsPick = !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && draft.seeded
        draft.words = words
        if clearsPick {
            draft.picked = nil
            draft.seeded = false
        }
        state.drafts[decisionId] = draft
    }

    /// Holds the answer of the Desk entry on top of the stack for the Undo window. Any earlier held
    /// answer is posted first, so only one answer is ever held. Posts nothing for an empty draft.
    public func send() async {
        guard let top = state.stack.last,
              case .desk(let decisionId) = top,
              let target = decision(for: decisionId),
              let draft = state.drafts[decisionId],
              let body = DeskCore.answerBody(decision: target, draft: draft)
        else {
            return
        }
        if let earlier = state.pending {
            cancelTimer()
            state.pending = nil
            await post(earlier)
        }
        state.error = nil
        state.pending = PendingAnswer(
            decisionId: decisionId,
            text: body.text,
            optionId: body.optionId,
            draft: draft,
            expiresAt: clock.now().addingTimeInterval(QuickViewCore.undoWindow)
        )
        store.hide(decisionId: decisionId)
        let clock = self.clock
        timer = Task {
            do {
                try await clock.sleep(seconds: QuickViewCore.undoWindow)
            } catch {
                return
            }
            await self.postIfPending(decisionId: decisionId)
        }
    }

    /// Cancels the held answer and restores its draft. Does nothing once the post has started.
    public func undo() {
        guard let answer = state.pending else {
            return
        }
        cancelTimer()
        state.pending = nil
        store.unhide(decisionId: answer.decisionId)
        state.drafts[answer.decisionId] = answer.draft
    }

    /// Posts the held answer now, without waiting for the Undo window to end.
    public func flush() async {
        guard let answer = state.pending else {
            return
        }
        cancelTimer()
        state.pending = nil
        await post(answer)
    }

    private func postIfPending(decisionId: String) async {
        guard let answer = state.pending, answer.decisionId == decisionId else {
            return
        }
        timer = nil
        state.pending = nil
        await post(answer)
    }

    private func post(_ answer: PendingAnswer) async {
        do {
            try await client.answerDecision(
                id: answer.decisionId,
                text: answer.text,
                optionId: answer.optionId
            )
            state.answeredVersion &+= 1
            onAnswered?()
        } catch is CancellationError {
            restore(answer, error: nil)
        } catch {
            if let apiError = error as? ConductorAPIError,
               DeskCore.isAlreadyAnswered(apiError)
            {
                state.answeredVersion &+= 1
                onAnswered?()
                return
            }
            restore(answer, error: conductorErrorMessage(for: error))
        }
    }

    private func restore(_ answer: PendingAnswer, error: String?) {
        store.unhide(decisionId: answer.decisionId)
        state.drafts[answer.decisionId] = answer.draft
        state.error = error
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
    }

    private func decision(for decisionId: String) -> DeskDecision? {
        store.state.decisions.first { $0.id == decisionId }
            ?? store.state.foreground.first { $0.id == decisionId }
    }

    /// A Desk entry opens with the draft seeded from the decision's recommendation (Desk rule).
    private func seedDraft(for entry: QuickViewEntry) {
        guard case .desk(let decisionId) = entry,
              state.drafts[decisionId] == nil,
              let found = decision(for: decisionId)
        else {
            return
        }
        let pick = DeskCore.initialPick(for: found)
        var draft = DeskCore.AnswerDraft(picked: pick)
        draft.seeded = pick != nil
        state.drafts[decisionId] = draft
    }
}
