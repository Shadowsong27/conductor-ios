import Foundation

public enum PushTestState: Equatable, Sendable {
    case idle
    case sending
    case sent(String)
    case notConfigured
    case failed(String)

    public var message: String? {
        switch self {
        case .idle, .sending:
            return nil
        case .sent(let kind):
            return "Test alert sent through \(kind)."
        case .notConfigured:
            return "No push webhook is set on the server. Set notifications in the server settings."
        case .failed(let text):
            return text
        }
    }

    public var isError: Bool {
        switch self {
        case .failed, .notConfigured:
            return true
        case .idle, .sending, .sent:
            return false
        }
    }

    public var isSending: Bool {
        if case .sending = self {
            return true
        }
        return false
    }
}

@MainActor
public final class PushTestCore {
    public struct State: Equatable, Sendable {
        public var credentials: ServerCredentials?
        public var pushTest: PushTestState

        public init(credentials: ServerCredentials? = nil, pushTest: PushTestState = .idle) {
            self.credentials = credentials
            self.pushTest = pushTest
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

    public let store: CredentialStore
    public let transport: HTTPTransport

    private var inFlight = false
    private var refreshGeneration = 0

    public init(store: CredentialStore, transport: HTTPTransport) {
        self.store = store
        self.transport = transport
        var initial = State()
        initial.credentials = try? store.load()
        self.state = initial
    }

    public func send() async {
        guard !inFlight else {
            return
        }
        inFlight = true
        defer {
            inFlight = false
        }

        let loadedCredentials: ServerCredentials?
        do {
            loadedCredentials = try store.load()
        } catch {
            state.pushTest = .failed(AppSessionCore.loadErrorMessage(for: error))
            return
        }

        if loadedCredentials != state.credentials {
            refreshGeneration &+= 1
            state.credentials = loadedCredentials
            state.pushTest = .idle
        }

        guard let credentials = loadedCredentials else {
            state.pushTest = .failed("Connect to a server first.")
            return
        }

        let generation = refreshGeneration
        state.pushTest = .sending
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        do {
            let result = try await client.sendTestNotification()
            guard refreshGeneration == generation, state.credentials == credentials else {
                return
            }
            if result.sent {
                state.pushTest = .sent(result.kind)
            } else {
                state.pushTest = .failed("The server did not send the test alert.")
            }
        } catch is CancellationError {
            guard refreshGeneration == generation else {
                return
            }
            state.pushTest = .idle
        } catch let error as ConductorAPIError {
            guard refreshGeneration == generation, state.credentials == credentials else {
                return
            }
            state.pushTest = Self.map(error)
        } catch {
            guard refreshGeneration == generation, state.credentials == credentials else {
                return
            }
            state.pushTest = .failed(AppSessionCore.message(for: error))
        }
    }

    public func credentialsChanged() {
        let loaded: ServerCredentials?
        do {
            loaded = try store.load()
        } catch {
            loaded = nil
        }
        guard loaded != state.credentials else {
            return
        }
        refreshGeneration &+= 1
        state.credentials = loaded
        state.pushTest = .idle
    }

    private nonisolated static func map(_ error: ConductorAPIError) -> PushTestState {
        if case .server(let status, let code, let message) = error {
            if status == 409, code == "notifications_not_configured" {
                return .notConfigured
            }
            if code == "webhook_failed" {
                let detail = message.flatMap { $0.isEmpty ? nil : $0 } ?? "unknown error"
                return .failed("The webhook refused the alert: \(detail).")
            }
        }
        return .failed(AppSessionCore.message(for: error))
    }
}
