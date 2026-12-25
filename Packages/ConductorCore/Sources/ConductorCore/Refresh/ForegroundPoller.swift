import Foundation

public protocol PollClock: Sendable {
    func now() -> Date
    func sleep(seconds: TimeInterval) async throws
}

public struct SystemPollClock: PollClock {
    public init() {}

    public func now() -> Date {
        Date()
    }

    public func sleep(seconds: TimeInterval) async throws {
        let nanoseconds = UInt64(max(0, seconds) * 1_000_000_000)
        try await Task<Never, Never>.sleep(nanoseconds: nanoseconds)
    }
}

/// Polls while a view is visible and the app is active.
///
/// The poller runs one action at a time, wakes on becoming active-and-visible
/// (unless the last run started under `wakeGap` ago), doubles the interval in
/// Low Power Mode and stops sleeping when inactive or invisible (design D6).
@MainActor
public final class ForegroundPoller {
    private let action: @MainActor () async -> Void
    private let interval: @MainActor () -> TimeInterval
    private let isLowPower: @MainActor () -> Bool
    private let clock: any PollClock
    private let wakeGap: TimeInterval

    private var active = false
    private var visible = false
    private var actionInFlight = false
    private var pendingRun = false
    private var sleepTask: Task<Void, Never>?
    private var actionTask: Task<Void, Never>?
    private var lastRunStartedAt: Date?

    public init(
        clock: any PollClock = SystemPollClock(),
        interval: @escaping @MainActor () -> TimeInterval,
        isLowPower: @escaping @MainActor () -> Bool = { false },
        wakeGap: TimeInterval = 2,
        action: @escaping @MainActor () async -> Void
    ) {
        self.clock = clock
        self.interval = interval
        self.isLowPower = isLowPower
        self.wakeGap = wakeGap
        self.action = action
    }

    public func setActive(_ value: Bool) {
        guard active != value else {
            return
        }
        let wasEligible = eligible
        active = value
        handleEligibilityChange(wasEligible: wasEligible)
    }

    public func setVisible(_ value: Bool) {
        guard visible != value else {
            return
        }
        let wasEligible = eligible
        visible = value
        handleEligibilityChange(wasEligible: wasEligible)
    }

    private var eligible: Bool {
        active && visible
    }

    private func effectiveInterval() -> TimeInterval {
        let base = interval()
        guard base > 0 else {
            return 0
        }
        return isLowPower() ? base * 2 : base
    }

    private func wakeGapElapsed() -> Bool {
        guard let lastRunStartedAt else {
            return true
        }
        return clock.now().timeIntervalSince(lastRunStartedAt) >= wakeGap
    }

    private func handleEligibilityChange(wasEligible: Bool) {
        let isEligible = eligible
        if !isEligible {
            cancelSleep()
            pendingRun = false
            return
        }
        guard !wasEligible else {
            return
        }
        cancelSleep()
        pendingRun = false
        let interval = effectiveInterval()
        if wakeGapElapsed() {
            startAction(scheduleNext: interval > 0)
        } else if interval > 0 {
            scheduleSleep(interval)
        }
    }

    private func startAction(scheduleNext: Bool) {
        guard eligible else {
            return
        }
        guard !actionInFlight else {
            if scheduleNext {
                pendingRun = true
            }
            return
        }
        pendingRun = false
        cancelSleep()
        actionInFlight = true
        lastRunStartedAt = clock.now()
        let action = self.action
        actionTask = Task { @MainActor [weak self] in
            await action()
            guard let self else {
                return
            }
            self.actionTask = nil
            self.actionInFlight = false
            self.actionDidFinish()
        }
        if scheduleNext {
            scheduleSleep(effectiveInterval())
        }
    }

    private func actionDidFinish() {
        guard eligible else {
            pendingRun = false
            return
        }
        if pendingRun, effectiveInterval() > 0 {
            startAction(scheduleNext: true)
        }
    }

    private func scheduleSleep(_ delay: TimeInterval) {
        guard delay > 0, sleepTask == nil else {
            return
        }
        let clock = self.clock
        sleepTask = Task { @MainActor [weak self] in
            do {
                try await clock.sleep(seconds: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else {
                return
            }
            guard let self else {
                return
            }
            self.sleepTask = nil
            self.sleepDidFinish()
        }
    }

    private func sleepDidFinish() {
        guard eligible else {
            return
        }
        guard effectiveInterval() > 0 else {
            return
        }
        if actionInFlight {
            pendingRun = true
        } else {
            startAction(scheduleNext: true)
        }
    }

    private func cancelSleep() {
        sleepTask?.cancel()
        sleepTask = nil
    }
}
