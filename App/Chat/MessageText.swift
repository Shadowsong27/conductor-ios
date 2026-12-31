import Foundation
import SwiftUI
import ConductorCore

/// Set by Epic Chat on its transcript: a tapped ticket key (HARN-5397 D10). Nil everywhere else,
/// so Coding chat, Conductor chat and Desk keep their text exactly as before.
private struct TicketKeyActionKey: EnvironmentKey {
    static var defaultValue: ((String) -> Void)? { nil }
}

extension EnvironmentValues {
    var ticketKeyAction: ((String) -> Void)? {
        get { self[TicketKeyActionKey.self] }
        set { self[TicketKeyActionKey.self] = newValue }
    }
}

@MainActor
struct MessageText: View {
    let text: String
    var style: ChatTextStyle = .body
    var color: Color = Theme.foreground
    var weight: Font.Weight? = nil
    var mono: Bool = false
    @ScaledMetric(relativeTo: .footnote) var codeSize: CGFloat = ChatTextStyle.code.size
    @Environment(\.ticketKeyAction) private var ticketKeyAction

    var body: some View {
        let hasTicketKeys = ticketKeyAction != nil
        let source = hasTicketKeys ? TicketKeyLinks.linkify(text) : text
        Text(Self.attributedText(source, codeSize: codeSize, ticketChips: hasTicketKeys))
            .chatFont(style, weight: weight, mono: mono)
            .foregroundStyle(color)
            .environment(\.openURL, OpenURLAction { url in
                if let key = TicketKeyLinks.key(from: url) {
                    ticketKeyAction?(key)
                    return .handled
                }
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
    static func attributedText(
        _ text: String,
        codeSize: CGFloat = ChatTextStyle.code.size,
        ticketChips: Bool = false
    ) -> AttributedString {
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
        if ticketChips {
            let chipRanges = attributed.runs.compactMap { run -> Range<AttributedString.Index>? in
                guard let link = run.link, link.scheme == TicketKeyLinks.scheme else {
                    return nil
                }
                return run.range
            }
            for range in chipRanges {
                attributed[range].font = .system(size: codeSize, design: .monospaced)
                attributed[range].foregroundColor = Theme.primary
                attributed[range].backgroundColor = Theme.primary.opacity(0.13)
            }
        }
        return attributed
    }
}
