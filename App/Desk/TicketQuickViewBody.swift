import SwiftUI
import ConductorCore

/// The Ticket Quick-View: level, key, status, blockers, goal and the open Desk decision of one
/// tracker item (HARN-5397 D6; board `renderSheet` ticket branch).
struct TicketQuickViewBody: View {
    @ObservedObject var model: QuickViewModel
    let entry: QuickViewTicket
    let onClose: () -> Void

    var body: some View {
        // A read for another ticket is never shown: until this one is read, show loading.
        let state = model.ticket.ticket == entry
            ? model.ticket
            : TicketQuickViewCore.State(ticket: entry, isLoading: true)
        VStack(spacing: 0) {
            QuickViewHeader(
                canGoBack: model.canGoBack,
                onBack: { model.back() },
                onClose: onClose
            ) {
                QuickViewLevelPill(text: state.item?.level ?? entry.level.rawValue)
                Text(state.item?.key ?? entry.key ?? "")
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let error = state.error {
                        InlineErrorLine(text: error)
                    }
                    if let parent = state.parent {
                        QuickViewCrumb(
                            key: parent.key ?? "",
                            detail: nil,
                            trailing: "Parent ›"
                        ) {
                            model.drill(.ticket(parentTicket(parent)))
                        }
                    }
                    if let item = state.item {
                        itemContent(item, blockers: state.blockers)
                    } else if state.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if !entry.title.isEmpty {
                        Text(entry.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.foreground)
                    }
                }
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 16, trailing: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.background)
        }
        .background(Theme.background)
    }

    @ViewBuilder
    private func itemContent(_ item: TicketItem, blockers: [TicketItem]) -> some View {
        Text(item.title.isEmpty ? (entry.title) : item.title)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.foreground)
            .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 6) {
            statusBadge(item)
            ForEach(blockers, id: \.id) { blocker in
                Text("after \(blocker.key ?? blocker.id)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
            }
        }
        if let goal = item.goal {
            VStack(alignment: .leading, spacing: 6) {
                Text("GOAL")
                    .font(.system(size: 10.5, weight: .semibold))
                    .kerning(0.4)
                    .foregroundStyle(Theme.mutedForeground)
                Text(goal)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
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
        if let decision = TicketQuickViewCore.linkedDecision(for: item, store: model.counts) {
            linkedDecisionCard(decision)
        }
    }

    /// An epic shows its mode badge; any other item shows its status pill (Web `quickViewStatus`).
    @ViewBuilder
    private func statusBadge(_ item: TicketItem) -> some View {
        if item.level == "epic", let mode = item.epicMode {
            SourceBadge.epicMode(mode)
        } else {
            let pill = TicketQuickViewCore.statusPill(for: item)
            Text(pill.label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(color(for: pill.tone))
                .lineLimit(1)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Theme.accent))
                .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                .fixedSize()
        }
    }

    private func color(for tone: TicketStatusPill.Tone) -> Color {
        switch tone {
        case .neutral:
            return Theme.mutedForeground
        case .primary:
            return Theme.primary
        case .warning:
            return Theme.needsYou
        case .success:
            return Theme.success
        case .destructive:
            return Theme.destructive
        }
    }

    private func linkedDecisionCard(_ decision: DeskDecision) -> some View {
        Button {
            model.drill(.desk(decisionId: decision.id))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    DeskKindPill(
                        text: EpicDecisionCounts.kindLabel(decision),
                        isHands: EpicDecisionCounts.isHands(decision)
                    )
                    Text(EpicDecisionCounts.focusKey(decision))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("Tap to answer ›")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                }
                Text(decision.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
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
                    .strokeBorder(Theme.needsYou.opacity(0.45), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func parentTicket(_ parent: TicketItem) -> QuickViewTicket {
        QuickViewTicket(
            level: QuickViewTicket.Level(rawValue: parent.level ?? "") ?? .task,
            id: parent.id,
            key: parent.key,
            title: parent.title
        )
    }
}
