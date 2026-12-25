import Foundation

@MainActor
public final class ConductorChatsCore {
    public struct State: Equatable, Sendable {
        public var chats: [ConductorChatRef]
        public var isLoading: Bool
        public var hasLoaded: Bool
        public var hasLoadedSuccessfully: Bool
        public var isStarting: Bool
        public var error: String?

        public init(
            chats: [ConductorChatRef] = [],
            isLoading: Bool = false,
            hasLoaded: Bool = false,
            hasLoadedSuccessfully: Bool = false,
            isStarting: Bool = false,
            error: String? = nil
        ) {
            self.chats = chats
            self.isLoading = isLoading
            self.hasLoaded = hasLoaded
            self.hasLoadedSuccessfully = hasLoadedSuccessfully
            self.isStarting = isStarting
            self.error = error
        }

        public var needsCloseConfirm: Bool {
            chats.contains { $0.open && $0.kind == "main" }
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

    public var needsCloseConfirm: Bool {
        state.needsCloseConfirm
    }

    public func load() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        state.isLoading = true
        do {
            let chats = try await client.conductorChats()
            guard generation == loadGeneration else {
                return
            }
            state.chats = chats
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

    public func startNewMainChat() async -> String? {
        guard !state.isStarting else {
            return nil
        }
        state.isStarting = true
        defer { state.isStarting = false }
        state.error = nil
        do {
            let entry = try await client.startMainConductorChat()
            await load()
            return entry.id
        } catch is CancellationError {
            return nil
        } catch {
            state.error = conductorErrorMessage(for: error)
            return nil
        }
    }
}
