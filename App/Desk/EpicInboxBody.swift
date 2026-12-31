import SwiftUI
import ConductorCore

/// The Epic Chat Inbox: the open human items of one epic (HARN-5397 D4; Web epic desk popover).
/// A row opens the Desk Decision Quick-View on top, so Back returns here.
struct EpicInboxBody: View {
    @ObservedObject var model: QuickViewModel
    let epicId: String
    let key: String
    let onOpenDesk: () -> Void
    let onClose: () -> Void

    var body: some View {
        let rows = model.rows(for: epicId)
        let now = Date()
        VStack(spacing: 0) {
            QuickViewHeader(canGoBack: false, onBack: {}, onClose: onClose) {
                QuickViewLevelPill(text: "Desk", tone: .desk)
                Text(key)
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Text("· \(rows.count) waiting")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if rows.isEmpty {
                        emptyCard
                    } else {
                        ForEach(rows, id: \.id) { row in
                            rowButton(row, now: now)
                        }
                    }
                }
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 16, trailing: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.background)
            footer
        }
    }

    private func rowButton(_ row: DeskDecision, now: Date) -> some View {
        Button {
            model.drill(.desk(decisionId: row.id))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(EpicDecisionCounts.focusKey(row))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.primary)
                        .lineLimit(1)
                    DeskKindPill(
                        text: EpicDecisionCounts.kindLabel(row),
                        isHands: EpicDecisionCounts.isHands(row)
                    )
                    Spacer(minLength: 6)
                    if let filed = row.oldestFiledAt {
                        Text(AgeFormatter.text(from: filed, now: now))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(1)
                    }
                }
                Text(row.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("epic-inbox-row")
    }

    private var emptyCard: some View {
        Text("All caught up for \(key).")
            .font(.system(size: 13))
            .foregroundStyle(Theme.mutedForeground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .background(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
    }

    private var footer: some View {
        Button(action: onOpenDesk) {
            Text("Open all on Desk ↗")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }
}
