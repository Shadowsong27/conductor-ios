import SwiftUI
import ConductorCore

/// A message waiting in the queue tray above the composer, with Edit and Remove.
@MainActor
struct QueuedMessageCard: View {
    let message: CodingQueuedMessage
    let isBusy: Bool
    /// False while the chat has no session id yet, so Edit cannot act on the server.
    var canEdit: Bool = true
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text("QUEUED")
                    .chatFont(.badge, weight: .semibold, mono: true)
                    .foregroundStyle(Theme.needsYou)
                Text(message.text)
                    .chatFont(.control)
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: onEdit) {
                Text("Edit")
                    .chatFont(.meta, weight: .semibold)
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                            .fill(Theme.background)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .disabled(isBusy || !canEdit)
            .accessibilityLabel("Edit queued message")
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isBusy)
            .accessibilityLabel("Remove queued message")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.card)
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
