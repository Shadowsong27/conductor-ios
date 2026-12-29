import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
public protocol TerminalClock: AnyObject {
    func now() -> TimeInterval
    func sleep(for duration: TimeInterval) async
}

@MainActor
public final class SystemTerminalClock: TerminalClock {
    public init() {}

    public func now() -> TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    public func sleep(for duration: TimeInterval) async {
        guard duration > 0 else {
            return
        }
        let nanoseconds = UInt64((duration * 1_000_000_000).rounded())
        try? await Task.sleep(nanoseconds: nanoseconds)
    }
}

public typealias TerminalRequestBuilder = @MainActor (
    _ target: TerminalTarget,
    _ cols: Int,
    _ rows: Int,
    _ observe: Bool
) throws -> URLRequest

public typealias TerminalSocketFactory = @MainActor (
    _ request: URLRequest
) throws -> TerminalSocket

@MainActor
public final class TerminalWebSocketClient {
    public enum Phase: Equatable, Sendable {
        case connecting
        case hydrating
        case live
        case waiting
        case ended(EndReason)
    }

    public enum EndReason: Equatable, Sendable {
        case exited
        case detached
        case unauthorized
        case refused(reason: String)
    }

    public enum Event: Equatable, Sendable {
        case hydrated(data: Data, paneSize: TerminalSize)
        case output(Data)
    }

    public struct State: Equatable, Sendable {
        public var phase: Phase
        public var mode: TerminalMode
        public var latencyMilliseconds: Int?
        public var reason: String?

        public init(
            phase: Phase,
            mode: TerminalMode,
            latencyMilliseconds: Int? = nil,
            reason: String? = nil
        ) {
            self.phase = phase
            self.mode = mode
            self.latencyMilliseconds = latencyMilliseconds
            self.reason = reason
        }
    }

    private struct OutboundItem {
        let message: TerminalSocketMessage
        let waiterID: Int?
    }

    private static let retryDelays: [TimeInterval] = [0.5, 1, 2, 4, 8, 15]
    private static let pingInterval: TimeInterval = 10
    private static let attemptLimit: TimeInterval = 20
    private static let wakeProbeTimeout: TimeInterval = 1.5
    private static let wakeStaleAge: TimeInterval = 5
    private static let maxChunkSize = 16_384
    private static let minimumDimension = 2
    private static let maximumDimension = 1000
    private static let finalErrorCodes: Set<String> = [
        "unknown_terminal",
        "unknown_session",
        "bad_terminal_id",
        "bad_session_name",
        "invalid_session_name",
        "not_external",
        "bad_frame",
    ]

    public private(set) var state: State {
        didSet {
            if state != oldValue {
                onChange?(state)
            }
        }
    }

    public var onChange: ((State) -> Void)?
    public var onEvent: ((Event) -> Void)?

    public let target: TerminalTarget
    public private(set) var phoneSize: TerminalSize?

    private let clock: TerminalClock
    private let requestBuilder: TerminalRequestBuilder
    private let socketFactory: TerminalSocketFactory

    private var socket: TerminalSocket?
    private var connectionGeneration = 0
    private var receiveTask: Task<Void, Never>?
    private var sendTask: Task<Void, Never>?
    private var outgoing: [OutboundItem] = []
    private var outboundWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextOutboundWaiterID = 0
    private var heldReplay = Data()

    private var retryTask: Task<Void, Never>?
    private var attemptTimeoutTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var wakeProbeTask: Task<Void, Never>?
    private var modeTransitionTask: Task<Void, Never>?

    private var connectionStartedAt: TimeInterval = 0
    private var pendingPingAt: TimeInterval?
    private var wakeProbeGeneration = 0
    private var awaitingWakeProbe = false
    private var retryCount = 0
    private var isSuspended = false
    private var hasStarted = false
    private var isClosed = false

    public init(
        target: TerminalTarget,
        mode: TerminalMode = .fit,
        phoneSize: TerminalSize? = nil,
        clock: TerminalClock? = nil,
        requestBuilder: @escaping TerminalRequestBuilder,
        socketFactory: TerminalSocketFactory? = nil
    ) {
        self.target = target
        self.clock = clock ?? SystemTerminalClock()
        self.requestBuilder = requestBuilder
        self.socketFactory = socketFactory ?? { request in
            URLSessionTerminalSocket(request: request)
        }
        self.phoneSize = phoneSize.map { Self.clampSize($0) }
        self.state = State(phase: .waiting, mode: mode)
    }

    public func start() {
        guard !isClosed, !hasStarted else {
            return
        }
        hasStarted = true
        isSuspended = false
        connectNow()
    }

    public func reconnect() {
        guard !isClosed else {
            return
        }
        hasStarted = true
        isSuspended = false
        cancelScheduledRetry()
        retryCount = 0
        modeTransitionTask?.cancel()
        modeTransitionTask = nil
        connectNow()
    }

    public func reconnectIfNeeded() {
        guard !isClosed, hasStarted else {
            return
        }
        isSuspended = false
        switch state.phase {
        case .waiting:
            cancelScheduledRetry()
            connectNow()
        case .live:
            startPingLoop()
            startWakeProbe()
        case .connecting, .hydrating:
            let elapsed = clock.now() - connectionStartedAt
            if elapsed > Self.wakeStaleAge {
                cancelScheduledRetry()
                connectNow()
            } else {
                startAttemptTimeout(generation: connectionGeneration)
            }
        case .ended(let reason):
            if reason == .detached {
                cancelScheduledRetry()
                connectNow()
            }
        }
    }

    public func suspend() {
        guard !isClosed else {
            return
        }
        isSuspended = true
        retryTask?.cancel()
        retryTask = nil
        attemptTimeoutTask?.cancel()
        attemptTimeoutTask = nil
        pingTask?.cancel()
        pingTask = nil
        wakeProbeTask?.cancel()
        wakeProbeTask = nil
        wakeProbeGeneration &+= 1
        awaitingWakeProbe = false
        pendingPingAt = nil
    }

    public func close() {
        guard !isClosed else {
            return
        }
        isClosed = true
        isSuspended = false
        retryTask?.cancel()
        retryTask = nil
        attemptTimeoutTask?.cancel()
        attemptTimeoutTask = nil
        pingTask?.cancel()
        pingTask = nil
        wakeProbeTask?.cancel()
        wakeProbeTask = nil
        wakeProbeGeneration &+= 1
        awaitingWakeProbe = false
        modeTransitionTask?.cancel()
        modeTransitionTask = nil
        invalidateConnection()
        state.latencyMilliseconds = nil
    }

    @discardableResult
    public func send(_ data: Data) -> Bool {
        guard case .live = state.phase, socket != nil, !isClosed else {
            return false
        }
        if data.isEmpty {
            return true
        }
        var offset = 0
        while offset < data.count {
            let end = min(offset + Self.maxChunkSize, data.count)
            let chunk = data.subdata(in: offset..<end)
            outgoing.append(OutboundItem(message: .binary(chunk), waiterID: nil))
            offset = end
        }
        startSendPumpIfNeeded(generation: connectionGeneration)
        return true
    }

    public func setMode(_ newMode: TerminalMode) {
        guard !isClosed, newMode != state.mode else {
            return
        }
        state.mode = newMode
        modeTransitionTask?.cancel()
        modeTransitionTask = nil
        switch state.phase {
        case .live:
            if newMode == .fit {
                enqueueFrame(.mode(observe: false))
                if let phone = phoneSize {
                    enqueueFrame(.claim(cols: phone.cols, rows: phone.rows))
                }
            } else {
                let generation = connectionGeneration
                modeTransitionTask = Task { [weak self] in
                    guard let self else {
                        return
                    }
                    await self.enqueueFrameAndWait(.mode(observe: true), generation: generation)
                    guard !Task.isCancelled else {
                        return
                    }
                    guard self.connectionGeneration == generation,
                          self.state.phase == .live,
                          self.state.mode == .peek else {
                        return
                    }
                    self.modeTransitionTask = nil
                    self.connectNow()
                }
            }
        case .connecting, .hydrating:
            cancelScheduledRetry()
            connectNow()
        case .waiting:
            if hasStarted, !isSuspended, retryTask == nil, newMode == .peek || phoneSize != nil {
                connectNow()
            }
        case .ended:
            break
        }
    }

    public func updatePhoneSize(cols: Int, rows: Int) {
        guard !isClosed else {
            return
        }
        let next = Self.clampSize(TerminalSize(cols: cols, rows: rows))
        guard next != phoneSize else {
            return
        }
        phoneSize = next
        switch state.phase {
        case .live:
            if state.mode == .fit {
                enqueueFrame(.resize(cols: next.cols, rows: next.rows))
            }
        case .waiting:
            if hasStarted, !isSuspended, state.mode == .fit, retryTask == nil, socket == nil {
                connectNow()
            }
        case .connecting, .hydrating, .ended:
            break
        }
    }

    private static func peekSize(for target: TerminalTarget) -> TerminalSize {
        switch target {
        case .external(_, let source, _) where source == .herdr:
            return .herdrPeek
        default:
            return .peekLimit
        }
    }

    private static func clampSize(_ size: TerminalSize) -> TerminalSize {
        TerminalSize(
            cols: max(minimumDimension, min(maximumDimension, size.cols)),
            rows: max(minimumDimension, min(maximumDimension, size.rows))
        )
    }

    private func connectNow() {
        guard !isClosed, !isSuspended else {
            return
        }
        cancelScheduledRetry()
        invalidateConnection()
        let requestCols: Int
        let requestRows: Int
        let observe: Bool
        switch state.mode {
        case .peek:
            observe = true
            let peek = Self.peekSize(for: target)
            requestCols = peek.cols
            requestRows = peek.rows
        case .fit:
            observe = false
            guard let phone = phoneSize else {
                state.phase = .waiting
                state.reason = nil
                state.latencyMilliseconds = nil
                return
            }
            requestCols = phone.cols
            requestRows = phone.rows
        }
        let request: URLRequest
        do {
            request = try requestBuilder(target, requestCols, requestRows, observe)
        } catch {
            finishEnded(.refused(reason: Self.reasonText(for: error)))
            return
        }
        let newSocket: TerminalSocket
        do {
            newSocket = try socketFactory(request)
        } catch {
            handleSocketFailure(error)
            return
        }
        socket = newSocket
        connectionStartedAt = clock.now()
        state.phase = .connecting
        state.reason = nil
        state.latencyMilliseconds = nil
        let generation = connectionGeneration
        startReceiveLoop(socket: newSocket, generation: generation)
        startAttemptTimeout(generation: generation)
    }

    private func invalidateConnection() {
        connectionGeneration &+= 1
        receiveTask?.cancel()
        receiveTask = nil
        sendTask?.cancel()
        sendTask = nil
        socket?.close()
        socket = nil
        outgoing.removeAll()
        resumeAllOutboundWaiters()
        heldReplay = Data()
        pendingPingAt = nil
        awaitingWakeProbe = false
        wakeProbeTask?.cancel()
        wakeProbeTask = nil
        wakeProbeGeneration &+= 1
        attemptTimeoutTask?.cancel()
        attemptTimeoutTask = nil
        pingTask?.cancel()
        pingTask = nil
        connectionStartedAt = 0
    }

    private func startReceiveLoop(socket: TerminalSocket, generation: Int) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self, weak socket] in
            guard let socket else {
                return
            }
            while !Task.isCancelled {
                let message: TerminalSocketMessage
                do {
                    message = try await socket.receive()
                } catch {
                    guard !Task.isCancelled, let self else {
                        return
                    }
                    guard self.connectionGeneration == generation else {
                        return
                    }
                    self.receiveTask = nil
                    self.handleSocketFailure(error)
                    return
                }
                guard !Task.isCancelled, let self else {
                    return
                }
                guard self.connectionGeneration == generation else {
                    return
                }
                self.process(message, generation: generation)
            }
        }
    }

    private func process(_ message: TerminalSocketMessage, generation: Int) {
        guard connectionGeneration == generation else {
            return
        }
        switch message {
        case .binary(let data):
            handleBinary(data)
        case .text(let text):
            guard let data = text.data(using: .utf8),
                  let frame = try? JSONDecoder().decode(TerminalControlFrame.self, from: data)
            else {
                return
            }
            handleFrame(frame, generation: generation)
        }
    }

    private func handleBinary(_ data: Data) {
        switch state.phase {
        case .connecting, .hydrating:
            heldReplay.append(data)
        case .live:
            onEvent?(.output(data))
        case .waiting, .ended:
            break
        }
    }

    private func handleFrame(_ frame: TerminalControlFrame, generation: Int) {
        guard connectionGeneration == generation else {
            return
        }
        switch frame {
        case .ping:
            enqueueFrame(.pong)
        case .pong:
            handlePong()
        case .meta:
            if state.phase == .connecting {
                state.phase = .hydrating
            }
        case .ready(let cols, let rows):
            handleReady(cols: cols, rows: rows, generation: generation)
        case .closed(let reason):
            handleClosed(reason)
        case .error(let code, let reason):
            handleError(code: code, reason: reason)
        case .resize, .claim, .mode:
            break
        }
    }

    private func handleReady(cols: Int, rows: Int, generation: Int) {
        switch state.phase {
        case .connecting, .hydrating:
            break
        case .live, .waiting, .ended:
            return
        }
        attemptTimeoutTask?.cancel()
        attemptTimeoutTask = nil
        retryCount = 0
        pendingPingAt = nil
        state.phase = .live
        state.reason = nil
        state.latencyMilliseconds = nil
        let replay = heldReplay
        heldReplay = Data()
        let paneSize = TerminalSize(cols: cols, rows: rows)
        onEvent?(.hydrated(data: replay, paneSize: paneSize))
        guard connectionGeneration == generation, state.phase == .live else {
            return
        }
        if state.mode == .fit, let phone = phoneSize, phone != paneSize {
            enqueueFrame(.claim(cols: phone.cols, rows: phone.rows))
        }
        startPingLoop()
    }

    private func handleClosed(_ reason: ClosedReason) {
        switch reason {
        case .exited:
            finishEnded(.exited)
        case .detached:
            finishEnded(.detached)
        case .engineLost, .idle, .unrecognized:
            invalidateConnection()
            enterWaiting(reason: nil)
        }
    }

    private func handleError(code: String, reason: String) {
        if Self.finalErrorCodes.contains(code) {
            finishEnded(.refused(reason: reason.isEmpty ? code : reason))
        } else {
            invalidateConnection()
            enterWaiting(reason: reason.isEmpty ? nil : reason)
        }
    }

    private func handleSocketFailure(_ error: Error) {
        if let socketError = error as? TerminalSocketError,
           case .refused(let status) = socketError {
            if status == 401 || status == 403 {
                finishEnded(.unauthorized)
            } else {
                invalidateConnection()
                enterWaiting(reason: nil)
            }
            return
        }
        invalidateConnection()
        enterWaiting(reason: nil)
    }

    private func enterWaiting(reason: String?) {
        let delay = Self.retryDelays[min(retryCount, Self.retryDelays.count - 1)]
        retryCount += 1
        state.phase = .waiting
        state.reason = reason
        state.latencyMilliseconds = nil
        scheduleRetry(after: delay)
    }

    private func scheduleRetry(after delay: TimeInterval) {
        retryTask?.cancel()
        retryTask = nil
        guard !isSuspended, !isClosed else {
            return
        }
        let clock = self.clock
        let generation = connectionGeneration
        retryTask = Task { [weak self] in
            await clock.sleep(for: delay)
            guard !Task.isCancelled, let self else {
                return
            }
            guard self.connectionGeneration == generation,
                  case .waiting = self.state.phase,
                  !self.isSuspended,
                  !self.isClosed else {
                return
            }
            self.retryTask = nil
            self.connectNow()
        }
    }

    private func cancelScheduledRetry() {
        retryTask?.cancel()
        retryTask = nil
    }

    private func finishEnded(_ reason: EndReason) {
        cancelScheduledRetry()
        modeTransitionTask?.cancel()
        modeTransitionTask = nil
        invalidateConnection()
        state.phase = .ended(reason)
        state.reason = nil
        state.latencyMilliseconds = nil
    }

    private func startAttemptTimeout(generation: Int) {
        attemptTimeoutTask?.cancel()
        attemptTimeoutTask = nil
        guard !isSuspended, !isClosed else {
            return
        }
        let clock = self.clock
        attemptTimeoutTask = Task { [weak self] in
            await clock.sleep(for: Self.attemptLimit)
            guard !Task.isCancelled, let self else {
                return
            }
            guard self.connectionGeneration == generation else {
                return
            }
            switch self.state.phase {
            case .connecting, .hydrating:
                self.attemptTimeoutTask = nil
                self.invalidateConnection()
                self.enterWaiting(reason: nil)
            case .live, .waiting, .ended:
                break
            }
        }
    }

    private func startPingLoop() {
        pingTask?.cancel()
        pingTask = nil
        guard !isSuspended, !isClosed else {
            return
        }
        let clock = self.clock
        let generation = connectionGeneration
        pingTask = Task { [weak self] in
            while !Task.isCancelled {
                await clock.sleep(for: Self.pingInterval)
                guard !Task.isCancelled, let self else {
                    return
                }
                guard self.connectionGeneration == generation,
                      case .live = self.state.phase,
                      !self.isSuspended else {
                    return
                }
                if self.pendingPingAt != nil {
                    self.pingTask = nil
                    self.invalidateConnection()
                    self.enterWaiting(reason: nil)
                    return
                }
                self.pendingPingAt = clock.now()
                self.enqueueFrame(.ping)
            }
        }
    }

    private func startWakeProbe() {
        guard case .live = state.phase, !isSuspended else {
            return
        }
        wakeProbeTask?.cancel()
        wakeProbeTask = nil
        wakeProbeGeneration &+= 1
        let probeID = wakeProbeGeneration
        let generation = connectionGeneration
        awaitingWakeProbe = true
        pendingPingAt = clock.now()
        enqueueFrame(.ping)
        let clock = self.clock
        wakeProbeTask = Task { [weak self] in
            await clock.sleep(for: Self.wakeProbeTimeout)
            guard !Task.isCancelled, let self else {
                return
            }
            guard self.connectionGeneration == generation,
                  self.awaitingWakeProbe,
                  self.wakeProbeGeneration == probeID else {
                return
            }
            self.awaitingWakeProbe = false
            self.wakeProbeTask = nil
            self.pendingPingAt = nil
            self.connectNow()
        }
    }

    private func handlePong() {
        if awaitingWakeProbe {
            awaitingWakeProbe = false
            wakeProbeTask?.cancel()
            wakeProbeTask = nil
            wakeProbeGeneration &+= 1
        }
        if let sentAt = pendingPingAt {
            let elapsed = max(0, clock.now() - sentAt)
            state.latencyMilliseconds = Int((elapsed * 1000).rounded())
            pendingPingAt = nil
        }
    }

    private func enqueueFrame(_ frame: TerminalControlFrame) {
        guard socket != nil else {
            return
        }
        guard let data = try? JSONEncoder().encode(frame),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        outgoing.append(OutboundItem(message: .text(text), waiterID: nil))
        startSendPumpIfNeeded(generation: connectionGeneration)
    }

    private func enqueueFrameAndWait(
        _ frame: TerminalControlFrame,
        generation: Int
    ) async {
        guard connectionGeneration == generation, socket != nil else {
            return
        }
        guard let data = try? JSONEncoder().encode(frame),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        let waiterID = nextOutboundWaiterID
        nextOutboundWaiterID += 1
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            outboundWaiters[waiterID] = continuation
            outgoing.append(OutboundItem(message: .text(text), waiterID: waiterID))
            startSendPumpIfNeeded(generation: generation)
        }
    }

    private func startSendPumpIfNeeded(generation: Int) {
        guard sendTask == nil, let socket else {
            return
        }
        sendTask = Task { [weak self, weak socket] in
            guard let socket else {
                return
            }
            while !Task.isCancelled {
                guard let self else {
                    return
                }
                guard self.connectionGeneration == generation else {
                    return
                }
                guard !self.outgoing.isEmpty else {
                    self.sendTask = nil
                    return
                }
                let item = self.outgoing.removeFirst()
                do {
                    try await socket.send(item.message)
                } catch {
                    self.resumeOutboundWaiter(id: item.waiterID)
                    guard !Task.isCancelled, self.connectionGeneration == generation else {
                        return
                    }
                    self.sendTask = nil
                    self.handleSocketFailure(error)
                    return
                }
                self.resumeOutboundWaiter(id: item.waiterID)
            }
        }
    }

    private func resumeOutboundWaiter(id: Int?) {
        guard let id, let continuation = outboundWaiters.removeValue(forKey: id) else {
            return
        }
        continuation.resume()
    }

    private func resumeAllOutboundWaiters() {
        let waiters = outboundWaiters
        outboundWaiters.removeAll()
        for continuation in waiters.values {
            continuation.resume()
        }
    }

    private static func reasonText(for error: Error) -> String {
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        let description = error.localizedDescription
        return description.isEmpty ? "Connection refused" : description
    }
}
