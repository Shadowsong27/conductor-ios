import Foundation

/// Formats an elapsed interval as a short age: seconds, minutes, hours or days.
///
/// Rules: `s` under 60, `m` under 3600, `h` under 86400, else `d`.
/// Negative intervals clamp to 0.
public enum AgeFormatter {
    public static func text(for interval: TimeInterval) -> String {
        let seconds = clampedSeconds(interval)
        if seconds < 60 {
            return "\(seconds)s"
        }
        if seconds < 3_600 {
            return "\(seconds / 60)m"
        }
        if seconds < 86_400 {
            return "\(seconds / 3_600)h"
        }
        return "\(seconds / 86_400)d"
    }

    public static func text(from date: Date, now: Date) -> String {
        text(for: now.timeIntervalSince(date))
    }

    private static func clampedSeconds(_ interval: TimeInterval) -> Int {
        if interval.isNaN || interval <= 0 {
            return 0
        }
        if !interval.isFinite || interval >= Double(Int.max) {
            return Int.max
        }
        return Int(interval)
    }
}
