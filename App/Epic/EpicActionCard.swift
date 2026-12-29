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

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var clampedHeight: CGFloat = 0

    private var summaryFont: Font { Font.system(size: 12) }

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
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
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
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.foreground)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if let at = action.at {
                Text("\(AgeFormatter.text(from: at, now: now)) ago")
                    .font(.system(size: 10.5, design: .monospaced))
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
            .font(summaryFont)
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
                .font(summaryFont)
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
                .font(summaryFont)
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
    private var footer: some View {
        VStack(alignment: .leading, spacing: 7) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
            if let overriddenText {
                Text("Overridden: \(overriddenText)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.needsYou)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .center, spacing: 8) {
                    Text(isPromoted ? "Promoted to CoS Rule" : "Logged in Decisions")
                        .font(.system(size: 11))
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
