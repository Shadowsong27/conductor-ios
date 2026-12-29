import SwiftUI
import ConductorCore

enum EpicBriefTab: Hashable {
    case policy
    case decisions
}

enum EpicBriefAction: Hashable {
    case override
    case promote
}

@MainActor
struct EpicBriefSheet: View {
    @ObservedObject var model: EpicChatModel
    let key: String
    let onStageBrief: (Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tab: EpicBriefTab
    @State private var openDecisionId: String?
    @State private var overrideFormId: String?
    @State private var promoteFormId: String?
    @State private var reasonText = ""
    @State private var ruleText = ""
    @State private var didScrollToInitialDecision = false

    private let initialDecisionId: String?

    private var hasInitialDecisionRow: Bool {
        guard tab == .decisions, let id = initialDecisionId else {
            return false
        }
        return model.brief.decisions.contains { $0.id == id }
    }

    init(
        model: EpicChatModel,
        key: String,
        initialTab: EpicBriefTab,
        decisionId: String?,
        action: EpicBriefAction?,
        onStageBrief: @escaping (Bool) -> Void
    ) {
        self._model = ObservedObject(wrappedValue: model)
        self.key = key
        self.onStageBrief = onStageBrief
        self.initialDecisionId = decisionId
        self._tab = State(initialValue: initialTab)
        self._openDecisionId = State(initialValue: decisionId)
        self._overrideFormId = State(initialValue: action == .override ? decisionId : nil)
        self._promoteFormId = State(initialValue: action == .promote ? decisionId : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            tabSwitcher
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if let actionError = model.brief.actionError {
                            InlineErrorLine(text: actionError)
                        }
                        switch tab {
                        case .policy:
                            policyContent
                        case .decisions:
                            decisionsContent
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .task(id: hasInitialDecisionRow) {
                    guard hasInitialDecisionRow,
                          let id = initialDecisionId,
                          !didScrollToInitialDecision
                    else {
                        return
                    }
                    await Task.yield()
                    proxy.scrollTo(id, anchor: .center)
                    didScrollToInitialDecision = true
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background.ignoresSafeArea())
        .presentationDetents([.fraction(0.82)])
        .presentationDragIndicator(.visible)
        .task {
            await model.loadPolicyForBrief()
            await model.loadDecisions()
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(key) · Brief & Log")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Spacer(minLength: 8)
                CompactButton(title: "Done", height: .small, style: .plain) {
                    dismiss()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    private var tabSwitcher: some View {
        SegmentedSwitcher(
            options: [EpicBriefTab.policy, EpicBriefTab.decisions],
            selection: $tab,
            title: { option in
                switch option {
                case .policy:
                    return "Policy"
                case .decisions:
                    return "Decisions (\(model.brief.decisions.count))"
                }
            },
            size: .compact,
            horizontalInset: 0
        )
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    // MARK: - Policy

    @ViewBuilder
    private var policyContent: some View {
        if let error = model.brief.policyError {
            InlineErrorLine(text: error)
        }
        let policy = model.brief.policy ?? model.chat.policy
        if let policy {
            HStack(alignment: .top, spacing: 8) {
                valueTile(
                    title: "UI Design Board",
                    value: policy.uiDesignBoard,
                    valueColor: Theme.primary
                )
                valueTile(
                    title: "Release Closeout",
                    value: policy.releaseCloseout,
                    valueColor: Theme.foreground
                )
            }
            briefCard(policy)
            guardrailsCard(policy)
            let hasBrief = policy.hasNorthStarBrief
            CompactButton(
                title: hasBrief ? "Ask Autopilot to update brief" : "Draft a brief with Autopilot",
                height: .large,
                style: .primary,
                expands: true
            ) {
                onStageBrief(hasBrief)
            }
        } else if model.brief.policyError == nil {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
        }
    }

    private func valueTile(title: String, value: String, valueColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5))
                .kerning(0.3)
                .textCase(.uppercase)
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(valueColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private func briefCard(_ policy: EpicPolicy?) -> some View {
        let raw = policy?.northStarBrief?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let body = raw.isEmpty ? "No North-Star Brief yet." : raw
        return VStack(alignment: .leading, spacing: 5) {
            Text("North-Star Brief")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.foreground)
            Text(body)
                .font(.system(size: 12))
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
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

    private func guardrailsCard(_ policy: EpicPolicy?) -> some View {
        let guardrails = policy?.guardrails ?? []
        return VStack(alignment: .leading, spacing: 5) {
            Text("Guardrails (\(guardrails.count))")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.foreground)
            ForEach(guardrails.indices, id: \.self) { index in
                Text("• \(guardrails[index])")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.mutedForeground)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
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

    // MARK: - Decisions

    @ViewBuilder
    private var decisionsContent: some View {
        if let error = model.brief.decisionsError {
            InlineErrorLine(text: error)
        }
        if model.brief.decisions.isEmpty && model.brief.decisionsError == nil {
            Text("No decisions yet.")
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(model.brief.decisions) { row in
            decisionCard(row)
                .id(row.id)
        }
    }

    private func decisionCard(_ row: EpicDecisionRow) -> some View {
        let decision = row.decision
        let cardText = EpicChatText.decisionRow(row)
        let isOpen = openDecisionId == row.id
        let isOverridden = decision.isOverridden
        let isPromoted = decision.promotedRuleId != nil
            || model.brief.promotedIds.contains(decision.id)
        let overrideText = decision.overrideDecision?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shownOverride = (overrideText?.isEmpty ?? true)
            ? decision.decision
            : (overrideText ?? "")
        let showOverrideForm = overrideFormId == row.id
        let showPromoteForm = promoteFormId == row.id && !isPromoted

        return VStack(alignment: .leading, spacing: 6) {
            Button {
                toggleOpen(row.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(cardText.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Theme.foreground)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        statusPill(decision)
                    }
                    if !isOpen && !cardText.summary.isEmpty {
                        Text(cardText.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpen {
                openDecisionDetails(
                    decision: decision,
                    cardText: cardText,
                    isOverridden: isOverridden,
                    isPromoted: isPromoted,
                    shownOverride: shownOverride
                )
                if showOverrideForm {
                    overrideForm(decision.id)
                }
                if showPromoteForm {
                    promoteForm(decision.id)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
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

    @ViewBuilder
    private func statusPill(_ decision: EpicDecision) -> some View {
        if decision.isOverridden {
            SourceBadge(text: "overridden", style: .warning)
        } else if decision.status == "active" {
            SourceBadge(text: "active", style: .success)
        } else {
            SourceBadge(
                text: decision.status.isEmpty ? "logged" : decision.status,
                style: .neutral
            )
        }
    }

    @ViewBuilder
    private func openDecisionDetails(
        decision: EpicDecision,
        cardText: EpicChatText.CardText,
        isOverridden: Bool,
        isPromoted: Bool,
        shownOverride: String
    ) -> some View {
        let rationale = decision.rationale
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let question = questionWithoutPrefix(decision.question)
        let fullDecision = decision.decision
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !rationale.isEmpty {
            Text(rationale)
                .font(.system(size: 12))
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if !question.isEmpty {
            Text(question)
                .font(.system(size: 12))
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if !fullDecision.isEmpty && fullDecision != cardText.title {
            Text(fullDecision)
                .font(.system(size: 12))
                .foregroundStyle(Theme.foreground)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if isOverridden {
            Text("Overridden: \(shownOverride)")
                .font(.system(size: 12))
                .foregroundStyle(Theme.needsYou)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 6) {
                if isPromoted {
                    Text("Promoted to CoS Rule")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                CompactButton(title: "Override", height: .small, style: .plain) {
                    beginOverride(decision.id)
                }
                .disabled(model.brief.overridingIds.contains(decision.id))
                if !isPromoted {
                    CompactButton(title: "Promote to Rule", height: .small, style: .plain) {
                        startPromote(decision.id)
                    }
                    .disabled(model.brief.promotingIds.contains(decision.id))
                }
            }
        }
    }

    private func overrideForm(_ id: String) -> some View {
        let trimmed = reasonText.trimmingCharacters(in: .whitespacesAndNewlines)
        let disabled = trimmed.isEmpty
            || model.brief.overridingIds.contains(id)
        return VStack(alignment: .leading, spacing: 6) {
            field(
                placeholder: "Reason",
                text: $reasonText,
                identifier: "decision-reason-field",
                limit: 4000
            )
            Text("Work already started is not undone.")
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                CompactButton(title: "Cancel", height: .small, style: .plain) {
                    overrideFormId = nil
                    reasonText = ""
                }
                Spacer(minLength: 8)
                CompactButton(title: "Confirm Override", height: .small, style: .primary) {
                    confirmOverride(id)
                }
                .disabled(disabled)
            }
        }
    }

    private func promoteForm(_ id: String) -> some View {
        let trimmed = ruleText.trimmingCharacters(in: .whitespacesAndNewlines)
        let disabled = trimmed.isEmpty
            || ruleText.count > 500
            || model.brief.promotingIds.contains(id)
        return VStack(alignment: .leading, spacing: 6) {
            field(
                placeholder: "Rule text",
                text: $ruleText,
                identifier: "decision-rule-field",
                limit: 500
            )
            HStack(spacing: 6) {
                CompactButton(title: "Cancel", height: .small, style: .plain) {
                    promoteFormId = nil
                    ruleText = ""
                }
                Spacer(minLength: 8)
                CompactButton(title: "Promote with this text", height: .small, style: .primary) {
                    confirmPromote(id)
                }
                .disabled(disabled)
            }
        }
    }

    private func field(
        placeholder: String,
        text: Binding<String>,
        identifier: String,
        limit: Int
    ) -> some View {
        TextField(placeholder, text: text, axis: .vertical)
            .font(.system(size: 14))
            .lineLimit(1...5)
            .textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .accessibilityIdentifier(identifier)
            .onChange(of: text.wrappedValue) { _, newValue in
                if newValue.count > limit {
                    text.wrappedValue = String(newValue.prefix(limit))
                }
            }
    }

    private func toggleOpen(_ id: String) {
        if openDecisionId == id {
            openDecisionId = nil
            if overrideFormId == id {
                overrideFormId = nil
                reasonText = ""
            }
            if promoteFormId == id {
                promoteFormId = nil
                ruleText = ""
            }
        } else {
            openDecisionId = id
        }
    }

    private func beginOverride(_ id: String) {
        openDecisionId = id
        overrideFormId = id
        reasonText = ""
    }

    private func confirmOverride(_ id: String) {
        Task { @MainActor in
            await model.override(id: id, reason: reasonText)
            let updated = model.brief.decisions
                .first(where: { $0.id == id })?
                .decision
            if updated?.isOverridden == true {
                overrideFormId = nil
                reasonText = ""
            }
        }
    }

    private func startPromote(_ id: String) {
        openDecisionId = id
        Task { @MainActor in
            await model.promote(id: id)
            if model.brief.promoteTextFor == id {
                promoteFormId = id
                ruleText = ""
            }
        }
    }

    private func confirmPromote(_ id: String) {
        Task { @MainActor in
            await model.promote(id: id, text: ruleText)
            if model.brief.promotedIds.contains(id)
                || model.brief.promoteTextFor != id
            {
                promoteFormId = nil
                ruleText = ""
            }
        }
    }

    private func questionWithoutPrefix(_ question: String) -> String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("["),
              let close = trimmed.firstIndex(of: "]")
        else {
            return trimmed
        }
        let rest = trimmed[trimmed.index(after: close)...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return rest.isEmpty ? trimmed : rest
    }
}
