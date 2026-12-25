import XCTest
import ConductorCore

private final class FakePollClock: PollClock, @unchecked Sendable {
    private struct Sleeper {
        let id: Int
        let deadline: Date
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var current: Date
    private var nextID = 0
    private var sleepers: [Sleeper] = []

    init(start: Date = Date(timeIntervalSince1970: 0)) {
        self.current = start
    }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    var pendingSleeps: Int {
        lock.lock()
        defer { lock.unlock() }
        return sleepers.count
    }

    func sleep(seconds: TimeInterval) async throws {
        let id: Int = {
            lock.lock()
            defer { lock.unlock() }
            let value = nextID
            nextID += 1
            return value
        }()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let deadline = current.addingTimeInterval(seconds)
                sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                lock.unlock()
            }
        } onCancel: {
            cancel(id: id)
        }
    }

    func advance(by seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        let now = current
        let ready = sleepers.filter { $0.deadline <= now }
        sleepers.removeAll { $0.deadline <= now }
        lock.unlock()
        for sleeper in ready {
            sleeper.continuation.resume()
        }
    }

    private func cancel(id: Int) {
        lock.lock()
        guard let index = sleepers.firstIndex(where: { $0.id == id }) else {
            lock.unlock()
            return
        }
        let sleeper = sleepers.remove(at: index)
        lock.unlock()
        sleeper.continuation.resume(throwing: CancellationError())
    }
}

@MainActor
private final class RunGate {
    private(set) var started = 0
    private(set) var active = 0
    private(set) var maxActive = 0
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func run() async {
        started += 1
        active += 1
        if active > maxActive {
            maxActive = active
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            continuations.append(continuation)
        }
        active -= 1
    }

    func releaseNext() {
        guard !continuations.isEmpty else {
            return
        }
        continuations.removeFirst().resume()
    }
}

final class ForegroundPollerTests: XCTestCase {
    @MainActor
    private func waitUntil(
        timeout: Int = 2000,
        _ condition: @MainActor () -> Bool
    ) async {
        for _ in 0..<timeout {
            if condition() {
                return
            }
            await Task.yield()
        }
        XCTFail("condition not met before timeout")
    }

    @MainActor
    private func settle(_ turns: Int = 30) async {
        for _ in 0..<turns {
            await Task.yield()
        }
    }

    @MainActor
    func testPollsImmediatelyThenEveryIntervalAndDoublesInLowPower() async {
        let clock = FakePollClock()
        var runs = 0
        let poller = ForegroundPoller(
            clock: clock,
            interval: { 30 },
            isLowPower: { false },
            action: { runs += 1 }
        )
        poller.setVisible(true)
        poller.setActive(true)
        await waitUntil { runs == 1 }
        await waitUntil { clock.pendingSleeps == 1 }

        clock.advance(by: 30)
        await waitUntil { runs == 2 }
        await waitUntil { clock.pendingSleeps == 1 }

        clock.advance(by: 30)
        await waitUntil { runs == 3 }
        poller.setActive(false)

        let lowPowerClock = FakePollClock()
        var lowPowerRuns = 0
        let lowPowerPoller = ForegroundPoller(
            clock: lowPowerClock,
            interval: { 30 },
            isLowPower: { true },
            action: { lowPowerRuns += 1 }
        )
        lowPowerPoller.setVisible(true)
        lowPowerPoller.setActive(true)
        await waitUntil { lowPowerRuns == 1 }
        await waitUntil { lowPowerClock.pendingSleeps == 1 }

        lowPowerClock.advance(by: 30)
        await settle()
        XCTAssertEqual(lowPowerRuns, 1)
        XCTAssertEqual(lowPowerClock.pendingSleeps, 1)

        lowPowerClock.advance(by: 30)
        await waitUntil { lowPowerRuns == 2 }
        await waitUntil { lowPowerClock.pendingSleeps == 1 }

        lowPowerClock.advance(by: 60)
        await waitUntil { lowPowerRuns == 3 }
        lowPowerPoller.setActive(false)
    }

    @MainActor
    func testStopsPollingWhenInactiveOrInvisibleAndRespectsOffInterval() async {
        let activeClock = FakePollClock()
        var activeRuns = 0
        let activePoller = ForegroundPoller(
            clock: activeClock,
            interval: { 30 },
            action: { activeRuns += 1 }
        )
        activePoller.setVisible(true)
        activePoller.setActive(true)
        await waitUntil { activeRuns == 1 }
        await waitUntil { activeClock.pendingSleeps == 1 }

        activePoller.setActive(false)
        await waitUntil { activeClock.pendingSleeps == 0 }
        activeClock.advance(by: 120)
        await settle()
        XCTAssertEqual(activeRuns, 1)

        let visibleClock = FakePollClock()
        var visibleRuns = 0
        let visiblePoller = ForegroundPoller(
            clock: visibleClock,
            interval: { 30 },
            action: { visibleRuns += 1 }
        )
        visiblePoller.setVisible(true)
        visiblePoller.setActive(true)
        await waitUntil { visibleRuns == 1 }
        await waitUntil { visibleClock.pendingSleeps == 1 }

        visiblePoller.setVisible(false)
        await waitUntil { visibleClock.pendingSleeps == 0 }
        visibleClock.advance(by: 120)
        await settle()
        XCTAssertEqual(visibleRuns, 1)

        let offClock = FakePollClock()
        var offRuns = 0
        let offPoller = ForegroundPoller(
            clock: offClock,
            interval: { 0 },
            action: { offRuns += 1 }
        )
        offPoller.setVisible(true)
        offPoller.setActive(true)
        await waitUntil { offRuns == 1 }
        offClock.advance(by: 120)
        await settle()
        XCTAssertEqual(offRuns, 1)
        XCTAssertEqual(offClock.pendingSleeps, 0)
    }

    @MainActor
    func testWakeRefreshRunsImmediatelyOnlyAfterWakeGap() async {
        let clock = FakePollClock()
        var runs = 0
        let poller = ForegroundPoller(
            clock: clock,
            interval: { 30 },
            action: { runs += 1 }
        )
        poller.setVisible(true)
        poller.setActive(true)
        await waitUntil { runs == 1 }
        await waitUntil { clock.pendingSleeps == 1 }

        poller.setActive(false)
        await waitUntil { clock.pendingSleeps == 0 }
        clock.advance(by: 10)
        poller.setActive(true)
        await waitUntil { runs == 2 }
        await waitUntil { clock.pendingSleeps == 1 }
        await settle()
        XCTAssertEqual(runs, 2)

        poller.setActive(false)
        await waitUntil { clock.pendingSleeps == 0 }
        clock.advance(by: 1)
        poller.setActive(true)
        await settle()
        XCTAssertEqual(runs, 2)
        await waitUntil { clock.pendingSleeps == 1 }

        clock.advance(by: 30)
        await waitUntil { runs == 3 }
        poller.setActive(false)
    }

    @MainActor
    func testNeverRunsTwoActionsAtOnceAndStartsNextAfterFinish() async {
        let clock = FakePollClock()
        let gate = RunGate()
        let poller = ForegroundPoller(
            clock: clock,
            interval: { 30 },
            action: { await gate.run() }
        )
        poller.setVisible(true)
        poller.setActive(true)
        await waitUntil { gate.started == 1 }
        await waitUntil { clock.pendingSleeps == 1 }
        XCTAssertEqual(gate.active, 1)
        XCTAssertEqual(gate.maxActive, 1)

        clock.advance(by: 30)
        await settle()
        XCTAssertEqual(gate.started, 1)
        XCTAssertEqual(gate.maxActive, 1)

        gate.releaseNext()
        await waitUntil { gate.started == 2 }
        XCTAssertEqual(gate.maxActive, 1)

        poller.setActive(false)
        clock.advance(by: 10)
        poller.setActive(true)
        await settle()
        XCTAssertEqual(gate.started, 2)
        XCTAssertEqual(gate.maxActive, 1)

        gate.releaseNext()
        await waitUntil { gate.started == 3 }
        XCTAssertEqual(gate.maxActive, 1)

        gate.releaseNext()
        await waitUntil { gate.active == 0 }
        poller.setActive(false)
    }
}
