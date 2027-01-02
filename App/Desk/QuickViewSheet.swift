import SwiftUI
import ConductorCore

/// The Epic Chat Quick-View sheet. It draws the top entry of the stack and closes when the
/// stack is empty (HARN-5397 D3).
struct QuickViewSheet: View {
    @ObservedObject var model: QuickViewModel
    /// The key shown in the Inbox header (the epic's key, or its title when it has none).
    let inboxKey: String
    /// Opens the Desk tab: one decision id, or nil for the whole list.
    let onOpenDesk: (String?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            switch model.quickView.stack.last {
            case .inbox(let epicId)?:
                EpicInboxBody(
                    model: model,
                    epicId: epicId,
                    key: inboxKey,
                    onOpenDesk: { onOpenDesk(nil) },
                    onClose: { dismiss() }
                )
            case .desk(let decisionId)?:
                DeskQuickViewBody(
                    model: model,
                    decisionId: decisionId,
                    onOpenDesk: { onOpenDesk(decisionId) },
                    onClose: { dismiss() }
                )
            case .ticket(let ticket)?:
                TicketQuickViewBody(
                    model: model,
                    entry: ticket,
                    onClose: { dismiss() }
                )
            case nil:
                Color.clear
            }
        }
        .background(Theme.popover.ignoresSafeArea())
        .presentationDetents([.fraction(0.86), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.popover)
        .presentationCornerRadius(16)
        .onChange(of: model.quickView.stack.isEmpty) { _, isEmpty in
            if isEmpty {
                dismiss()
            }
        }
    }
}

/// The header of a Quick-View screen (board `.qv-head`): Back, the level and key content, an
/// optional trailing button and ✕.
struct QuickViewHeader<Content: View>: View {
    private let canGoBack: Bool
    private let onBack: () -> Void
    private let trailingTitle: String?
    private let onTrailing: () -> Void
    private let onClose: () -> Void
    private let content: () -> Content

    init(
        canGoBack: Bool,
        onBack: @escaping () -> Void,
        trailingTitle: String? = nil,
        onTrailing: @escaping () -> Void = {},
        onClose: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.canGoBack = canGoBack
        self.onBack = onBack
        self.trailingTitle = trailingTitle
        self.onTrailing = onTrailing
        self.onClose = onClose
        self.content = content
    }

    var body: some View {
        HStack(spacing: 8) {
            if canGoBack {
                CompactButton(title: "‹ Back", action: onBack)
            }
            content()
            Spacer(minLength: 8)
            if let trailingTitle {
                CompactButton(title: trailingTitle, action: onTrailing)
            }
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(minWidth: 32, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Theme.card)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }
}

/// A parent or epic breadcrumb: a key, an optional name and a trailing marker. A tap drills into it.
struct QuickViewCrumb: View {
    let key: String
    let detail: String?
    let trailing: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(key)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 210, alignment: .leading)
                }
                Spacer(minLength: 0)
                Text(trailing)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.mutedForeground)
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(detail.map { "\(key) \($0)" } ?? key) \(trailing)")
        .accessibilityIdentifier("qv-crumb-\(key)")
    }
}
