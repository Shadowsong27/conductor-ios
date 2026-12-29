import Foundation

@MainActor
public final class CodingChatsCore {
    public static let seenKey = "codingChat.seen"
    public static let resumedKey = "codingChat.resumed"

    public struct State: Equatable, Sendable {
        public var chats: [CodingChatSummary]
        public var options: CodingChatOptions?
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var hasLoadedSuccessfully: Bool
        public var isCreating: Bool
        public var error: String?
        public var unseenIDs: Set<String>
        public var resumedIDs: Set<String>
        public var repos: [RepoRef]
        public var reposError: String?

        public var unseenCount: Int { unseenIDs.count }

        public init(
            chats: [CodingChatSummary] = [],
            options: CodingChatOptions? = nil,
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            hasLoadedSuccessfully: Bool = false,
            isCreating: Bool = false,
            error: String? = nil,
            unseenIDs: Set<String> = [],
            resumedIDs: Set<String> = [],
            repos: [RepoRef] = [],
            reposError: String? = nil
        ) {
            self.chats = chats
            self.options = options
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.hasLoadedSuccessfully = hasLoadedSuccessfully
            self.isCreating = isCreating
            self.error = error
            self.unseenIDs = unseenIDs
            self.resumedIDs = resumedIDs
            self.repos = repos
            self.reposError = reposError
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
    private let preferences: PreferenceStore
    private var loadGeneration = 0
    private var optionsGeneration = 0
    private var seenMarks: [String: String]
    private var resumedIDs: Set<String>
    private var hasRequestedOptions = false
    private var isDetached = false

    public init(
        client: ConductorAPIClient,
        preferences: PreferenceStore
    ) {
        self.client = client
        self.preferences = preferences
        if let stored = preferences.object(forKey: Self.seenKey) as? [String: String] {
            self.seenMarks = stored
        } else {
            self.seenMarks = [:]
        }
        let storedResumed = preferences.object(forKey: Self.resumedKey) as? [String] ?? []
        self.resumedIDs = Set(storedResumed)
        self.state = State(resumedIDs: Set(storedResumed))
    }

    public func detach() {
        isDetached = true
        loadGeneration &+= 1
        onChange = nil
    }

    public func load() async {
        guard !isDetached else {
            return
        }
        loadGeneration &+= 1
        let generation = loadGeneration
        state.isLoading = true
        do {
            let chats = try await client.codingChats()
            guard generation == loadGeneration else {
                return
            }
            applyLoaded(chats)
            state.error = nil
            state.isLoading = false
            state.hasLoaded = true
            state.hasLoadedSuccessfully = true
        } catch is CancellationError {
            guard generation == loadGeneration else {
                return
            }
            state.isLoading = false
        } catch {
            guard generation == loadGeneration else {
                return
            }
            state.error = conductorErrorMessage(for: error)
            state.isLoading = false
            state.hasLoaded = true
        }
    }

    public func loadOptions(chatId: String, forceRefresh: Bool = false) async {
        guard !isDetached else {
            return
        }
        guard forceRefresh || (state.options == nil && !hasRequestedOptions) else {
            return
        }
        hasRequestedOptions = true
        optionsGeneration &+= 1
        let generation = optionsGeneration
        do {
            let options = try await client.codingChatOptions(chatId: chatId)
            guard !isDetached, generation == optionsGeneration else {
                return
            }
            state.options = options
            if options == nil {
                hasRequestedOptions = false
            }
        } catch is CancellationError {
            guard generation == optionsGeneration else {
                return
            }
            hasRequestedOptions = false
        } catch {
            // Options are optional; the chat's own stored pick remains usable.
            guard generation == optionsGeneration else {
                return
            }
            hasRequestedOptions = false
        }
    }

    public func loadRepos() async {
        guard !isDetached else {
            return
        }
        do {
            let repos = try await client.repos()
            guard !isDetached else {
                return
            }
            state.repos = repos.sorted { $0.name < $1.name }
            state.reposError = nil
        } catch is CancellationError {
            return
        } catch {
            state.repos = []
            state.reposError = conductorErrorMessage(for: error)
        }
    }

    public func create(_ request: CodingChatCreate) async -> CodingChatSummary? {
        guard !isDetached, !state.isCreating else {
            return nil
        }
        state.isCreating = true
        state.error = nil
        defer { state.isCreating = false }
        do {
            let created = try await client.createCodingChat(request)
            if let resumeSessionId = request.resumeSessionId, !resumeSessionId.isEmpty {
                recordResumed(id: created.id)
            }
            await load()
            return created
        } catch is CancellationError {
            return nil
        } catch {
            let message = conductorErrorMessage(for: error)
            if let apiError = error as? ConductorAPIError,
               case .transport = apiError
            {
                await load()
            }
            state.error = message
            return nil
        }
    }

    @discardableResult
    public func close(id: String) async -> Bool {
        guard !isDetached else {
            return false
        }
        state.error = nil
        do {
            _ = try await client.closeCodingChat(id: id)
        } catch is CancellationError {
            return false
        } catch {
            state.error = conductorErrorMessage(for: error)
            return false
        }
        await load()
        return true
    }

    public func markSeen(id: String, lastTurnAt: Date?) {
        guard !isDetached, let lastTurnAt else {
            return
        }
        if let existing = seenMarks[id],
           !existing.isEmpty,
           let seenAt = ConductorJSON.parseDate(existing),
           lastTurnAt <= seenAt
        {
            // Never move a mark back.
        } else {
            seenMarks[id] = ConductorJSON.formatDate(lastTurnAt)
            preferences.set(seenMarks, forKey: Self.seenKey)
        }
        state.unseenIDs = Self.unseenIDs(chats: state.chats, marks: seenMarks)
    }

    private func applyLoaded(_ chats: [CodingChatSummary]) {
        let listedIDs = Set(chats.map(\.id))
        var marks = seenMarks.filter { listedIDs.contains($0.key) }
        var changed = marks.count != seenMarks.count
        for chat in chats where marks[chat.id] == nil {
            marks[chat.id] = Self.markString(for: chat)
            changed = true
        }
        seenMarks = marks
        if changed {
            preferences.set(marks, forKey: Self.seenKey)
        }
        let prunedResumed = resumedIDs.filter { listedIDs.contains($0) }
        if prunedResumed != resumedIDs {
            resumedIDs = prunedResumed
            preferences.set(Array(resumedIDs).sorted(), forKey: Self.resumedKey)
        }
        state.chats = chats
        state.unseenIDs = Self.unseenIDs(chats: chats, marks: marks)
        state.resumedIDs = resumedIDs
    }

    private func recordResumed(id: String) {
        guard !resumedIDs.contains(id) else {
            return
        }
        resumedIDs.insert(id)
        preferences.set(Array(resumedIDs).sorted(), forKey: Self.resumedKey)
        state.resumedIDs = resumedIDs
    }

    private static func markString(for chat: CodingChatSummary) -> String {
        guard let lastTurnAt = chat.lastTurnAt else {
            return ""
        }
        return ConductorJSON.formatDate(lastTurnAt)
    }

    private static func unseenIDs(
        chats: [CodingChatSummary],
        marks: [String: String]
    ) -> Set<String> {
        var result = Set<String>()
        for chat in chats {
            guard chat.status != .running else {
                continue
            }
            guard let lastTurnAt = chat.lastTurnAt else {
                continue
            }
            guard let mark = marks[chat.id] else {
                continue
            }
            if mark.isEmpty {
                result.insert(chat.id)
            } else if let seenAt = ConductorJSON.parseDate(mark) {
                if lastTurnAt.timeIntervalSince(seenAt) > 0.001 {
                    result.insert(chat.id)
                }
            } else {
                result.insert(chat.id)
            }
        }
        return result
    }
}
