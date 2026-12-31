import SwiftUI
import ConductorCore

/// The Desk Decision Quick-View: the context, the recommendation and numbered answer options,
/// with a note, Send and the Undo window (HARN-5397 D7; board `renderSheet` desk branch).
struct DeskQuickViewBody: View {
    @ObservedObject var model: QuickViewModel
    let decisionId: String
    let onOpenDesk: () -> Void
    let onClose: () -> Void

    var body: some View {
        let decision = model.decision(id: decisionId)
        // Sent but not yet refreshed away: hidden from the store and no longer held for Undo.
        // Offer no options or Send for it. A failed post unhides it and the form returns.
        let settled = model.counts.hidden.contains(decisionId)
            && model.quickView.pending?.decisionId != decisionId
        VStack(spacing: 0) {
            QuickViewHeader(
                canGoBack: model.canGoBack,
                onBack: { model.back() },
                trailingTitle: "Desk ↗",
                onTrailing: onOpenDesk,
                onClose: onClose
            ) {
                QuickViewLevelPill(
                    text: decision.map { EpicDecisionCounts.kindLabel($0) } ?? "Decision",
                    tone: .desk
                )
                if let decision {
                    Text(EpicDecisionCounts.focusKey(decision))
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                }
            }
            if let decision, !settled {
                decisionContent(decision)
            } else if settled {
                notOpen
            } else if let error = model.counts.error, !model.counts.hasLoaded {
                InlineErrorLine(text: error)
                    .padding(16)
                Spacer(minLength: 0)
            } else if !model.counts.hasLoaded {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                notOpen
            }
        }
        .background(Theme.background)
    }

    private var notOpen: some View {
        VStack(spacing: 12) {
            Text("This decision is no longer open.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.center)
            CompactButton(title: "Desk ↗", height: .large, style: .primary) {
                onOpenDesk()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }

    @ViewBuilder
    private func decisionContent(_ decision: DeskDecision) -> some View {
        let draft = model.quickView.drafts[decision.id]
        let pending = model.quickView.pending
        let isHeld = pending?.decisionId == decision.id
        let recommendedId = decision.recommendation?.optionId
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let epic = decision.epic {
                        QuickViewCrumb(
                            key: epic.key ?? "",
                            detail: epic.title,
                            trailing: "›"
                        ) {
                            model.drill(
                                .ticket(
                                    QuickViewTicket(
                                        level: .epic,
                                        id: epic.id,
                                        key: epic.key,
                                        title: epic.title
                                    )
                                )
                            )
                        }
                    }
                    Text(decision.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                    if let filed = decision.oldestFiledAt {
                        Text("Waiting \(AgeFormatter.text(from: filed, now: Date())) · answer applies immediately")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    if let pending, isHeld {
                        undoBanner(pending: pending, decision: decision)
                    }
                    if let brief = decision.brief {
                        contextCard(brief)
                    }
                    if let why = decision.recommendation?.why, !why.isEmpty {
                        whyCard(why)
                    }
                    ForEach(Array(decision.options.enumerated()), id: \.element.id) { index, option in
                        optionCard(
                            number: index + 1,
                            option: option,
                            picked: draft?.picked == option.id,
                            recommended: option.id == recommendedId,
                            disabled: isHeld
                        ) {
                            let next = draft?.picked == option.id ? nil : option.id
                            model.setPicked(next, for: decision.id)
                        }
                    }
                }
                .padding(EdgeInsets(top: 12, leading: 14, bottom: 16, trailing: 14))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let error = model.quickView.error {
                InlineErrorLine(text: error)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }
            if !isHeld {
                footer(decision: decision, draft: draft)
            }
        }
    }

    private func undoBanner(
        pending: QuickViewCore.PendingAnswer,
        decision: DeskDecision
    ) -> some View {
        let label = decision.options.first { $0.id == pending.optionId }?.label ?? "your note"
        return HStack(spacing: 8) {
            Text("Sent: \(label)")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
            Spacer(minLength: 8)
            CompactButton(title: "Undo") {
                model.undo()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .fill(Theme.card)
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .fill(Theme.success.opacity(0.14))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                .strokeBorder(Theme.success.opacity(0.38), lineWidth: 1)
        )
    }

    private func contextCard(_ brief: DeskBrief) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CONTEXT")
                .font(.system(size: 10.5, weight: .semibold))
                .kerning(0.4)
                .foregroundStyle(Theme.mutedForeground)
            if !brief.context.lead.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(brief.context.lead)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(brief.context.bullets, id: \.self) { bullet in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•")
                        .foregroundStyle(Theme.mutedForeground)
                    Text(bullet)
                        .foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 12.5))
            }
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

    private func whyCard(_ why: String) -> some View {
        (Text("Why #1: ").fontWeight(.bold) + Text(why))
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.foreground)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .fill(Theme.background)
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .fill(Theme.primary.opacity(0.10))
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .strokeBorder(Theme.primary.opacity(0.30), lineWidth: 1)
            )
    }

    private func optionCard(
        number: Int,
        option: DeskOption,
        picked: Bool,
        recommended: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Text("\(number)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(picked ? Theme.primaryForeground : Theme.mutedForeground)
                    .frame(width: 20, height: 20)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(picked ? Theme.primary : Theme.background)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(picked ? Color.clear : Theme.border, lineWidth: 1)
                    )
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(option.label)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.foreground)
                            .multilineTextAlignment(.leading)
                        if recommended {
                            Text("Recommended")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.primary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Theme.primary.opacity(0.15)))
                        }
                    }
                    ForEach(option.consequences, id: \.self) { consequence in
                        Text(consequence)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mutedForeground)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .fill(Theme.card)
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .fill(Theme.primary.opacity(picked ? 0.10 : 0))
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                    .strokeBorder(picked ? Theme.primary : Theme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityAddTraits(picked ? .isSelected : [])
    }

    private func footer(decision: DeskDecision, draft: DeskCore.AnswerDraft?) -> some View {
        let canSend = DeskCore.answerBody(decision: decision, draft: draft ?? DeskCore.AnswerDraft(picked: nil))
            != nil && draft?.isSending != true
        return VStack(spacing: 8) {
            TextField(
                "Optional note…",
                text: Binding(
                    get: { draft?.words ?? "" },
                    set: { model.setWords($0, for: decision.id) }
                ),
                axis: .vertical
            )
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .frame(minHeight: 34)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            Button {
                Task { @MainActor in
                    await model.send()
                }
            } label: {
                Text("Send answer")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.primaryForeground)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                            .fill(Theme.primary)
                    )
                    .opacity(canSend ? 1 : 0.5)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityIdentifier("qv-send")
        }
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
