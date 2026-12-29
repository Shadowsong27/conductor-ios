import Foundation
import Combine
import CoreGraphics
import ConductorCore

struct TerminalRoute: Identifiable, Hashable {
    let target: TerminalTarget
    let title: String
    let initialMode: TerminalMode
    let isConductor: Bool
    let sourceBadge: ExternalTerminalSource?

    init(
        target: TerminalTarget,
        title: String,
        initialMode: TerminalMode,
        isConductor: Bool,
        sourceBadge: ExternalTerminalSource? = nil
    ) {
        self.target = target
        self.title = title
        self.initialMode = initialMode
        self.isConductor = isConductor
        self.sourceBadge = sourceBadge
    }

    var id: TerminalTarget {
        target
    }
}

@MainActor
final class TerminalScreenModel: ObservableObject {
    static let fontSizeKey = "terminal.fontSize"
    static let minFontSize: CGFloat = 6
    static let maxFontSize: CGFloat = 24
    static let defaultFontSize: CGFloat = 12

    let route: TerminalRoute
    let host: TerminalHostController

    @Published private(set) var clientState: TerminalWebSocketClient.State
    @Published private(set) var fontSize: CGFloat
    @Published private(set) var isScrolledUp = false
    @Published private(set) var stopError: String?
    @Published private(set) var isStopping = false

    private let client: TerminalWebSocketClient
    private let store: CredentialStore
    private let transport: HTTPTransport
    private let defaults: UserDefaults
    private var containerSize: CGSize = .zero
    private var phoneSize: TerminalSize?
    private var started = false
    private var closed = false

    init(
        route: TerminalRoute,
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport,
        defaults: UserDefaults = .standard
    ) {
        self.route = route
        self.store = store
        self.transport = transport
        self.defaults = defaults

        let savedNumber = defaults.object(forKey: Self.fontSizeKey) as? NSNumber
        let savedSize = CGFloat(savedNumber?.doubleValue ?? Double(Self.defaultFontSize))
        let initialFontSize = Self.clampFontSize(savedSize)
        self.fontSize = initialFontSize

        let host = TerminalHostController(
            fontSize: initialFontSize,
            mode: route.initialMode,
            palette: ThemeStore.shared.palette.terminal
        )
        let client = TerminalWebSocketClient(
            target: route.target,
            mode: route.initialMode,
            phoneSize: nil,
            requestBuilder: { target, cols, rows, observe in
                guard let credentials = try store.load() else {
                    throw SessionInboxError.notConnected
                }
                let api = ConductorAPIClient(
                    baseURL: credentials.serverURL,
                    token: credentials.token,
                    transport: transport
                )
                return try api.terminalStreamRequest(
                    target: target,
                    cols: cols,
                    rows: rows,
                    observe: observe
                )
            }
        )
        self.host = host
        self.client = client
        self.clientState = client.state

        host.onInput = { [weak self] data in
            _ = self?.client.send(data)
        }
        host.onSizeChanged = { [weak self] in
            self?.recomputePhoneSize()
        }
        host.onScrolled = { [weak self] isUp in
            self?.isScrolledUp = isUp
        }
        host.onContainerSizeChanged = { [weak self] size in
            self?.updateContainerSize(size)
        }
        client.onEvent = { [weak self] event in
            self?.handle(event)
        }
        client.onChange = { [weak self] state in
            self?.clientState = state
        }
    }

    var phase: TerminalWebSocketClient.Phase {
        clientState.phase
    }

    var mode: TerminalMode {
        clientState.mode
    }

    var isLive: Bool {
        if case .live = clientState.phase {
            return true
        }
        return false
    }

    var isEnded: Bool {
        if case .ended = clientState.phase {
            return true
        }
        return false
    }

    var statusPillText: String? {
        switch clientState.phase {
        case .connecting:
            return "Connecting…"
        case .hydrating:
            return "Loading screen…"
        case .waiting:
            if let reason = clientState.reason, !reason.isEmpty {
                return "Reconnecting… · \(reason)"
            }
            return "Reconnecting…"
        case .live:
            return nil
        case .ended(let reason):
            switch reason {
            case .exited:
                return "Session ended"
            case .detached:
                return "Disconnected · Tap to reconnect"
            case .unauthorized:
                return "Connection refused. Check the token in Settings. Tap to retry"
            case .refused(let message):
                return message.isEmpty ? "Connection refused" : message
            }
        }
    }

    var latencyText: String? {
        guard isLive else {
            return nil
        }
        if let latency = clientState.latencyMilliseconds {
            return "\(latency) ms"
        }
        return "— ms"
    }

    var canDecreaseFontSize: Bool {
        fontSize > Self.minFontSize
    }

    var canIncreaseFontSize: Bool {
        fontSize < Self.maxFontSize
    }

    func start() {
        guard !started, !closed else {
            return
        }
        started = true
        recomputePhoneSize()
        client.start()
    }

    func close() {
        guard !closed else {
            return
        }
        closed = true
        client.close()
    }

    func reconnect() {
        guard !closed else {
            return
        }
        stopError = nil
        if !started {
            start()
        } else {
            client.reconnect()
        }
    }

    func becameActive() {
        guard started, !closed else {
            return
        }
        client.reconnectIfNeeded()
    }

    func enteredBackground() {
        guard started, !closed else {
            return
        }
        client.suspend()
    }

    func updateContainerSize(_ size: CGSize) {
        guard !closed, size.width > 0, size.height > 0 else {
            return
        }
        containerSize = size
        recomputePhoneSize()
    }

    func setMode(_ newMode: TerminalMode) {
        guard newMode != clientState.mode else {
            return
        }
        client.setMode(newMode)
        host.updateMode(newMode)
        if newMode == .fit {
            recomputePhoneSize()
        }
    }

    func setFontSize(_ value: CGFloat) {
        let clamped = Self.clampFontSize(value)
        guard clamped != fontSize else {
            return
        }
        fontSize = clamped
        defaults.set(Double(clamped), forKey: Self.fontSizeKey)
        host.applyFontSize(clamped)
        if clientState.mode == .peek {
            if started, !closed, !isEnded {
                client.reconnect()
            }
        } else {
            recomputePhoneSize()
        }
    }

    func increaseFontSize() {
        setFontSize(fontSize + 1)
    }

    func decreaseFontSize() {
        setFontSize(fontSize - 1)
    }

    @discardableResult
    func sendKey(_ key: TerminalKey) -> Bool {
        let data = TerminalInput.bytes(
            for: key,
            applicationCursor: host.applicationCursorKeys
        )
        return client.send(data)
    }

    @discardableResult
    func sendComposer(_ text: String) -> Bool {
        let items = TerminalInput.composerItems(
            for: text,
            bracketedPaste: host.bracketedPasteMode
        )
        guard !items.isEmpty else {
            return false
        }
        for item in items {
            if !client.send(item) {
                return false
            }
        }
        return true
    }

    func scrollToBottom() {
        host.scrollToBottom()
    }

    @discardableResult
    func stop() async -> Bool {
        guard case .conductor(let id) = route.target else {
            return false
        }
        guard !isStopping else {
            return false
        }
        isStopping = true
        stopError = nil
        defer {
            isStopping = false
        }
        do {
            guard let credentials = try store.load() else {
                stopError = SessionInboxError.notConnected.errorDescription
                return false
            }
            let api = ConductorAPIClient(
                baseURL: credentials.serverURL,
                token: credentials.token,
                transport: transport
            )
            try await api.stopTerminalOrGone(id: id)
            client.close()
            return true
        } catch is CancellationError {
            return false
        } catch {
            stopError = AppSessionCore.message(for: error)
            return false
        }
    }

    private func handle(_ event: TerminalWebSocketClient.Event) {
        switch event {
        case .hydrated(let data, let pane):
            host.hydrate(
                data: data,
                paneSize: pane,
                mode: clientState.mode
            )
        case .output(let data):
            host.feed(data: data)
        }
    }

    private func recomputePhoneSize() {
        guard !closed,
              containerSize.width > 0,
              containerSize.height > 0,
              let cell = host.cellSize() else {
            return
        }
        let cols = max(2, min(1000, Int(containerSize.width / cell.width)))
        let rows = max(2, min(1000, Int(containerSize.height / cell.height)))
        let next = TerminalSize(cols: cols, rows: rows)
        guard next != phoneSize else {
            return
        }
        phoneSize = next
        client.updatePhoneSize(cols: next.cols, rows: next.rows)
    }

    private static func clampFontSize(_ value: CGFloat) -> CGFloat {
        let rounded = value.rounded()
        return min(maxFontSize, max(minFontSize, rounded))
    }
}
