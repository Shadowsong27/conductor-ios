import Foundation
import Combine
import ConductorCore

enum ResumeExistingOutcome {
    case created(CodingChatSummary)
    case existing(chatId: String, title: String)
}

@MainActor
final class ResumeExistingModel: ObservableObject {
    @Published private(set) var state: ResumeExistingCore.State
    @Published private(set) var isResuming = false
    @Published private(set) var actionError: String?

    private let core: ResumeExistingCore

    init(
        credentials: ServerCredentials,
        transport: HTTPTransport = URLSessionTransport()
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let core = ResumeExistingCore(client: client)
        self.core = core
        self.state = core.state
        core.onChange = { [weak self] newState in
            self?.state = newState
        }
    }

    var visible: [ExternalCodingSession] { core.visible }
    var selectedSession: ExternalCodingSession? { core.selectedSession }
    var pastedSessionId: String? { core.pastedSessionId }
    var resumeTarget: ResumeTarget? { core.resumeTarget }
    var buttonText: String { core.buttonText }
    var canResume: Bool { core.resumeTarget != nil }
    var errorText: String? { actionError ?? state.error }
    var isLoading: Bool { state.isLoading }
    var hasLoaded: Bool { state.hasLoaded }

    func load() async {
        await core.load()
    }

    func setQuery(_ text: String) {
        actionError = nil
        core.setQuery(text)
    }

    func setHarnessFilter(_ filter: ResumeHarnessFilter) {
        actionError = nil
        core.setHarnessFilter(filter)
    }

    func select(_ sessionId: String) {
        actionError = nil
        core.select(sessionId)
    }

    func setFolder(_ text: String) {
        actionError = nil
        core.setFolder(text)
    }

    func resume(using chats: CodingChatsModel) async -> ResumeExistingOutcome? {
        actionError = nil
        guard !isResuming, let target = core.resumeTarget else {
            return nil
        }
        switch target {
        case .openExisting(let chatId):
            let title = core.selectedSession?.title ?? "Coding Chat"
            return .existing(chatId: chatId, title: title)
        case .create(let request):
            isResuming = true
            defer { isResuming = false }
            let created = await chats.create(request)
            guard let created else {
                actionError = chats.state.error ?? "Could not resume this session."
                return nil
            }
            return .created(created)
        }
    }
}
