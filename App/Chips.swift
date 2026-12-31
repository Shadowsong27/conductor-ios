import SwiftUI
import ConductorCore

/// A compact filter pill used on Terminals and in the Existing-session picker.
struct FilterPill: View {
    let title: String
    var count: Int? = nil
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? Theme.primary : Theme.mutedForeground)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(isActive ? Theme.primary : Theme.mutedForeground)
                        .opacity(0.85)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                Capsule()
                    .fill(isActive ? Theme.pillActiveBackground : Theme.card)
            )
            .overlay(
                Capsule()
                    .strokeBorder(isActive ? Theme.pillActiveBorder : Theme.border, lineWidth: 1)
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// A small monospaced badge: harness, source, live state or status.
struct SourceBadge: View {
    enum Style {
        case neutral
        case herdr
        case tmux
        case live
        case primary
        case success
        case warning
    }

    let text: String
    let style: Style

    init(text: String, style: Style = .neutral) {
        self.text = text
        self.style = style
    }

    init(source: ExternalTerminalSource) {
        switch source {
        case .herdr:
            self.init(text: "herdr", style: .herdr)
        case .tmux:
            self.init(text: "tmux", style: .tmux)
        case .unknown(let raw):
            self.init(text: raw, style: .neutral)
        }
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(background))
            .overlay(Capsule().strokeBorder(border, lineWidth: 1))
            .fixedSize()
    }

    private var foreground: Color {
        switch style {
        case .neutral:
            return Theme.mutedForeground
        case .herdr, .primary:
            return Theme.primary
        case .tmux, .success:
            return Theme.success
        case .live, .warning:
            return Theme.needsYou
        }
    }

    private var background: Color {
        switch style {
        case .neutral:
            return Theme.accent
        case .herdr, .primary:
            return Theme.herdrBadgeBackground
        case .tmux, .success:
            return Theme.tmuxBadgeBackground
        case .live, .warning:
            return Theme.liveBadgeBackground
        }
    }

    private var border: Color {
        switch style {
        case .neutral:
            return Theme.border
        case .herdr, .primary:
            return Theme.herdrBadgeBorder
        case .tmux, .success:
            return Theme.tmuxBadgeBorder
        case .live, .warning:
            return Theme.liveBadgeBorder
        }
    }
}

extension SourceBadge {
    /// The epic mode pill, shared by the Conductor tab rows and project epic rows.
    static func epicMode(_ mode: EpicMode) -> SourceBadge {
        switch mode {
        case .autopilot:
            return SourceBadge(text: "autopilot", style: .primary)
        case .standard:
            return SourceBadge(text: "standard", style: .success)
        case .paused:
            return SourceBadge(text: "paused", style: .neutral)
        }
    }
}

/// An 11 pt uppercase section header with an optional trailing count.
struct SectionHeaderLabel: View {
    let title: String
    var count: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .kerning(0.4)
                .textCase(.uppercase)
                .foregroundStyle(Theme.mutedForeground)
            Spacer(minLength: 8)
            if let count {
                Text(count)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
    }
}

/// A compact 28 or 36 pt button in the board's plain or primary style.
struct CompactButton: View {
    enum Height {
        case small
        case large

        var value: CGFloat {
            self == .small ? 28 : 36
        }
    }

    enum Style {
        case plain
        case primary
    }

    let title: String
    let height: Height
    let style: Style
    let expands: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(
        title: String,
        height: Height = .small,
        style: Style = .plain,
        expands: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.height = height
        self.style = style
        self.expands = expands
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(
                    style == .primary ? Theme.primaryForeground : Theme.foreground
                )
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(maxWidth: expands ? CGFloat.infinity : nil)
                .frame(height: height.value)
                .background(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .fill(style == .primary ? Theme.primary : Theme.background)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(
                            style == .primary ? Color.clear : Theme.border,
                            lineWidth: 1
                        )
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
    }
}

/// The amber count on the Epic Chat Inbox button (board `.corner-badge.on-sidebar`).
/// The parent places it at the top-right corner; it is never drawn for an empty count.
struct CornerCountBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(Theme.background)
            .lineLimit(1)
            .padding(.horizontal, 4)
            .frame(minWidth: 17, minHeight: 17)
            .background(Capsule().fill(Theme.needsYou))
            .overlay(Capsule().strokeBorder(Theme.sidebar, lineWidth: 2))
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// The level tag of a Quick-View header: "DESK" in the amber tone, or a neutral tag for a ticket.
struct QuickViewLevelPill: View {
    enum Tone {
        case neutral
        case desk
    }

    let text: String
    var tone: Tone = .neutral

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .kerning(0.4)
            .foregroundStyle(tone == .desk ? Theme.needsYou : Theme.mutedForeground)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(tone == .desk ? Theme.needsYou.opacity(0.14) : Theme.background)
            )
            .overlay(
                Capsule().strokeBorder(
                    tone == .desk ? Theme.needsYou.opacity(0.38) : Theme.border,
                    lineWidth: 1
                )
            )
            .fixedSize()
    }
}

/// The kind of a Desk row: "Decision" or "Approval" in the amber tone, "Your hands" in primary.
struct DeskKindPill: View {
    let text: String
    let isHands: Bool

    var body: some View {
        let tint = isHands ? Theme.primary : Theme.needsYou
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(0.15)))
            .fixedSize()
    }
}
