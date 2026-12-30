import ConductorCore

extension CodingHarness {
    var displayName: String {
        switch self {
        case .claude:
            return "Claude Code"
        case .agy:
            return "Antigravity"
        case .codex:
            return "Codex"
        case .unknown(let raw):
            return raw
        }
    }

    /// The short harness name shown in the Epic Chat Model trigger, such as "Claude · Opus 4.6".
    var shortName: String {
        switch self {
        case .claude:
            return "Claude"
        case .agy, .codex, .unknown:
            return displayName
        }
    }
}
