import SwiftUI
import UIKit
import ConductorCore

@MainActor
struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .paragraph(let text):
            MessageText(text: text)
        case .heading(let level, let text):
            heading(level: level, text: text)
        case .list(_, let items):
            list(items)
        case .quote(let text):
            quote(text)
        case .table(let header, let alignments, let rows):
            table(header: header, alignments: alignments, rows: rows)
        case .rule:
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        case .code(let language, let text):
            CodeBlockView(language: language, code: text)
        }
    }

    private func heading(level: Int, text: String) -> some View {
        let font: Font
        switch level {
        case 1:
            font = .title3
        case 2:
            font = .headline
        default:
            font = .subheadline
        }
        return InlineMarkdownText(
            text: text,
            font: font.weight(.semibold),
            color: Theme.foreground
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func list(_ items: [MarkdownListItem]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.number.map { "\($0)." } ?? "•")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 24, alignment: .trailing)
                    MessageText(text: item.text)
                }
                .padding(.leading, CGFloat(item.level) * 12)
            }
        }
    }

    private func quote(_ text: String) -> some View {
        InlineMarkdownText(
            text: text,
            font: .body,
            color: Theme.mutedForeground
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 13)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Theme.border)
                .frame(width: 3)
        }
    }

    private func table(
        header: [String],
        alignments: [MarkdownTableAlignment],
        rows: [[String]]
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(header.indices, id: \.self) { column in
                        tableCell(
                            header[column],
                            isHeader: true,
                            alignment: alignment(at: column, in: alignments)
                        )
                    }
                }
                ForEach(rows.indices, id: \.self) { rowIndex in
                    GridRow {
                        ForEach(header.indices, id: \.self) { column in
                            let text = column < rows[rowIndex].count ? rows[rowIndex][column] : ""
                            tableCell(
                                text,
                                isHeader: false,
                                alignment: alignment(at: column, in: alignments)
                            )
                        }
                    }
                }
            }
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
        }
    }

    private func tableCell(
        _ text: String,
        isHeader: Bool,
        alignment: MarkdownTableAlignment
    ) -> some View {
        InlineMarkdownText(
            text: text,
            font: isHeader ? .footnote.weight(.semibold) : .footnote,
            color: Theme.foreground
        )
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: swiftUIAlignment(alignment))
        .gridColumnAlignment(horizontalAlignment(alignment))
        .background(isHeader ? Theme.accent : Color.clear)
        .overlay(
            Rectangle()
                .stroke(Theme.border, lineWidth: 1)
        )
    }

    private func alignment(
        at column: Int,
        in alignments: [MarkdownTableAlignment]
    ) -> MarkdownTableAlignment {
        column < alignments.count ? alignments[column] : .leading
    }

    private func swiftUIAlignment(_ alignment: MarkdownTableAlignment) -> Alignment {
        switch alignment {
        case .leading:
            return .leading
        case .center:
            return .center
        case .trailing:
            return .trailing
        }
    }

    private func horizontalAlignment(_ alignment: MarkdownTableAlignment) -> HorizontalAlignment {
        switch alignment {
        case .leading:
            return .leading
        case .center:
            return .center
        case .trailing:
            return .trailing
        }
    }
}

@MainActor
private struct InlineMarkdownText: View {
    let text: String
    let font: Font
    let color: Color

    var body: some View {
        Text(MessageText.attributedText(text))
            .font(font)
            .foregroundStyle(color)
            .environment(\.openURL, OpenURLAction { url in
                guard let scheme = url.scheme?.lowercased() else {
                    return .handled
                }
                if scheme == "http" || scheme == "https" {
                    return .systemAction
                }
                return .handled
            })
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
                .fill(Theme.code)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
    }
}
