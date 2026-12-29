import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import ConductorCore

@MainActor
private final class FakeTerminalClock: TerminalClock {
    private(set) var currentTime: TimeInterval = 0
    private var nextID = 0
    private var sleepers: [Int: (deadline: TimeInterval, continuation: CheckedContinuation<Void, Never>)] = [:]

    func now() -> TimeInterval {
        currentTime
    }

    var earliestDeadline: TimeInterval? {
        sleepers.values.map(\.deadline).min()
    }

    func sleep(for duration: TimeInterval) async {
        let id = nextID
        nextID += 1
        let deadline = currentTime + duration
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled {
                    continuation.resume()
                    return
                }
                sleepers[id] = (deadline, continuation)
            }
        } onCancel: { [weak self] in
            Task { @MainActor in
                self?.cancelSleeper(id)
            }
        }
    }

    private func cancelSleeper(_ id: Int) {
        guard let sleeper = sleepers.removeValue(forKey: id) else {
            return
        }
        sleeper.continuation.resume()
    }

    func advance(by interval: TimeInterval) async {
        currentTime += interval
        await fireDueSleepers()
        await settle()
    }

    func advanceToNextSleep() async -> TimeInterval? {
        guard let deadline = earliestDeadline else {
            return nil
        }
        let interval = max(0, deadline - currentTime)
        await advance(by: interval)
        return interval
    }

    private func fireDueSleepers() async {
        while true {
            let due = sleepers
                .filter { $0.value.deadline <= currentTime + 0.000_000_1 }
                .sorted { $0.value.deadline < $1.value.deadline }
            if due.isEmpty {
                return
            }
            for (id, sleeper) in due {
                sleepers.removeValue(forKey: id)
                sleeper.continuation.resume()
            }
            await settle()
        }
    }

    func settle() async {
        for _ in 0..<40 {
            await Task.yield()
        }
    }
}

@MainActor
private final class FakeTerminalSocket: TerminalSocket {
    let request: URLRequest
    private var incoming: [Result<TerminalSocketMessage, any Error>] = []
    private var receiveWaiter: CheckedContinuation<TerminalSocketMessage, any Error>?
    private(set) var sent: [TerminalSocketMessage] = []
    private(set) var events: [String] = []
    private(set) var closed = false

    init(request: URLRequest) {
        self.request = request
    }

    func send(_ message: TerminalSocketMessage) async throws {
        sent.append(message)
        events.append("send")
    }

    func receive() async throws -> TerminalSocketMessage {
        if !incoming.isEmpty {
            return try incoming.removeFirst().get()
        }
        if closed {
            throw URLError(.cancelled)
        }
        return try await withCheckedThrowingContinuation { continuation in
            receiveWaiter = continuation
        }
    }

    func close() {
        guard !closed else {
            return
        }
        closed = true
        events.append("close")
        if let waiter = receiveWaiter {
            receiveWaiter = nil
            waiter.resume(throwing: URLError(.cancelled))
        }
    }

    func deliverBinary(_ data: Data) {
        deliver(.success(.binary(data)))
    }

    func deliverText(_ text: String) {
        deliver(.success(.text(text)))
    }

    func deliverFrame(_ frame: TerminalControlFrame) {
        guard let data = try? JSONEncoder().encode(frame),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        deliver(.success(.text(text)))
    }

    func fail(_ error: any Error) {
        deliver(.failure(error))
    }

    private func deliver(_ result: Result<TerminalSocketMessage, any Error>) {
        if let waiter = receiveWaiter {
            receiveWaiter = nil
            switch result {
            case .success(let message):
                waiter.resume(returning: message)
            case .failure(let error):
                waiter.resume(throwing: error)
            }
        } else {
            incoming.append(result)
        }
    }
}

@MainActor
private final class TestRecorder {
    var requests: [URLRequest] = []
    var sockets: [FakeTerminalSocket] = []
}

@MainActor
private final class ClientHarness {
    let clock: FakeTerminalClock
    let recorder: TestRecorder
    let client: TerminalWebSocketClient
    var events: [TerminalWebSocketClient.Event] = []
    var states: [TerminalWebSocketClient.State] = []

    init(
        target: TerminalTarget = .conductor(id: "a1b2c3d4"),
        mode: TerminalMode = .fit,
        phoneSize: TerminalSize? = TerminalSize(cols: 45, rows: 40)
    ) {
        let clock = FakeTerminalClock()
        let recorder = TestRecorder()
        let client = TerminalWebSocketClient(
            target: target,
            mode: mode,
            phoneSize: phoneSize,
            clock: clock,
            requestBuilder: { _, cols, rows, observe in
                var components = URLComponents()
                components.scheme = "wss"
                components.host = "stream.example.test"
                components.percentEncodedPath = "/api/v1/terminals/fixture/ws"
                components.percentEncodedQuery = "cols=\(cols)&rows=\(rows)&observe=\(observe ? 1 : 0)"
                guard let url = components.url else {
                    throw URLError(.badURL)
                }
                let request = URLRequest(url: url)
                recorder.requests.append(request)
                return request
            },
            socketFactory: { request in
                let socket = FakeTerminalSocket(request: request)
                recorder.sockets.append(socket)
                return socket
            }
        )
        self.clock = clock
        self.recorder = recorder
        self.client = client
        self.states = [client.state]
        client.onEvent = { [weak self] event in
            self?.events.append(event)
        }
        client.onChange = { [weak self] state in
            self?.states.append(state)
        }
    }

    func waitUntil(
        maxYields: Int = 400,
        _ condition: () -> Bool
    ) async -> Bool {
        for _ in 0..<maxYields {
            if condition() {
                return true
            }
            await Task.yield()
        }
        return condition()
    }

    func becomeLive(on socket: FakeTerminalSocket) async {
        socket.deliverFrame(.meta(session: "fixture", cols: 45, rows: 40))
        socket.deliverFrame(.ready(cols: 45, rows: 40))
        let live = await waitUntil { self.client.state.phase == .live }
        XCTAssertTrue(live, "expected the client to reach live")
    }

    func startLive() async throws -> FakeTerminalSocket {
        client.start()
        let socket = try XCTUnwrap(recorder.sockets.first)
        await becomeLive(on: socket)
        return socket
    }

    func textFrames(_ socket: FakeTerminalSocket) -> [TerminalControlFrame] {
        socket.sent.compactMap { message in
            guard case .text(let text) = message else {
                return nil
            }
            return try? JSONDecoder().decode(
                TerminalControlFrame.self,
                from: Data(text.utf8)
            )
        }
    }
}

private func queryValue(_ name: String, in request: URLRequest) -> String? {
    guard let url = request.url,
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
        return nil
    }
    return components.queryItems?.first { $0.name == name }?.value
}

final class TerminalWebSocketClientTests: XCTestCase {
    @MainActor
    func testStreamsMetaHeldBinaryAndReadyThenOutput() async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        harness.client.start()
        let socket = try XCTUnwrap(harness.recorder.sockets.first)

        XCTAssertEqual(harness.client.state.phase, .connecting)
        socket.deliverFrame(.meta(session: "fixture", cols: 45, rows: 40))
        let hydrating = await harness.waitUntil { harness.client.state.phase == .hydrating }
        XCTAssertTrue(hydrating)

        socket.deliverBinary(Data("one".utf8))
        socket.deliverBinary(Data("two".utf8))
        await harness.clock.settle()
        XCTAssertEqual(harness.client.state.phase, .hydrating)
        XCTAssertTrue(harness.events.isEmpty)

        socket.deliverFrame(.ready(cols: 80, rows: 24))
        let live = await harness.waitUntil { harness.client.state.phase == .live }
        XCTAssertTrue(live)
        XCTAssertEqual(
            harness.events,
            [
                .hydrated(
                    data: Data("onetwo".utf8),
                    paneSize: TerminalSize(cols: 80, rows: 24)
                ),
            ]
        )

        socket.deliverBinary(Data("tail".utf8))
        let output = await harness.waitUntil { harness.events.count == 2 }
        XCTAssertTrue(output)
        XCTAssertEqual(harness.events.last, .output(Data("tail".utf8)))
    }

    @MainActor
    func testSendChunksInputAt16KiBBoundariesInOrder() async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        let socket = try await harness.startLive()

        let big = Data((0..<40_000).map { UInt8($0 % 251) })
        XCTAssertTrue(harness.client.send(big))
        XCTAssertTrue(harness.client.send(Data("short".utf8)))

        let sent = await harness.waitUntil { socket.sent.count == 4 }
        XCTAssertTrue(sent)
        let binary: [Data] = socket.sent.compactMap { message in
            guard case .binary(let data) = message else {
                return nil
            }
            return data
        }
        XCTAssertEqual(binary.count, 4)
        XCTAssertEqual(binary.map(\.count), [16_384, 16_384, 7_232, 5])
        XCTAssertEqual(binary[0] + binary[1] + binary[2], big)
        XCTAssertEqual(binary[3], Data("short".utf8))
    }

    @MainActor
    func testSendReturnsFalseAndSendsNothingWhenNotLive() async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        harness.client.start()
        let socket = try XCTUnwrap(harness.recorder.sockets.first)

        XCTAssertEqual(harness.client.state.phase, .connecting)
        XCTAssertFalse(harness.client.send(Data("connecting".utf8)))

        socket.deliverFrame(.meta(session: "fixture", cols: 45, rows: 40))
        let hydrating = await harness.waitUntil { harness.client.state.phase == .hydrating }
        XCTAssertTrue(hydrating)
        XCTAssertFalse(harness.client.send(Data("hydrating".utf8)))

        socket.deliverFrame(.closed(reason: .idle))
        let waiting = await harness.waitUntil { harness.client.state.phase == .waiting }
        XCTAssertTrue(waiting)
        XCTAssertFalse(harness.client.send(Data("waiting".utf8)))

        await harness.clock.settle()
        XCTAssertTrue(socket.sent.isEmpty)
    }

    @MainActor
    func testAnswersServerPingAndMeasuresOwnPingLatency() async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        let socket = try await harness.startLive()

        socket.deliverFrame(.ping)
        let pong = await harness.waitUntil {
            harness.textFrames(socket).contains(.pong)
        }
        XCTAssertTrue(pong)
        await harness.clock.settle()

        await harness.clock.advance(by: 10)
        let ping = await harness.waitUntil {
            harness.textFrames(socket).contains(.ping)
        }
        XCTAssertTrue(ping)
        XCTAssertNil(harness.client.state.latencyMilliseconds)

        await harness.clock.advance(by: 0.04)
        socket.deliverFrame(.pong)
        let measured = await harness.waitUntil {
            harness.client.state.latencyMilliseconds == 40
        }
        XCTAssertTrue(measured)
        XCTAssertEqual(harness.client.state.latencyMilliseconds, 40)
    }

    @MainActor
    func testIgnoresUnknownAndUnreadableTextFramesWhileLive() async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        let socket = try await harness.startLive()

        socket.deliverText("{\"type\":\"future_frame\"}")
        socket.deliverText("not json")
        await harness.clock.settle()
        XCTAssertEqual(harness.client.state.phase, .live)

        socket.deliverBinary(Data("after".utf8))
        let output = await harness.waitUntil {
            harness.events.last == .output(Data("after".utf8))
        }
        XCTAssertTrue(output)
        XCTAssertEqual(harness.client.state.phase, .live)
    }

    @MainActor
    func testRetryBackoffSequenceResetsAtReady() async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        harness.client.start()

        let expectedDelays: [TimeInterval] = [0.5, 1, 2, 4, 8, 15, 15]
        for delay in expectedDelays {
            let socketsBefore = harness.recorder.sockets.count
            let socket = try XCTUnwrap(harness.recorder.sockets.last)
            socket.fail(URLError(.notConnectedToInternet))
            let waiting = await harness.waitUntil { harness.client.state.phase == .waiting }
            XCTAssertTrue(waiting)
            await harness.clock.settle()

            let advanced = await harness.clock.advanceToNextSleep()
            XCTAssertEqual(advanced ?? -1, delay, accuracy: 0.000_1)
            let opened = await harness.waitUntil {
                harness.recorder.sockets.count == socketsBefore + 1
            }
            XCTAssertTrue(opened, "expected a new socket after \(delay)s")
            XCTAssertEqual(harness.client.state.phase, .connecting)
        }

        let liveSocket = try XCTUnwrap(harness.recorder.sockets.last)
        await harness.becomeLive(on: liveSocket)
        liveSocket.fail(URLError(.networkConnectionLost))
        let waitingAgain = await harness.waitUntil { harness.client.state.phase == .waiting }
        XCTAssertTrue(waitingAgain)
        await harness.clock.settle()
        let resetDelay = await harness.clock.advanceToNextSleep()
        XCTAssertEqual(resetDelay ?? -1, 0.5, accuracy: 0.000_1)
    }

    @MainActor
    func testReconnectIfNeededFromWaitingConnectsImmediatelyKeepingObserveValue() async throws {
        let cases: [(TerminalMode, String, String, String)] = [
            (.fit, "0", "45", "40"),
            (.peek, "1", "240", "120"),
        ]
        for (mode, observe, cols, rows) in cases {
            let harness = ClientHarness(mode: mode, phoneSize: TerminalSize(cols: 45, rows: 40))
            defer { harness.client.close() }
            harness.client.start()
            let first = try XCTUnwrap(harness.recorder.sockets.first)
            XCTAssertEqual(queryValue("observe", in: harness.recorder.requests[0]), observe)

            first.fail(URLError(.notConnectedToInternet))
            let waiting = await harness.waitUntil { harness.client.state.phase == .waiting }
            XCTAssertTrue(waiting)
            await harness.clock.settle()
            XCTAssertEqual(harness.recorder.sockets.count, 1)

            harness.client.reconnectIfNeeded()
            let reconnected = await harness.waitUntil {
                harness.recorder.sockets.count == 2
            }
            XCTAssertTrue(reconnected, "mode \(mode)")
            let request = harness.recorder.requests[1]
            XCTAssertEqual(queryValue("observe", in: request), observe)
            XCTAssertEqual(queryValue("cols", in: request), cols)
            XCTAssertEqual(queryValue("rows", in: request), rows)
            XCTAssertEqual(harness.client.state.phase, .connecting)
        }
    }

    @MainActor
    func testReconnectIfNeededWhileLiveProbesWithAndWithoutPong() async throws {
        let answered = ClientHarness()
        defer { answered.client.close() }
        let answeredSocket = try await answered.startLive()
        answered.client.reconnectIfNeeded()
        let probeSent = await answered.waitUntil {
            answered.textFrames(answeredSocket).contains(.ping)
        }
        XCTAssertTrue(probeSent)
        XCTAssertEqual(answered.recorder.sockets.count, 1)
        answeredSocket.deliverFrame(.pong)
        await answered.clock.settle()
        await answered.clock.advance(by: 1.5)
        XCTAssertEqual(answered.recorder.sockets.count, 1)
        XCTAssertEqual(answered.client.state.phase, .live)

        let silent = ClientHarness()
        defer { silent.client.close() }
        let silentSocket = try await silent.startLive()
        silent.client.reconnectIfNeeded()
        let silentProbe = await silent.waitUntil {
            silent.textFrames(silentSocket).contains(.ping)
        }
        XCTAssertTrue(silentProbe)
        XCTAssertEqual(silent.recorder.sockets.count, 1)
        await silent.clock.settle()
        await silent.clock.advance(by: 1.5)
        let reconnected = await silent.waitUntil {
            silent.recorder.sockets.count == 2
        }
        XCTAssertTrue(reconnected)
        XCTAssertTrue(silentSocket.closed)
    }

    @MainActor
    private func runFinalCase(
        expected: TerminalWebSocketClient.EndReason,
        reconnectIfNeededOpensSocket: Bool,
        drive: @MainActor (ClientHarness, FakeTerminalSocket) async -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        harness.client.start()
        let socket = try XCTUnwrap(harness.recorder.sockets.first)
        await drive(harness, socket)

        let ended = await harness.waitUntil {
            if case .ended = harness.client.state.phase {
                return true
            }
            return false
        }
        XCTAssertTrue(ended, file: file, line: line)
        XCTAssertEqual(harness.client.state.phase, .ended(expected), file: file, line: line)
        XCTAssertTrue(socket.closed, file: file, line: line)

        let socketsAfterEnd = harness.recorder.sockets.count
        await harness.clock.settle()
        await harness.clock.advance(by: 2)
        XCTAssertEqual(harness.recorder.sockets.count, socketsAfterEnd, file: file, line: line)

        harness.client.reconnectIfNeeded()
        let expectedCount = socketsAfterEnd + (reconnectIfNeededOpensSocket ? 1 : 0)
        let settled = await harness.waitUntil {
            harness.recorder.sockets.count == expectedCount
        }
        XCTAssertTrue(settled, file: file, line: line)
        XCTAssertEqual(harness.recorder.sockets.count, expectedCount, file: file, line: line)
    }

    @MainActor
    func testFinalClosedErrorAndRefusedCasesEndWithoutRetryExceptDetached() async throws {
        try await runFinalCase(expected: .exited, reconnectIfNeededOpensSocket: false) { harness, socket in
            await harness.becomeLive(on: socket)
            socket.deliverFrame(.closed(reason: .exited))
        }
        try await runFinalCase(expected: .detached, reconnectIfNeededOpensSocket: true) { harness, socket in
            await harness.becomeLive(on: socket)
            socket.deliverFrame(.closed(reason: .detached))
        }
        try await runFinalCase(
            expected: .refused(reason: "fixture reason"),
            reconnectIfNeededOpensSocket: false
        ) { harness, socket in
            await harness.becomeLive(on: socket)
            socket.deliverFrame(.error(code: "unknown_terminal", reason: "fixture reason"))
        }
        try await runFinalCase(expected: .unauthorized, reconnectIfNeededOpensSocket: false) { _, socket in
            socket.fail(TerminalSocketError.refused(status: 401))
        }
        try await runFinalCase(expected: .unauthorized, reconnectIfNeededOpensSocket: false) { _, socket in
            socket.fail(TerminalSocketError.refused(status: 403))
        }
    }

    @MainActor
    private func runWaitingCase(
        expectedReason: String?,
        drive: @MainActor (ClientHarness, FakeTerminalSocket) async -> Void,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws {
        let harness = ClientHarness()
        defer { harness.client.close() }
        harness.client.start()
        await harness.clock.settle()
        let socket = try XCTUnwrap(harness.recorder.sockets.first)
        await drive(harness, socket)

        let waiting = await harness.waitUntil {
            if case .waiting = harness.client.state.phase {
                return true
            }
            return false
        }
        XCTAssertTrue(waiting, file: file, line: line)
        XCTAssertEqual(harness.client.state.reason, expectedReason, file: file, line: line)
        XCTAssertEqual(harness.recorder.sockets.count, 1, file: file, line: line)
        XCTAssertTrue(socket.closed, file: file, line: line)
    }

    @MainActor
    func testRetryableFailuresEnterWaitingWithServerReason() async throws {
        try await runWaitingCase(expectedReason: nil) { harness, socket in
            await harness.becomeLive(on: socket)
            socket.deliverFrame(.closed(reason: .idle))
        }
        try await runWaitingCase(expectedReason: nil) { harness, socket in
            await harness.becomeLive(on: socket)
            socket.deliverFrame(.closed(reason: .engineLost))
        }
        try await runWaitingCase(expectedReason: "chat engine offline") { harness, socket in
            await harness.becomeLive(on: socket)
            socket.deliverFrame(
                .error(code: "chat_engine_offline", reason: "chat engine offline")
            )
        }
        try await runWaitingCase(expectedReason: nil) { _, socket in
            socket.fail(TerminalSocketError.refused(status: 502))
        }
        try await runWaitingCase(expectedReason: nil) { harness, _ in
            await harness.clock.advance(by: 20)
        }
        try await runWaitingCase(expectedReason: nil) { harness, socket in
            await harness.becomeLive(on: socket)
            await harness.clock.settle()
            await harness.clock.advance(by: 10)
            let ping = await harness.waitUntil {
                harness.textFrames(socket).contains(.ping)
            }
            XCTAssertTrue(ping)
            await harness.clock.advance(by: 10)
        }
    }

    @MainActor
    func testSuspendStopsTimersAndReconnectIfNeededResumes() async throws {
        // Waiting: the scheduled retry does not fire while suspended.
        let waitingHarness = ClientHarness()
        defer { waitingHarness.client.close() }
        waitingHarness.client.start()
        let failedSocket = try XCTUnwrap(waitingHarness.recorder.sockets.first)
        failedSocket.fail(URLError(.notConnectedToInternet))
        let waiting = await waitingHarness.waitUntil {
            waitingHarness.client.state.phase == .waiting
        }
        XCTAssertTrue(waiting)
        waitingHarness.client.suspend()
        await waitingHarness.clock.advance(by: 60)
        XCTAssertEqual(waitingHarness.recorder.sockets.count, 1)
        waitingHarness.client.reconnectIfNeeded()
        let resumed = await waitingHarness.waitUntil {
            waitingHarness.recorder.sockets.count == 2
        }
        XCTAssertTrue(resumed)

        // Live: timers stop while suspended; wake probes the kept socket.
        let liveHarness = ClientHarness()
        defer { liveHarness.client.close() }
        let liveSocket = try await liveHarness.startLive()
        await liveHarness.clock.settle()
        liveHarness.client.suspend()
        await liveHarness.clock.advance(by: 60)
        XCTAssertEqual(liveHarness.recorder.sockets.count, 1)
        XCTAssertFalse(liveHarness.textFrames(liveSocket).contains(.ping))
        liveHarness.client.reconnectIfNeeded()
        let wakePing = await liveHarness.waitUntil {
            liveHarness.textFrames(liveSocket).contains(.ping)
        }
        XCTAssertTrue(wakePing)
        XCTAssertEqual(liveHarness.recorder.sockets.count, 1)
        liveSocket.deliverFrame(.pong)
        await liveHarness.clock.settle()
        XCTAssertEqual(liveHarness.client.state.phase, .live)

        // Connecting: wake restarts the 20 s attempt limit for a kept connection.
        let connectingHarness = ClientHarness()
        defer { connectingHarness.client.close() }
        connectingHarness.client.start()
        await connectingHarness.clock.settle()
        await connectingHarness.clock.advance(by: 2)
        connectingHarness.client.suspend()
        await connectingHarness.clock.advance(by: 2)
        connectingHarness.client.reconnectIfNeeded()
        await connectingHarness.clock.settle()
        await connectingHarness.clock.advance(by: 16)
        XCTAssertEqual(connectingHarness.client.state.phase, .connecting)
        await connectingHarness.clock.advance(by: 4)
        let timedOut = await connectingHarness.waitUntil {
            connectingHarness.client.state.phase == .waiting
        }
        XCTAssertTrue(timedOut)
    }

    @MainActor
    func testPeekRequestsBoundedSizePerTargetAndIgnoresPhoneSizeChanges() async throws {
        let cases: [(target: TerminalTarget, cols: String, rows: String)] = [
            (.external(name: "work", source: .herdr), "160", "50"),
            (.conductor(id: "a1b2c3d4"), "240", "120"),
            (.external(name: "work", source: .tmux), "240", "120"),
        ]
        for testCase in cases {
            let harness = ClientHarness(
                target: testCase.target,
                mode: .peek,
                phoneSize: TerminalSize(cols: 45, rows: 40)
            )
            defer { harness.client.close() }
            harness.client.start()
            let socket = try XCTUnwrap(harness.recorder.sockets.first)
            let request = harness.recorder.requests[0]
            XCTAssertEqual(queryValue("cols", in: request), testCase.cols, "target \(testCase.target)")
            XCTAssertEqual(queryValue("rows", in: request), testCase.rows, "target \(testCase.target)")
            XCTAssertEqual(queryValue("observe", in: request), "1", "target \(testCase.target)")

            await harness.becomeLive(on: socket)
            harness.client.updatePhoneSize(cols: 60, rows: 50)
            await harness.clock.settle()
            XCTAssertTrue(socket.sent.isEmpty, "target \(testCase.target)")
        }
    }

    @MainActor
    func testSwitchPeekToFitSendsModeThenClaimAndLaterLossReconnectsFit() async throws {
        let harness = ClientHarness(
            mode: .peek,
            phoneSize: TerminalSize(cols: 45, rows: 40)
        )
        defer { harness.client.close() }
        harness.client.start()
        let socket = try XCTUnwrap(harness.recorder.sockets.first)
        await harness.becomeLive(on: socket)

        harness.client.setMode(.fit)
        let sent = await harness.waitUntil {
            harness.textFrames(socket).count == 2
        }
        XCTAssertTrue(sent)
        XCTAssertEqual(
            harness.textFrames(socket),
            [.mode(observe: false), .claim(cols: 45, rows: 40)]
        )
        XCTAssertEqual(harness.recorder.sockets.count, 1)
        XCTAssertFalse(socket.closed)
        XCTAssertEqual(harness.client.state.mode, .fit)
        XCTAssertEqual(harness.client.state.phase, .live)

        socket.fail(URLError(.networkConnectionLost))
        let waiting = await harness.waitUntil { harness.client.state.phase == .waiting }
        XCTAssertTrue(waiting)
        await harness.clock.settle()
        let delay = await harness.clock.advanceToNextSleep()
        XCTAssertEqual(delay ?? -1, 0.5, accuracy: 0.000_1)
        let reconnected = await harness.waitUntil {
            harness.recorder.sockets.count == 2
        }
        XCTAssertTrue(reconnected)
        let request = harness.recorder.requests[1]
        XCTAssertEqual(queryValue("observe", in: request), "0")
        XCTAssertEqual(queryValue("cols", in: request), "45")
        XCTAssertEqual(queryValue("rows", in: request), "40")
    }

    @MainActor
    func testSwitchFitToPeekSendsModeBeforeClosingAndReconnectsObserve() async throws {
        let harness = ClientHarness(
            mode: .fit,
            phoneSize: TerminalSize(cols: 45, rows: 40)
        )
        defer { harness.client.close() }
        harness.client.start()
        let oldSocket = try XCTUnwrap(harness.recorder.sockets.first)
        await harness.becomeLive(on: oldSocket)

        harness.client.setMode(.peek)
        let reconnected = await harness.waitUntil {
            harness.recorder.sockets.count == 2
        }
        XCTAssertTrue(reconnected)
        XCTAssertTrue(oldSocket.closed)
        XCTAssertEqual(harness.textFrames(oldSocket), [.mode(observe: true)])
        XCTAssertEqual(oldSocket.events, ["send", "close"])

        let request = harness.recorder.requests[1]
        XCTAssertEqual(queryValue("observe", in: request), "1")
        XCTAssertEqual(queryValue("cols", in: request), "240")
        XCTAssertEqual(queryValue("rows", in: request), "120")
        XCTAssertEqual(harness.client.state.mode, .peek)
        XCTAssertEqual(harness.client.state.phase, .connecting)
    }

    @MainActor
    func testFitPhoneSizeChangeSendsResizeAndReadyPaneMismatchSendsClaim() async throws {
        let resizing = ClientHarness(
            mode: .fit,
            phoneSize: TerminalSize(cols: 45, rows: 40)
        )
        defer { resizing.client.close() }
        resizing.client.start()
        let resizeSocket = try XCTUnwrap(resizing.recorder.sockets.first)
        await resizing.becomeLive(on: resizeSocket)

        resizing.client.updatePhoneSize(cols: 60, rows: 50)
        let resizeSent = await resizing.waitUntil {
            resizing.textFrames(resizeSocket) == [.resize(cols: 60, rows: 50)]
        }
        XCTAssertTrue(resizeSent)
        resizing.client.updatePhoneSize(cols: 60, rows: 50)
        await resizing.clock.settle()
        XCTAssertEqual(resizing.textFrames(resizeSocket).count, 1)

        let claiming = ClientHarness(
            mode: .fit,
            phoneSize: TerminalSize(cols: 45, rows: 40)
        )
        defer { claiming.client.close() }
        claiming.client.start()
        let claimSocket = try XCTUnwrap(claiming.recorder.sockets.first)
        claimSocket.deliverFrame(.meta(session: "fixture", cols: 45, rows: 40))
        claimSocket.deliverFrame(.ready(cols: 80, rows: 24))
        let live = await claiming.waitUntil { claiming.client.state.phase == .live }
        XCTAssertTrue(live)
        let claimed = await claiming.waitUntil {
            claiming.textFrames(claimSocket) == [.claim(cols: 45, rows: 40)]
        }
        XCTAssertTrue(claimed)
    }
}
