import Foundation

@MainActor
public final class CodingChatsCore {
    public static let seenKey = "codingChat.seen"

    public struct State: Equatable, Sendable {
        public var chats: [CodingChatSummary]
        public var options: CodingChatOptions?
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var hasLoadedSuccessfully: Bool
        public var isCreating: Bool
        public var error: String?
        public var unseenCount: Int

        public init(
            chats: [CodingChatSummary] = [],
            options: CodingChatOptions? = nil,
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            hasLoadedSuccessfully: Bool = false,
            isCreating: Bool = false,
            error: String? = nil,
            unseenCount: Int = 0
        ) {
            self.chats = chats
            self.options = options
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.hasLoadedSuccessfully = hasLoadedSuccessfully
            self.isCreating = isCreating
            self.error = error
            self.unseenCount = unseenCount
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
    private var seenMarks: [String: String]
    private var hasRequestedOptions = false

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
        self.state = State()
    }

    public func load() async {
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

    public func loadOptions(chatId: String) async {
        guard state.options == nil, !hasRequestedOptions else {
            return
        }
        hasRequestedOptions = true
        do {
            let options = try await client.codingChatOptions(chatId: chatId)
            state.options = options
            if options == nil {
                hasRequestedOptions = false
            }
        } catch is CancellationError {
            hasRequestedOptions = false
        } catch {
            // Options are optional; the chat's own stored pick remains usable.
            hasRequestedOptions = false
        }
    }

    public func create(_ request: CodingChatCreate) async -> CodingChatSummary? {
        guard !state.isCreating else {
            return nil
        }
        state.isCreating = true
        state.error = nil
        defer { state.isCreating = false }
        do {
            let created = try await client.createCodingChat(request)
            await load()
            return created
        } catch is CancellationError {
            return nil
        } catch {
            state.error = conductorErrorMessage(for: error)
            return nil
        }
    }

    @discardableResult
    public func close(id: String) async -> Bool {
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

    public func markSeen(id: String) {
        guard let chat = state.chats.first(where: { $0.id == id }) else {
            return
        }
        seenMarks[id] = Self.markString(for: chat)
        preferences.set(seenMarks, forKey: Self.seenKey)
        state.unseenCount = Self.countUnseen(chats: state.chats, marks: seenMarks)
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
        state.chats = chats
        state.unseenCount = Self.countUnseen(chats: chats, marks: marks)
    }

    private static func markString(for chat: CodingChatSummary) -> String {
        guard let lastTurnAt = chat.lastTurnAt else {
            return ""
        }
        return ConductorJSON.formatDate(lastTurnAt)
    }

    private static func countUnseen(
        chats: [CodingChatSummary],
        marks: [String: String]
    ) -> Int {
        var count = 0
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
                count += 1
            } else if let seenAt = ConductorJSON.parseDate(mark) {
                if lastTurnAt.timeIntervalSince(seenAt) > 0.001 {
                    count += 1
                }
            } else {
                count += 1
            }
        }
        return count
    }
}
