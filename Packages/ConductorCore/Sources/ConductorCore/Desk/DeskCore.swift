import Foundation

@MainActor
public final class DeskCore {
    public struct AnswerBody: Equatable, Sendable {
        public let text: String
        public let optionId: String?

        public init(text: String, optionId: String?) {
            self.text = text
            self.optionId = optionId
        }
    }

    public struct AnswerDraft: Equatable, Sendable {
        public var picked: String?
        public var words: String
        public var isSending: Bool
        public var error: String?
        var seeded: Bool

        public init(
            picked: String? = nil,
            words: String = "",
            isSending: Bool = false,
            error: String? = nil
        ) {
            self.picked = picked
            self.words = words
            self.isSending = isSending
            self.error = error
            self.seeded = false
        }
    }

    public struct State: Equatable, Sendable {
        public var decisions: [DeskDecision]
        public var awaitingBrief: Int
        public var drafts: [String: AnswerDraft]
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var error: String?
        public var notice: String?
        public var autopilot: AutopilotBlock?

        public init(
            decisions: [DeskDecision] = [],
            awaitingBrief: Int = 0,
            drafts: [String: AnswerDraft] = [:],
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            error: String? = nil,
            notice: String? = nil,
            autopilot: AutopilotBlock? = nil
        ) {
            self.decisions = decisions
            self.awaitingBrief = awaitingBrief
            self.drafts = drafts
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.error = error
            self.notice = notice
            self.autopilot = autopilot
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
    public var onSummaryRefresh: (() -> Void)?

    private let client: ConductorAPIClient
    private var loadGeneration = 0

    public init(
        client: ConductorAPIClient,
        onSummaryRefresh: (() -> Void)? = nil
    ) {
        self.client = client
        self.onSummaryRefresh = onSummaryRefresh
        self.state = State()
    }

    public func load() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        state.notice = nil
        state.isLoading = true
        do {
            let list = try await client.deskDecisions()
            guard generation == loadGeneration else {
                return
            }
            apply(list)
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
            state.hasLoaded = true
            state.error = conductorErrorMessage(for: error)
        }
    }

    public func loadAutopilot() async {
        do {
            let summary = try await client.daemonState()
            guard !Task.isCancelled else {
                return
            }
            if let block = summary.autopilot, !block.epics.isEmpty {
                state.autopilot = block
            } else {
                state.autopilot = nil
            }
        } catch is CancellationError {
            return
        } catch {
            state.autopilot = nil
        }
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

    public func answerBody(for decisionId: String) -> AnswerBody? {
        guard let decision = state.decisions.first(where: { $0.id == decisionId }),
              let draft = state.drafts[decisionId]
        else {
            return nil
        }
        return Self.answerBody(decision: decision, draft: draft)
    }

    /// The answer a draft produces for a decision, or nil when the draft is empty.
    /// Shared with `QuickViewCore` so both sheets apply the same rule.
    public static func answerBody(decision: DeskDecision, draft: AnswerDraft) -> AnswerBody? {
        let words = draft.words.trimmingCharacters(in: .whitespacesAndNewlines)
        let option = decision.options.first { $0.id == draft.picked }
        if words.isEmpty && option == nil {
            return nil
        }
        return AnswerBody(
            text: words.isEmpty ? (option?.label ?? "") : words,
            optionId: option?.id
        )
    }

    public func canSend(for decisionId: String) -> Bool {
        guard answerBody(for: decisionId) != nil else {
            return false
        }
        return !(state.drafts[decisionId]?.isSending ?? false)
    }

    public func answer(id: String) async {
        guard let body = answerBody(for: id), canSend(for: id) else {
            return
        }
        guard var draft = state.drafts[id] else {
            return
        }
        state.notice = nil
        draft.isSending = true
        draft.error = nil
        state.drafts[id] = draft

        do {
            try await client.answerDecision(id: id, text: body.text, optionId: body.optionId)
            removeDecision(id, notice: nil)
            onSummaryRefresh?()
        } catch is CancellationError {
            if var current = state.drafts[id] {
                current.isSending = false
                state.drafts[id] = current
            }
        } catch {
            if let apiError = error as? ConductorAPIError,
               Self.isAlreadyAnswered(apiError)
            {
                removeDecision(id, notice: "Already answered.")
                onSummaryRefresh?()
            } else if var current = state.drafts[id] {
                current.isSending = false
                current.error = conductorErrorMessage(for: error)
                state.drafts[id] = current
            }
        }
    }

    private func apply(_ list: DeskDecisionList) {
        state.decisions = list.decisions
        state.awaitingBrief = list.awaitingBrief
        state.error = nil
        state.isLoading = false
        state.hasLoaded = true
        var syncedDrafts: [String: AnswerDraft] = [:]
        for decision in list.decisions {
            if let existing = state.drafts[decision.id] {
                syncedDrafts[decision.id] = existing
            } else {
                let pick = Self.initialPick(for: decision)
                var draft = AnswerDraft(picked: pick)
                draft.seeded = pick != nil
                syncedDrafts[decision.id] = draft
            }
        }
        state.drafts = syncedDrafts
    }

    private func removeDecision(_ id: String, notice: String?) {
        state.decisions.removeAll { $0.id == id }
        state.drafts[id] = nil
        if let notice {
            state.notice = notice
        }
    }

    static func initialPick(for decision: DeskDecision) -> String? {
        guard let recommended = decision.recommendation?.optionId,
              decision.options.contains(where: { $0.id == recommended })
        else {
            return nil
        }
        return recommended
    }

    static func isAlreadyAnswered(_ error: ConductorAPIError) -> Bool {
        guard case .server(let status, let code, _) = error else {
            return false
        }
        if code == "unknown_decision" && status == 404 {
            return true
        }
        return code == "group_answered" && status == 409
    }
}
