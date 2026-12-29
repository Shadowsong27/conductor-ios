import Foundation

public enum ResumeHarnessFilter: String, CaseIterable, Sendable, Equatable {
    case all
    case agy
    case codex
    case claude

    public var harness: CodingHarness? {
        switch self {
        case .all:
            return nil
        case .agy:
            return .agy
        case .codex:
            return .codex
        case .claude:
            return .claude
        }
    }
}

public enum ResumeTarget: Sendable, Equatable {
    case openExisting(chatId: String)
    case create(CodingChatCreate)
}

@MainActor
public final class ResumeExistingCore {
    public struct State: Equatable, Sendable {
        public var sessions: [ExternalCodingSession]
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var error: String?
        public var harnessFilter: ResumeHarnessFilter
        public var query: String
        public var selection: String?
        public var folder: String

        public init(
            sessions: [ExternalCodingSession] = [],
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            error: String? = nil,
            harnessFilter: ResumeHarnessFilter = .all,
            query: String = "",
            selection: String? = nil,
            folder: String = ""
        ) {
            self.sessions = sessions
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.error = error
            self.harnessFilter = harnessFilter
            self.query = query
            self.selection = selection
            self.folder = folder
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

    public var visible: [ExternalCodingSession] {
        let needle = state.query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return state.sessions.filter { session in
            guard matches(harnessFilter: state.harnessFilter, harness: session.harness) else {
                return false
            }
            guard !needle.isEmpty else {
                return true
            }
            if session.title.lowercased().contains(needle) {
                return true
            }
            if session.sessionId.lowercased().contains(needle) {
                return true
            }
            if let cwd = session.cwd, !cwd.isEmpty {
                let folder = URL(fileURLWithPath: cwd).lastPathComponent.lowercased()
                if folder.contains(needle) {
                    return true
                }
            }
            return false
        }
    }

    public var selectedSession: ExternalCodingSession? {
        guard let selection = state.selection else {
            return nil
        }
        return visible.first { $0.sessionId == selection }
    }

    /// The trimmed query when no row is visible and the query is a UUID.
    public var pastedSessionId: String? {
        guard visible.isEmpty else {
            return nil
        }
        let trimmed = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UUID(uuidString: trimmed) != nil else {
            return nil
        }
        return trimmed
    }

    public var resumeTarget: ResumeTarget? {
        if let selected = selectedSession {
            if let chatId = nonEmptyTrimmed(selected.codingChatId) {
                return .openExisting(chatId: chatId)
            }
            guard let cwd = nonEmptyTrimmed(selected.cwd) else {
                return nil
            }
            return .create(
                CodingChatCreate(
                    harness: selected.harness,
                    cwd: cwd,
                    resumeSessionId: selected.sessionId
                )
            )
        }
        guard visible.isEmpty, let pasted = pastedSessionId else {
            return nil
        }
        guard let harness = state.harnessFilter.harness else {
            return nil
        }
        let folder = state.folder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard folder.hasPrefix("/") else {
            return nil
        }
        return .create(
            CodingChatCreate(
                harness: harness,
                cwd: folder,
                resumeSessionId: pasted
            )
        )
    }

    public var buttonText: String {
        if let pasted = pastedSessionId {
            return "Resume ID \"\(String(pasted.prefix(14)))\""
        }
        return "Resume in Coding Chat"
    }

    public func load() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        state.isLoading = true
        state.error = nil
        do {
            let sessions = try await client.externalCodingSessions(limit: 200)
            guard generation == loadGeneration else {
                return
            }
            state.sessions = sessions
            state.error = nil
            state.isLoading = false
            state.hasLoaded = true
            ensureSelection()
        } catch is CancellationError {
            guard generation == loadGeneration else {
                return
            }
            state.isLoading = false
        } catch {
            guard generation == loadGeneration else {
                return
            }
            if let apiError = error as? ConductorAPIError,
               case .server(let status, _, _) = apiError,
               status == 404
            {
                state.error = "This server cannot list host sessions yet."
            } else {
                state.error = conductorErrorMessage(for: error)
            }
            state.isLoading = false
            state.hasLoaded = true
            ensureSelection()
        }
    }

    public func setHarnessFilter(_ filter: ResumeHarnessFilter) {
        state.harnessFilter = filter
        ensureSelection()
    }

    public func setQuery(_ text: String) {
        state.query = text
        ensureSelection()
    }

    public func select(_ sessionId: String) {
        state.selection = sessionId
    }

    public func setFolder(_ text: String) {
        state.folder = text
    }

    private func ensureSelection() {
        let visibleIDs = visible.map(\.sessionId)
        if let selection = state.selection, visibleIDs.contains(selection) {
            return
        }
        state.selection = visibleIDs.first
    }

    private func matches(harnessFilter: ResumeHarnessFilter, harness: CodingHarness) -> Bool {
        guard let wanted = harnessFilter.harness else {
            return true
        }
        return harness == wanted
    }

    private func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
