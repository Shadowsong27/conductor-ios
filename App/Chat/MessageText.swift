import Foundation
import SwiftUI

struct MessageText: View {
    let text: String

    var body: some View {
        Text(Self.attributedText(text))
            .font(.body)
            .foregroundStyle(Theme.foreground)
            .frame(maxWidth: .infinity, alignment: .leading)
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

    static func attributedText(_ text: String) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        do {
            return try AttributedString(markdown: text, options: options)
        } catch {
            return AttributedString(text)
        }
    }
}
