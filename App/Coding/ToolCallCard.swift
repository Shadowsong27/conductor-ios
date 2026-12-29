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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                collapsedRow
            }
            .buttonStyle(.plain)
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

    private var collapsedRow: some View {
        ToolCallRowLayout {
            statusMark
            Text(tool.name)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(summaryText)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.middle)
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var statusMark: some View {
        if !tool.isFinished {
            ProgressView()
                .controlSize(.mini)
                .accessibilityLabel("Running")
        } else if tool.isError {
            Image(systemName: "xmark.circle")
                .font(.system(size: 12))
                .foregroundStyle(Theme.destructive)
                .accessibilityLabel("Failed")
        } else {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.mutedForeground)
                .accessibilityLabel("Done")
        }
    }

    private var summaryText: String {
        if let path = trimmed(tool.path) {
            return path
        }
        return trimmed(tool.inputSummary) ?? ""
    }

    private var expandedDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tool.name)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.foreground)
            if let path = trimmed(tool.path) {
                Text(path)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
            }
            if let input = trimmed(tool.inputSummary) {
                Text(input)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
            }
            if let resultChars = tool.resultChars {
                Text(resultSizeText(resultChars))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .textSelection(.enabled)
    }

    private func trimmed(_ value: String?) -> String? {
        guard let value else {
            return nil
        }
        let trimmedValue = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedValue.isEmpty ? nil : trimmedValue
    }

    private func resultSizeText(_ count: Int) -> String {
        count == 1 ? "1 character" : "\(count) characters"
    }
}

@MainActor
struct ToolGroupCard: View {
    let tools: [CodingToolCall]
    let isExpanded: Bool
    let expandedTools: Set<String>
    let rowIndex: Int
    let firstPartIndex: Int
    let onToggle: () -> Void
    let onToggleTool: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                header
            }
            .buttonStyle(.plain)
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
                            isExpanded: expandedTools.contains(key),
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
            Text(CodingToolGroups.summary(tools))
                .font(.footnote)
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var statusMark: some View {
        if CodingToolGroups.isRunning(tools) {
            Image(systemName: "circle.fill")
                .font(.system(size: 8))
                .foregroundStyle(Theme.primary)
                .symbolEffect(.pulse)
                .accessibilityLabel("Running")
        } else if tools.contains(where: { $0.isError }) {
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
        guard subviews.count == 4 else {
            placeFallback(in: bounds, subviews: subviews)
            return
        }

        let markSize = subviews[0].sizeThatFits(.unspecified)
        let nameSize = subviews[1].sizeThatFits(.unspecified)
        let summarySize = subviews[2].sizeThatFits(.unspecified)
        let chevronSize = subviews[3].sizeThatFits(.unspecified)

        let fixedWidth = markSize.width + chevronSize.width + spacing * 3
        let nameWidth: CGFloat
        let summaryWidth: CGFloat
        if let proposedWidth = proposal.width, proposedWidth.isFinite {
            let available = max(0, bounds.width - fixedWidth)
            let computed = ToolCardRowWidths.widths(
                nameIdeal: Double(nameSize.width),
                summaryIdeal: Double(summarySize.width),
                available: Double(available)
            )
            nameWidth = CGFloat(computed.name)
            summaryWidth = CGFloat(computed.summary)
        } else {
            nameWidth = nameSize.width
            summaryWidth = summarySize.width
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

        subviews[3].place(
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
