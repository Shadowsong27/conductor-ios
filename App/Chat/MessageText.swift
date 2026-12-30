import Foundation
import SwiftUI

@MainActor
struct MessageText: View {
    let text: String
    var style: ChatTextStyle = .body
    var color: Color = Theme.foreground
    var weight: Font.Weight? = nil
    var mono: Bool = false
    @ScaledMetric(relativeTo: .footnote) var codeSize: CGFloat = ChatTextStyle.code.size

    var body: some View {
        Text(Self.attributedText(text, codeSize: codeSize))
            .chatFont(style, weight: weight, mono: mono)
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

    @MainActor
    static func attributedText(_ text: String, codeSize: CGFloat = ChatTextStyle.code.size) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        var attributed: AttributedString
        do {
            attributed = try AttributedString(markdown: text, options: options)
        } catch {
            attributed = AttributedString(text)
        }
        let codeRanges = attributed.runs.compactMap { run -> Range<AttributedString.Index>? in
            guard let intent = run.inlinePresentationIntent, intent.contains(.code) else {
                return nil
            }
            return run.range
        }
        for range in codeRanges {
            attributed[range].font = .system(size: codeSize, design: .monospaced)
            attributed[range].backgroundColor = Theme.code
        }
        return attributed
    }
}
