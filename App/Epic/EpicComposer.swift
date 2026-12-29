import SwiftUI
import ConductorCore

@MainActor
struct EpicComposer: View {
    @FocusState.Binding var composerFocused: Bool

    let pick: EpicChatPick
    let options: CodingChatOptions?
    let text: String
    let placeholder: String
    let canSend: Bool
    let isRunning: Bool
    let isStopping: Bool
    let onChangeText: (String) -> Void
    let onSend: () -> Void
    let onStop: () -> Void
    let onModel: () -> Void

    private var hasOptions: Bool {
        guard let options else {
            return false
        }
        return options.harnesses.contains { $0.chatReady }
    }

    private var modelLabel: String {
        let parts = [pick.harness, pick.model, pick.effort].compactMap { value -> String? in
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty
            else {
                return nil
            }
            return trimmed
        }
        return parts.isEmpty ? "Model" : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                modelButton
                Spacer(minLength: 4)
                if composerFocused {
                    hideKeyboardButton
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                ComposerTextField(
                    placeholder: placeholder,
                    text: Binding(
                        get: { text },
                        set: { onChangeText($0) }
                    ),
                    isDisabled: false,
                    cornerRadius: 18
                )
                .focused($composerFocused)
                .accessibilityIdentifier("epic-composer")
                if isRunning {
                    stopButton
                }
                ComposerSendButton(canSend: canSend) {
                    onSend()
                }
            }
        }
    }

    private var modelButton: some View {
        Button(action: onModel) {
            HStack(spacing: 5) {
                Text(modelLabel)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground)
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 24)
            .background(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .fill(Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!hasOptions)
        .accessibilityLabel("Model and effort")
    }

    private var hideKeyboardButton: some View {
        Button {
            composerFocused = false
        } label: {
            Label("Hide keyboard", systemImage: "keyboard.chevron.compact.down")
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide keyboard")
    }

    private var stopButton: some View {
        Button(action: onStop) {
            Image(systemName: "stop.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.background)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.destructive))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .disabled(isStopping)
        .accessibilityLabel("Stop")
    }
}
