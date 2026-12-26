import SwiftUI
import UIKit
import ConductorCore

@MainActor
struct CodingMessageRow: View {
    let message: CodingMessage
    let rowIndex: Int
    let expandedTools: Set<String>
    let onToggleTool: (String) -> Void

    static func toolKey(id: String, rowIndex: Int, partIndex: Int) -> String {
        id.isEmpty ? "row-\(rowIndex)-part-\(partIndex)" : id
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(message.parts.indices, id: \.self) { index in
                partView(message.parts[index], index: index)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func partView(_ part: CodingPart, index: Int) -> some View {
        switch part {
        case .text(let text):
            textBlocks(text)
        case .tool(let tool):
            let key = Self.toolKey(id: tool.id, rowIndex: rowIndex, partIndex: index)
            ToolCallCard(
                tool: tool,
                isExpanded: expandedTools.contains(key),
                onToggle: { onToggleTool(key) }
            )
        case .compact:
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
            switch blocks[index] {
            case .paragraph(let paragraph):
                MessageText(text: paragraph)
            case .code(let language, let code):
                CodeBlockView(language: language, code: code)
            }
        }
    }
}

@MainActor
private struct CodeBlockView: View {
    let language: String?
    let code: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let language, !language.isEmpty {
                    Text(language)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    UIPasteboard.general.string = code
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Copy code")
            }
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.foreground)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(10)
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
}
