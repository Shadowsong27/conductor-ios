import Foundation

/// Ticket keys inside Epic Chat prose become links with the `conductor-ticket` scheme, so the
/// app can open the Ticket Quick-View (HARN-5397 D10; Web `KEY_PATTERN`).
public enum TicketKeyLinks {
    public static let scheme = "conductor-ticket"

    /// Rewrites each bare ticket key as `[KEY](conductor-ticket://KEY)`. Inline code, existing
    /// markdown links and bare http(s) URLs are left as they are, byte for byte.
    public static func linkify(_ markdown: String) -> String {
        guard let protectedRegex = try? NSRegularExpression(
            pattern: "`[^`]*`|\\[[^\\]]*\\]\\([^)]*\\)|https?://\\S+"
        ), let keyRegex = try? NSRegularExpression(pattern: keyPattern) else {
            return markdown
        }
        let source = markdown as NSString
        var result = ""
        var cursor = 0
        for match in protectedRegex.matches(in: markdown, range: NSRange(location: 0, length: source.length)) {
            let gap = NSRange(location: cursor, length: match.range.location - cursor)
            result += linkKeys(in: source.substring(with: gap), regex: keyRegex)
            result += source.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        let tail = NSRange(location: cursor, length: source.length - cursor)
        result += linkKeys(in: source.substring(with: tail), regex: keyRegex)
        return result
    }

    /// The ticket key a `conductor-ticket://KEY` link names, or nil for any other link.
    public static func key(from url: URL) -> String? {
        guard url.scheme?.lowercased() == scheme,
              let host = url.host,
              isKey(host)
        else {
            return nil
        }
        return host
    }

    private static let keyPattern = "\\b[A-Z][A-Z0-9]*-\\d+\\b"

    private static func linkKeys(in text: String, regex: NSRegularExpression) -> String {
        let source = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let key = source.substring(with: match.range)
            result += "[\(key)](\(scheme)://\(key))"
            cursor = match.range.location + match.range.length
        }
        result += source.substring(with: NSRange(location: cursor, length: source.length - cursor))
        return result
    }

    /// Same shape as `keyPattern`, matched against a whole string.
    private static func isKey(_ text: String) -> Bool {
        guard let dash = text.lastIndex(of: "-") else {
            return false
        }
        let prefix = text[..<dash]
        let digits = text[text.index(after: dash)...]
        let upper = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let digit = Set("0123456789")
        guard let first = prefix.first, upper.contains(first),
              prefix.allSatisfy({ upper.contains($0) || digit.contains($0) }),
              !digits.isEmpty,
              digits.allSatisfy({ digit.contains($0) })
        else {
            return false
        }
        return true
    }
}
