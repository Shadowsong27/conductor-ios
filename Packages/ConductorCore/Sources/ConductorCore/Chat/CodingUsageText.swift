import Foundation

/// Formats coding-chat usage into the short strings the Context sheet and ring show.
public enum CodingUsageText {
    public static func tokens(_ n: Int) -> String {
        if n < 1_000 {
            return String(n)
        }
        if n < 10_000 {
            return oneDecimal(Double(n) / 1_000) + "k"
        }
        if n < 1_000_000 {
            return String(Int((Double(n) / 1_000).rounded())) + "k"
        }
        return oneDecimal(Double(n) / 1_000_000) + "M"
    }

    public static func contextLine(_ usage: CodingChatUsage) -> String? {
        guard let percent = usage.contextPercent,
              let contextTokens = usage.contextTokens,
              let contextWindow = usage.contextWindow
        else {
            return nil
        }
        return "\(percent)% · \(tokens(contextTokens)) / \(tokens(contextWindow))"
    }

    public static func detailLine(_ usage: CodingChatUsage?, turns: Int) -> String {
        var parts: [String] = []
        if let hit = usage?.cacheHitPercent {
            parts.append("Cache hit \(hit)%")
        }
        parts.append("\(turns) turn\(turns == 1 ? "" : "s")")
        if let cost = usage?.costUSD {
            parts.append("$" + String(format: "%.2f", locale: posixLocale(), cost))
        }
        return parts.joined(separator: " · ")
    }

    private static func oneDecimal(_ value: Double) -> String {
        let text = String(format: "%.1f", locale: posixLocale(), value)
        if text.hasSuffix(".0") {
            return String(text.dropLast(2))
        }
        return text
    }

    private static func posixLocale() -> Locale {
        Locale(identifier: "en_US_POSIX")
    }
}
