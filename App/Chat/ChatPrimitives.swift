import SwiftUI

struct UserMessageBubble: View {
    enum Style {
        case tinted
        case filled
    }

    let text: String
    var isPending: Bool = false
    var style: Style = .tinted

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 48)
            Text(text)
                .font(.body)
                .foregroundStyle(style == .filled ? Theme.primaryForeground : Theme.foreground)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    bubbleShape.fill(
                        style == .filled ? Theme.primary : Theme.userBubbleBackground
                    )
                )
                .overlay(
                    bubbleShape.strokeBorder(
                        style == .filled ? Theme.primary : Theme.userBubbleBorder,
                        lineWidth: 1
                    )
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
    var cornerRadius: CGFloat = 14

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .font(.system(size: 16))
            .lineLimit(1...6)
            .textFieldStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .disabled(isDisabled)
    }
}

@MainActor
struct ContextRing: View {
    let fraction: Double
    var size: CGFloat = 15

    private var lineWidth: CGFloat {
        max(1.5, size * 0.16)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.border, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(
                    Theme.primary,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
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
