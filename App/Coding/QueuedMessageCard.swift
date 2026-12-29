import SwiftUI
import ConductorCore

@MainActor
struct QueuedMessageCard: View {
    let message: CodingQueuedMessage
    let isRemoving: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("QUEUED")
                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                .foregroundStyle(Theme.needsYou)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.needsYou.opacity(0.14))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Theme.needsYou.opacity(0.30), lineWidth: 1)
                )
                .padding(.top, 1)
            Text(message.text)
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(width: 24, height: 24)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isRemoving)
            .accessibilityLabel("Remove queued message")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card.opacity(0.75))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    Theme.border,
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        )
    }
}
