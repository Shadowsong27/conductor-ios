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
        case .tmux:
            return Theme.success
        case .live:
            return Theme.needsYou
        }
    }

    private var background: Color {
        switch style {
        case .neutral:
            return Theme.accent
        case .herdr, .primary:
            return Theme.herdrBadgeBackground
        case .tmux:
            return Theme.tmuxBadgeBackground
        case .live:
            return Theme.liveBadgeBackground
        }
    }

    private var border: Color {
        switch style {
        case .neutral:
            return Theme.border
        case .herdr, .primary:
            return Theme.herdrBadgeBorder
        case .tmux:
            return Theme.tmuxBadgeBorder
        case .live:
            return Theme.liveBadgeBorder
        }
    }
}
