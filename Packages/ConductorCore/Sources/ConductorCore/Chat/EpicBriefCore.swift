import Foundation

public struct EpicDecisionRow: Equatable, Sendable, Identifiable {
    public let number: Int
    public let decision: EpicDecision

    public var id: String {
        decision.id
    }

    public init(number: Int, decision: EpicDecision) {
        self.number = number
        self.decision = decision
    }

    public var label: String {
        "#D-\(number)"
    }
}

@MainActor
public final class EpicBriefCore {
    public static let pageSize = 200

    public struct State: Equatable, Sendable {
        public var policy: EpicPolicy?
        public var policyError: String?
        public var decisions: [EpicDecisionRow] = []
        public var decisionsError: String?
        public var promoteTextFor: String?
        public var promotedIds: Set<String> = []
        public var promotingIds: Set<String> = []
        public var overridingIds: Set<String> = []
        public var actionError: String?
        public var isLoading: Bool = false
        public var hasLoaded: Bool = false
    }

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
            }
        }
    }

    public var onChange: ((State) -> Void)?
    public var onActionsChanged: (() -> Void)?

    public let epicId: String

    private let client: ConductorAPIClient
    private var decisionsLoadSequence = 0
    private var decisionsRevision = 0

    public init(epicId: String, client: ConductorAPIClient) {
        self.epicId = epicId
        self.client = client
        self.state = State()
    }

    public func load() async {
        state.isLoading = true
        state.hasLoaded = true
        await loadPolicy()
        await loadDecisions()
        state.isLoading = false
    }

    public func loadPolicy() async {
        do {
            let policy = try await client.epicPolicy(epicId: epicId)
            state.policy = policy
            state.policyError = nil
        } catch is CancellationError {
            return
        } catch {
            state.policyError = conductorErrorMessage(for: error)
        }
    }

    public func loadDecisions() async {
        decisionsLoadSequence += 1
        let sequence = decisionsLoadSequence
        let revision = decisionsRevision
        var collected: [EpicDecision] = []
        var offset = 0
        do {
            while true {
                let page = try await client.epicDecisionPage(
                    epicId: epicId,
                    limit: Self.pageSize,
                    offset: offset
                )
                guard sequence == decisionsLoadSequence else {
                    return
                }
                let seen = Set(collected.map(\.id))
                collected.append(contentsOf: page.decisions.filter { !seen.contains($0.id) })
                if page.rawCount < Self.pageSize {
                    break
                }
                offset += Self.pageSize
            }
            guard sequence == decisionsLoadSequence else {
                return
            }
            guard revision == decisionsRevision else {
                await loadDecisions()
                return
            }
            let total = collected.count
            state.decisions = collected.enumerated().map { index, decision in
                EpicDecisionRow(number: total - index, decision: decision)
            }
            state.decisionsError = nil
        } catch is CancellationError {
            return
        } catch {
            guard sequence == decisionsLoadSequence else {
                return
            }
            guard revision == decisionsRevision else {
                await loadDecisions()
                return
            }
            state.decisionsError = conductorErrorMessage(for: error)
        }
    }

    public func `override`(id: String, reason: String) async {
        guard let text = trimmedNonEmpty(reason) else {
            return
        }
        guard !state.overridingIds.contains(id) else {
            return
        }
        state.overridingIds.insert(id)
        state.actionError = nil
        defer { state.overridingIds.remove(id) }
        do {
            let updated = try await client.overrideEpicDecision(
                epicId: epicId,
                decisionId: id,
                decision: text,
                reopen: true
            )
            decisionsRevision += 1
            replaceDecision(updated)
            onActionsChanged?()
        } catch is CancellationError {
            return
        } catch {
            if Self.isDecisionPromoted(error) {
                state.actionError = "Retire its standing rule first."
            } else {
                state.actionError = conductorErrorMessage(for: error)
            }
        }
    }

    public func promote(id: String, text: String? = nil) async {
        guard !state.promotingIds.contains(id) else {
            return
        }
        if let text {
            guard text.count <= 500, trimmedNonEmpty(text) != nil else {
                return
            }
        }
        state.promotingIds.insert(id)
        defer { state.promotingIds.remove(id) }
        do {
            _ = try await client.promoteEpicDecision(
                decisionId: id,
                text: text
            )
            state.promoteTextFor = nil
            state.promotedIds.insert(id)
            state.actionError = nil
            onActionsChanged?()
        } catch is CancellationError {
            return
        } catch {
            if Self.hasCode(error, "text_required") {
                state.promoteTextFor = id
            } else if Self.hasCode(error, "decision_promoted") {
                await loadDecisions()
            } else {
                state.actionError = conductorErrorMessage(for: error)
            }
        }
    }

    public func clearActionError() {
        state.actionError = nil
    }

    private func replaceDecision(_ updated: EpicDecision) {
        guard let index = state.decisions.firstIndex(where: { $0.id == updated.id }) else {
            return
        }
        let number = state.decisions[index].number
        state.decisions[index] = EpicDecisionRow(number: number, decision: updated)
    }

    private static func hasCode(_ error: Error, _ expected: String) -> Bool {
        guard let apiError = error as? ConductorAPIError,
              case .server(_, let code, _) = apiError
        else {
            return false
        }
        return code == expected
    }

    private static func isDecisionPromoted(_ error: Error) -> Bool {
        guard let apiError = error as? ConductorAPIError,
              case .server(_, let code, _) = apiError
        else {
            return false
        }
        return code == "decision_promoted"
    }
}
