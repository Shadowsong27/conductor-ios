import SwiftUI
import ConductorCore

@MainActor
struct CodingStatusRow: View {
    let live: LiveTurn?
    let startedAt: Date?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "circle.fill")
                .font(.system(size: 8))
                .foregroundStyle(Theme.primary)
                .symbolEffect(.pulse)
                .accessibilityLabel("Running")
            Text(CodingTurnStatus.label(for: live))
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if let startedAt {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(CodingTurnStatus.elapsedText(context.date.timeIntervalSince(startedAt)))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }
}
