import SwiftUI
import ConductorCore

@MainActor
struct CodingMessageRow: View {
    let message: CodingMessage
    let rowIndex: Int
    let expandedTools: Set<String>
    let groupOverrides: [String: Bool]
    let onToggleTool: (String) -> Void
    let onToggleGroup: (String, Bool) -> Void

    static func toolKey(id: String, rowIndex: Int, partIndex: Int) -> String {
        id.isEmpty ? "row-\(rowIndex)-part-\(partIndex)" : id
    }

    static func groupKey(rowIndex: Int, firstPartIndex: Int) -> String {
        "group-\(rowIndex)-\(firstPartIndex)"
    }

    var body: some View {
        let groups = CodingToolGroups.group(message.parts)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(groups.indices, id: \.self) { index in
                groupView(groups[index])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func groupView(_ group: CodingPartGroup) -> some View {
        switch group {
        case .text(let text, _):
            textBlocks(text)
        case .tools(let tools, let firstPartIndex):
            let key = Self.groupKey(rowIndex: rowIndex, firstPartIndex: firstPartIndex)
            let isRunning = CodingToolGroups.isRunning(tools)
            let isExpanded = groupOverrides[key] ?? isRunning
            ToolGroupCard(
                tools: tools,
                isExpanded: isExpanded,
                expandedTools: expandedTools,
                rowIndex: rowIndex,
                firstPartIndex: firstPartIndex,
                onToggle: { onToggleGroup(key, isRunning) },
                onToggleTool: onToggleTool
            )
        case .compact(_, _):
            Text("Context compacted")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    @ViewBuilder
    private func textBlocks(_ text: String) -> some View {
        let blocks = MarkdownBlocks.split(text)
        ForEach(blocks.indices, id: \.self) { index in
            MarkdownBlockView(block: blocks[index])
        }
    }
}
