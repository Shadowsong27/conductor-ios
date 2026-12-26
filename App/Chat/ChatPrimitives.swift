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
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .fill(Theme.elevated)
                )
                .opacity(isPending ? 0.6 : 1)
        }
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
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.elevated)
            )
            .disabled(isDisabled)
    }
}

struct ComposerSendButton: View {
    let canSend: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(canSend ? Theme.primary : Theme.mutedForeground)
                .frame(width: 44, height: 44)
        }
        .disabled(!canSend)
        .accessibilityLabel("Send")
    }
}
