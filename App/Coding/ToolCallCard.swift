import SwiftUI
import ConductorCore

@MainActor
struct ToolCallCard: View {
    let tool: CodingToolCall
    let isExpanded: Bool
    let onToggle: () -> Void
    let isEmbedded: Bool

    init(
        tool: CodingToolCall,
        isExpanded: Bool,
        onToggle: @escaping () -> Void,
        isEmbedded: Bool = false
    ) {
        self.tool = tool
        self.isExpanded = isExpanded
        self.onToggle = onToggle
        self.isEmbedded = isEmbedded
    }

    private var detail: CodingToolDetail {
        CodingToolDetail(tool)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                collapsedRow
            }
            .buttonStyle(.plain)
            .accessibilityLabel(rowAccessibilityLabel)
            if isExpanded {
                expandedDetails
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .fill(Theme.card)
                .opacity(isEmbedded ? 0 : 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
                .opacity(isEmbedded ? 0 : 1)
        )
    }

    private var rowAccessibilityLabel: String {
        [detail.name, detail.target, statusAccessibilityWord, isExpanded ? "expanded" : "collapsed"]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    private var statusAccessibilityWord: String {
        if !tool.isFinished {
            return "running"
        }
        if tool.isError {
            return "failed"
        }
        return ""
    }

    private var collapsedRow: some View {
        ToolCallRowLayout {
            statusMark
            Text(detail.name)
                .chatFont(.meta, weight: .semibold, mono: true)
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(detail.target)
                .chatFont(.meta, mono: true)
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.middle)
            if let badge = detail.rangeBadge {
                Text(badge)
                    .chatFont(.badge)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Theme.code)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Theme.border, lineWidth: 1)
                    )
            }
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .chatFont(.badge)
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var statusMark: some View {
        ToolStatusMark(isRunning: !tool.isFinished, isError: tool.isError)
    }

    private var expandedDetails: some View {
        let detail = self.detail
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(detail.rows.indices, id: \.self) { index in
                let row = detail.rows[index]
                HStack(alignment: .top, spacing: 6) {
                    Text(row.label)
                        .chatFont(.meta, mono: true)
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(width: 54, alignment: .leading)
                    Text(row.value)
                        .chatFont(.meta, mono: true)
                        .foregroundStyle(Theme.foreground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let preview = detail.preview {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
                ScrollView(.vertical, showsIndicators: true) {
                    Text(preview)
                        .chatFont(.meta, mono: true)
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 96)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Theme.code)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .padding(.leading, 24)
        .padding(.trailing, 6)
        .padding(.bottom, 6)
    }
}

@MainActor
struct ToolGroupCard: View {
    let tools: [CodingToolCall]
    let isExpanded: Bool
    let isRunning: Bool
    let disclosure: ToolDisclosure
    let rowIndex: Int
    let firstPartIndex: Int
    let onToggle: () -> Void
    let onToggleTool: (String) -> Void

    private var summary: CodingToolSummary {
        CodingToolGroups.summary(tools, isRunning: isRunning)
    }

    private var groupAccessibilityLabel: String {
        let failed = tools.contains { $0.isFinished && $0.isError }
        return [summary.text, failed ? "failed" : "", isExpanded ? "expanded" : "collapsed"]
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                header
            }
            .buttonStyle(.plain)
            .accessibilityLabel(groupAccessibilityLabel)
            if isExpanded {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(tools.indices, id: \.self) { offset in
                        let tool = tools[offset]
                        let key = CodingMessageRow.toolKey(
                            id: tool.id,
                            rowIndex: rowIndex,
                            partIndex: firstPartIndex + offset
                        )
                        ToolCallCard(
                            tool: tool,
                            isExpanded: disclosure.isToolOpen(key),
                            onToggle: { onToggleTool(key) },
                            isEmbedded: true
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
            }
        }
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

    private var header: some View {
        HStack(spacing: 8) {
            statusMark
            headerTitle
                .chatFont(.control)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .chatFont(.badge)
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var headerTitle: Text {
        let count = Text(summary.count)
            .foregroundStyle(Theme.foreground)
        guard !summary.detail.isEmpty else {
            return count
        }
        return count + Text(" · \(summary.detail)").foregroundStyle(Theme.mutedForeground)
    }

    private var statusMark: some View {
        ToolStatusMark(
            isRunning: isRunning,
            isError: tools.contains(where: { $0.isError })
        )
    }
}

private struct ToolCallRowLayout: Layout {
    private let spacing: CGFloat = 8

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let idealSizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let idealHeight = idealSizes.map(\.height).max() ?? 0
        let gaps = spacing * CGFloat(max(subviews.count - 1, 0))
        let idealWidth = idealSizes.reduce(CGFloat.zero) { $0 + $1.width } + gaps
        if let width = proposal.width, width.isFinite {
            return CGSize(width: width, height: idealHeight)
        }
        return CGSize(width: idealWidth, height: idealHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard subviews.count >= 4 else {
            placeFallback(in: bounds, subviews: subviews)
            return
        }

        let chevronIndex = subviews.count - 1
        let markSize = subviews[0].sizeThatFits(.unspecified)
        let nameSize = subviews[1].sizeThatFits(.unspecified)
        let targetSize = subviews[2].sizeThatFits(.unspecified)
        let chevronSize = subviews[chevronIndex].sizeThatFits(.unspecified)
        let badgeSizes = (3..<chevronIndex).map { subviews[$0].sizeThatFits(.unspecified) }
        let badgeWidth = badgeSizes.reduce(CGFloat.zero) { $0 + $1.width }

        let gaps = spacing * CGFloat(subviews.count - 1)
        let fixedWidth = markSize.width + chevronSize.width + badgeWidth + gaps
        let nameWidth: CGFloat
        let summaryWidth: CGFloat
        if let proposedWidth = proposal.width, proposedWidth.isFinite {
            let available = max(0, bounds.width - fixedWidth)
            let computed = ToolCardRowWidths.widths(
                nameIdeal: Double(nameSize.width),
                summaryIdeal: Double(targetSize.width),
                available: Double(available)
            )
            nameWidth = CGFloat(computed.name)
            summaryWidth = CGFloat(computed.summary)
        } else {
            nameWidth = nameSize.width
            summaryWidth = targetSize.width
        }

        var x = bounds.minX
        subviews[0].place(
            at: CGPoint(x: x, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: markSize.width, height: markSize.height)
        )
        x += markSize.width + spacing

        subviews[1].place(
            at: CGPoint(x: x, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: nameWidth, height: nil)
        )
        x += nameWidth + spacing

        subviews[2].place(
            at: CGPoint(x: x, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: summaryWidth, height: nil)
        )
        x += summaryWidth + spacing

        if chevronIndex > 3 {
            for offset in 0..<badgeSizes.count {
                let size = badgeSizes[offset]
                subviews[3 + offset].place(
                    at: CGPoint(x: x, y: bounds.midY),
                    anchor: .leading,
                    proposal: ProposedViewSize(width: size.width, height: size.height)
                )
                x += size.width + spacing
            }
        }

        subviews[chevronIndex].place(
            at: CGPoint(x: x, y: bounds.midY),
            anchor: .leading,
            proposal: ProposedViewSize(width: chevronSize.width, height: chevronSize.height)
        )
    }

    private func placeFallback(in bounds: CGRect, subviews: Subviews) {
        var x = bounds.minX
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            subview.place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            x += size.width + spacing
        }
    }
}

/// Pulse dot while running, red cross on failure, green check when done.
/// One mapping shared by group headers, tool rows and the live status row.
@MainActor
struct ToolStatusMark: View {
    let isRunning: Bool
    let isError: Bool

    var body: some View {
        if isRunning {
            PulseDot()
        } else if isError {
            Image(systemName: "xmark.circle")
                .font(.system(size: 12))
                .foregroundStyle(Theme.destructive)
                .accessibilityLabel("Failed")
        } else {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.success)
                .accessibilityLabel("Done")
        }
    }
}

@MainActor
struct PulseDot: View {
    var body: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 8))
            .foregroundStyle(Theme.primary)
            .symbolEffect(.pulse)
            .accessibilityLabel("Running")
    }
}
