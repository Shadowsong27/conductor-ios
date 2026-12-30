import Foundation

public enum CodingTurnStatus {
    public static func label(for live: LiveTurn?) -> String {
        guard let live else {
            return "Working"
        }
        let toolCount = live.parts.reduce(into: 0) { total, part in
            if case .tool = part {
                total += 1
            }
        }
        guard toolCount > 0 else {
            return "Working"
        }
        return "Working · \(toolCount) tool \(toolCount == 1 ? "call" : "calls")"
    }

    public static func elapsedText(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let total = Int(clamped)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let remainder = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%d:%02d", minutes, remainder)
    }
}
