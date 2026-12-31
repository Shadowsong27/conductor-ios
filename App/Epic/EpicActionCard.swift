import SwiftUI
import ConductorCore

private struct ActionFullHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ActionClampedHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

@MainActor
struct EpicActionCard: View {
    let action: EpicAction
    let now: Date
    let isPromoted: Bool
    let isPromoting: Bool
    let onOverride: (String) -> Void
    let onPromote: (String) -> Void
    /// Opens the Desk decision of an open hand-off (HARN-5397 D9). Nil hides the button.
    var onReviewDesk: ((String) -> Void)? = nil

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var clampedHeight: CGFloat = 0

    private var text: EpicChatText.CardText {
        EpicChatText.card(for: action)
    }

    private var decision: EpicDecision? {
        action.decision
    }

    private var decisionId: String? {
        decision?.id
    }

    private var isHandoff: Bool {
        action.kind == .handoff
    }

    private var hasFooter: Bool {
        !isHandoff && decision != nil
    }

    private var isTruncated: Bool {
        fullHeight > clampedHeight + 1 && clampedHeight > 0
    }

    private var overriddenText: String? {
        guard let decision, decision.isOverridden else {
            return nil
        }
        let override = decision.overrideDecision?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return override.isEmpty ? decision.decision : override
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            head
            summary
            if isTruncated {
                Button {
                    expanded.toggle()
                } label: {
                    Text(expanded ? "Show less" : "Show more")
                        .chatFont(.control, weight: .medium)
                        .foregroundStyle(Theme.primary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            reviewDeskButton
            if hasFooter {
                footer
            }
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
                .strokeBorder(
                    isHandoff ? Theme.needsYou.opacity(0.5) : Theme.border,
                    lineWidth: 1
                )
        )
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text.title)
                .chatFont(.control, weight: .semibold)
                .foregroundStyle(Theme.foreground)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let at = action.at {
                Text("\(AgeFormatter.text(from: at, now: now)) ago")
                    .chatFont(.badge)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
        }
        .padding(.bottom, hasFooter ? 7 : 0)
        .overlay(alignment: .bottom) {
            if hasFooter {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
            }
        }
    }

    private var summary: some View {
        Text(text.summary)
            .chatFont(.meta)
            .foregroundStyle(Theme.mutedForeground)
            .lineLimit(expanded ? nil : 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(measurement)
            .onPreferenceChange(ActionFullHeightKey.self) { value in
                fullHeight = value
            }
            .onPreferenceChange(ActionClampedHeightKey.self) { value in
                clampedHeight = value
            }
    }

    private var measurement: some View {
        ZStack(alignment: .topLeading) {
            Text(text.summary)
                .chatFont(.meta)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hidden()
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ActionFullHeightKey.self,
                            value: proxy.size.height
                        )
                    }
                )
            Text(text.summary)
                .chatFont(.meta)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hidden()
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: ActionClampedHeightKey.self,
                            value: proxy.size.height
                        )
                    }
                )
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var reviewDeskButton: some View {
        if isHandoff, !action.settled, let deskId = action.deskDecisionId, let onReviewDesk {
            Button {
                onReviewDesk(deskId)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "tray")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Review Desk item")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Theme.needsYou)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                            .fill(Theme.background)
                        RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                            .fill(Theme.needsYou.opacity(0.14))
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .strokeBorder(Theme.needsYou.opacity(0.38), lineWidth: 1)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("epic-review-desk")
        }
    }

    @ViewBuilder
    private var footer: some View {
        VStack(alignment: .leading, spacing: 7) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
            if let overriddenText {
                Text("Overridden: \(overriddenText)")
                    .chatFont(.meta)
                    .foregroundStyle(Theme.needsYou)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .center, spacing: 8) {
                    Text(isPromoted ? "Promoted to CoS Rule" : "Logged in Decisions")
                        .chatFont(.meta)
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let id = decisionId {
                        HStack(spacing: 6) {
                            CompactButton(
                                title: "Override",
                                height: .small,
                                style: .plain
                            ) {
                                onOverride(id)
                            }
                            if !isPromoted {
                                CompactButton(
                                    title: "Promote",
                                    height: .small,
                                    style: .plain
                                ) {
                                    onPromote(id)
                                }
                                .disabled(isPromoting)
                            }
                        }
                    }
                }
            }
        }
    }
}
