import SwiftUI

struct UserMessageBubble: View {
    let text: String
    var isPending: Bool = false

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 48)
            Text(text)
                .font(.body)
                .foregroundStyle(Theme.foreground)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    bubbleShape.fill(Theme.userBubbleBackground)
                )
                .overlay(
                    bubbleShape.strokeBorder(Theme.userBubbleBorder, lineWidth: 1)
                )
                .opacity(isPending ? 0.6 : 1)
        }
    }

    private var bubbleShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 14,
            bottomLeadingRadius: 14,
            bottomTrailingRadius: 4,
            topTrailingRadius: 14,
            style: .continuous
        )
    }
}

struct ComposerTextField: View {
    let placeholder: String
    @Binding var text: String
    var isDisabled: Bool = false

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .font(.system(size: 16))
            .lineLimit(1...6)
            .textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .disabled(isDisabled)
    }
}

struct ComposerSendButton: View {
    let canSend: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(canSend ? Theme.primaryForeground : Theme.mutedForeground)
                .frame(width: 34, height: 34)
                .background(Circle().fill(canSend ? Theme.primary : Theme.accent))
                .frame(width: 44, height: 44)
        }
        .disabled(!canSend)
        .accessibilityLabel("Send")
    }
}
