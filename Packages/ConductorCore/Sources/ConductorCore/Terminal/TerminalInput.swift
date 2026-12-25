import Foundation

public enum TerminalKey: Sendable, Hashable, CaseIterable {
    case escape
    case tab
    case controlC
    case controlL
    case up
    case down
    case enter
}

public enum TerminalInput {
    public static let submitReturn = Data([0x0D])

    private static let escapeByte: UInt8 = 0x1B

    public static func bytes(
        for key: TerminalKey,
        applicationCursor: Bool = false
    ) -> Data {
        switch key {
        case .escape:
            return Data([0x1B])
        case .tab:
            return Data([0x09])
        case .controlC:
            return Data([0x03])
        case .controlL:
            return Data([0x0C])
        case .up:
            return Data(
                applicationCursor
                    ? [0x1B, 0x4F, 0x41]
                    : [0x1B, 0x5B, 0x41]
            )
        case .down:
            return Data(
                applicationCursor
                    ? [0x1B, 0x4F, 0x42]
                    : [0x1B, 0x5B, 0x42]
            )
        case .enter:
            return submitReturn
        }
    }

    public static func cleanedComposerText(_ text: String) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\r")
            .replacingOccurrences(of: "\n", with: "\r")
        let scalars = normalized.unicodeScalars.filter { scalar in
            scalar.value != UInt32(escapeByte)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    public static func composerItems(
        for text: String,
        bracketedPaste: Bool
    ) -> [Data] {
        let cleaned = cleanedComposerText(text)
        guard !cleaned.isEmpty else {
            return []
        }
        var body = Data(cleaned.utf8)
        if bracketedPaste {
            var wrapped = Data([escapeByte, 0x5B]) // ESC [
            wrapped.append(Data("200~".utf8))
            wrapped.append(body)
            wrapped.append(Data([escapeByte, 0x5B]))
            wrapped.append(Data("201~".utf8))
            body = wrapped
        }
        return [body, submitReturn]
    }
}
