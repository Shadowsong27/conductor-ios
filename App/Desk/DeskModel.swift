import Foundation
import Combine
import ConductorCore

@MainActor
final class DeskModel: ObservableObject {
    @Published private(set) var state: DeskCore.State

    private let core: DeskCore

    init(
        credentials: ServerCredentials,
        onSummaryRefresh: @escaping () -> Void = {},
        transport: HTTPTransport
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let core = DeskCore(client: client, onSummaryRefresh: onSummaryRefresh)
        self.core = core
        self.state = core.state
        core.onChange = { [weak self] state in
            self?.state = state
        }
    }

    func load() async {
        async let autopilotLoad: Void = core.loadAutopilot()
        async let deskLoad: Void = core.load()
        _ = await (autopilotLoad, deskLoad)
    }

    func setPicked(_ optionId: String?, for decisionId: String) {
        core.setPicked(optionId, for: decisionId)
    }

    func setWords(_ words: String, for decisionId: String) {
        core.setWords(words, for: decisionId)
    }

    func canSend(for decisionId: String) -> Bool {
        core.canSend(for: decisionId)
    }

    func answer(id: String) async {
        await core.answer(id: id)
        if !state.decisions.contains(where: { $0.id == id }), state.notice == nil {
            await core.load()
        }
    }
}
