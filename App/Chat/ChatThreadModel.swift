import Foundation
import Combine
import ConductorCore

@MainActor
final class ChatThreadModel: ObservableObject {
    @Published private(set) var state: ChatThreadCore.State

    private let core: ChatThreadCore
    private var isActive = false
    private var pollTask: Task<Void, Never>?
    private var pollGeneration = 0

    init(
        source: ChatThreadCore.Source,
        credentials: ServerCredentials,
        transport: HTTPTransport = URLSessionTransport()
    ) {
        let client = ConductorAPIClient(
            baseURL: credentials.serverURL,
            token: credentials.token,
            transport: transport
        )
        let core = ChatThreadCore(source: source, client: client)
        self.core = core
        self.state = core.state
        core.onChange = { [weak self] state in
            guard let self else { return }
            self.state = state
            self.syncPolling()
        }
    }

    func activate() async {
        isActive = true
        await core.load()
        syncPolling()
    }

    func deactivate() {
        isActive = false
        stopPolling()
    }

    func wake() async {
        isActive = true
        await core.load()
        syncPolling()
    }

    func setComposerText(_ text: String) {
        core.setComposerText(text)
    }

    func send() async {
        await core.send()
    }

    func stop() async {
        await core.stop()
    }

    func continueChat() async {
        await core.continueChat()
    }

    private func syncPolling() {
        if isActive && state.isPolling {
            startPollingIfNeeded()
        } else {
            stopPolling()
        }
    }

    private func startPollingIfNeeded() {
        guard pollTask == nil else {
            return
        }
        pollGeneration &+= 1
        let generation = pollGeneration
        pollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task<Never, Never>.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled,
                      let self,
                      self.pollGeneration == generation,
                      self.isActive
                else {
                    break
                }
                guard self.state.isPolling else {
                    break
                }
                await self.core.poll()
            }
            guard let self, self.pollGeneration == generation else {
                return
            }
            self.pollTask = nil
        }
    }

    private func stopPolling() {
        pollGeneration &+= 1
        pollTask?.cancel()
        pollTask = nil
    }
}
