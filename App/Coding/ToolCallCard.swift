import SwiftUI
import ConductorCore

@MainActor
struct ToolCallCard: View {
    let tool: CodingToolCall
    let isExpanded: Bool
    let onToggle: () -> Void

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
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }

    private var collapsedRow: some View {
        HStack(spacing: 8) {
            statusMark
            // Hug short names; cap long names (e.g. MCP tools) at 180pt with middle truncation.
            ViewThatFits(in: .horizontal) {
                Text(tool.name)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(tool.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(width: 180, alignment: .leading)
            }
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(Theme.foreground)
            .layoutPriority(1)
            if !summaryText.isEmpty {
                Text(summaryText)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(0)
            } else {
                Spacer(minLength: 0)
            }
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
                .layoutPriority(2)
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
