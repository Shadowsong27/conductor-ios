import SwiftUI
import ConductorCore

@MainActor
struct CodingMessageRow: View, Equatable {
    let message: CodingMessage
    let rowIndex: Int
    let expandedTools: Set<String>
    let groupOverrides: [String: Bool]
    let isLive: Bool
    let onToggleTool: (String) -> Void
    let onToggleGroup: (String, Bool) -> Void

    // Each new non-closure input must be compared here, or an .equatable() row will not
    // update when that input changes. The closures only reach @State in the thread view.
    nonisolated static func == (lhs: CodingMessageRow, rhs: CodingMessageRow) -> Bool {
        lhs.message == rhs.message
            && lhs.rowIndex == rhs.rowIndex
            && lhs.expandedTools == rhs.expandedTools
            && lhs.groupOverrides == rhs.groupOverrides
            && lhs.isLive == rhs.isLive
    }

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
                groupView(groups[index], isLastGroup: index == groups.count - 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func groupView(_ group: CodingPartGroup, isLastGroup: Bool) -> some View {
        switch group {
        case .text(let text, _):
            textBlocks(text)
        case .tools(let tools, let firstPartIndex):
            let key = Self.groupKey(rowIndex: rowIndex, firstPartIndex: firstPartIndex)
            // The last group of a live turn stays running until text follows it
            // or the turn ends, so it does not close between two tool calls.
            let isRunning = CodingToolGroups.isRunning(tools) || (isLive && isLastGroup)
            let isExpanded = groupOverrides[key] ?? isRunning
            ToolGroupCard(
                tools: tools,
                isExpanded: isExpanded,
                isRunning: isRunning,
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
