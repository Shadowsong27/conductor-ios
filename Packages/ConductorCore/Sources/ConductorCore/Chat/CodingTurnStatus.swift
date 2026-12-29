import Foundation

public enum CodingTurnStatus {
    public static func label(for live: LiveTurn?) -> String {
        guard let live, let last = live.parts.last else {
            return "Working…"
        }
        switch last {
        case .tool(let tool) where !tool.isFinished:
            return "Running \(tool.name)…"
        case .text(_):
            return "Writing…"
        default:
            return "Working…"
        }
    }

    public static func elapsedText(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        let total = Int(clamped)
        if total < 60 {
            return "\(total)s"
        }
        if total < 3600 {
            let minutes = total / 60
            let remainder = total % 60
            return "\(minutes)m \(String(format: "%02d", remainder))s"
        }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        return "\(hours)h \(String(format: "%02d", minutes))m"
    }
}
