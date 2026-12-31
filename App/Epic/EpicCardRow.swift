import SwiftUI
import ConductorCore

/// The epic card shared by the Conductor tab and a project's epic list.
struct EpicCardRow: View {
    let key: String?
    let title: String
    let mode: EpicMode?
    let secondLine: String
    let keyColor: Color
    let dotColor: Color?
    let showsChevron: Bool
    /// The amber count that replaces the chevron on a Conductor row (board `.inline-warn-badge`).
    var badgeText: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                }
                if let key, !key.isEmpty {
                    Text(key)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(keyColor)
                        .lineLimit(1)
                }
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if let mode {
                    SourceBadge.epicMode(mode)
                }
                if let badgeText {
                    InlineCountBadge(text: badgeText)
                } else if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
            Text(secondLine)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(
                    badgeText == nil ? Theme.border : Theme.needsYou.opacity(0.42),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
    }
}
