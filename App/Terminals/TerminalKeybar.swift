import SwiftUI
import UIKit
import ConductorCore

@MainActor
struct TerminalKeybar: View {
    @ObservedObject var model: TerminalScreenModel
    @State private var composerText = ""
    @State private var isComposerOpen = false
    @FocusState private var isComposerFocused: Bool

    private static let keys: [TerminalKey] = [
        .escape,
        .tab,
        .controlC,
        .controlL,
        .up,
        .down,
    ]

    var body: some View {
        VStack(spacing: 0) {
            if isComposerOpen {
                composer
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
            }
            keyRow
        }
        .background(Theme.sidebar.ignoresSafeArea(edges: .bottom))
    }

    private var keyRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Self.keys, id: \.self) { key in
                    keyButton(
                        title: keyTitle(key),
                        key: key,
                        primary: false,
                        accessibilityLabel: keyAccessibilityLabel(key)
                    )
                }
                Button {
                    toggleComposer()
                } label: {
                    keyLabel(title: "Prompt", primary: false)
                }
                .buttonStyle(.plain)
                .disabled(!model.isLive && !isComposerOpen)
                .accessibilityLabel("Prompt")
                keyButton(
                    title: "↵",
                    key: .enter,
                    primary: true,
                    accessibilityLabel: "Return"
                )
            }
            .padding(.horizontal, 6)
            .frame(height: 44)
        }
        .frame(height: 44)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextEditor(text: $composerText)
                .font(.system(size: 16))
                .foregroundStyle(Theme.foreground)
                .tint(Theme.primary)
                .scrollContentBackground(.hidden)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isComposerFocused)
                .padding(6)
                .frame(height: composerHeight)
                .background(
                    RoundedRectangle(
                        cornerRadius: Theme.controlCornerRadius,
                        style: .continuous
                    )
                    .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(
                        cornerRadius: Theme.controlCornerRadius,
                        style: .continuous
                    )
                    .strokeBorder(Theme.border, lineWidth: 1)
                )
            HStack(spacing: 12) {
                Button("Clear") {
                    composerText = ""
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.foreground)
                .frame(minHeight: 44)
                .disabled(composerText.isEmpty)
                Spacer(minLength: 0)
                Button {
                    if model.sendComposer(composerText) {
                        composerText = ""
                    }
                } label: {
                    Text("Send")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primaryForeground)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
                .disabled(!model.isLive || composerText.isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.sidebar)
    }

    private var composerHeight: CGFloat {
        let lines = max(2, min(6, composerText.components(separatedBy: "\n").count))
        return CGFloat(lines) * 22 + 16
    }

    private func keyButton(
        title: String,
        key: TerminalKey,
        primary: Bool,
        accessibilityLabel: String
    ) -> some View {
        Button {
            if model.sendKey(key) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        } label: {
            keyLabel(title: title, primary: primary)
        }
        .buttonStyle(.plain)
        .disabled(!model.isLive)
        .accessibilityLabel(accessibilityLabel)
    }

    private func keyLabel(title: String, primary: Bool) -> some View {
        Text(title)
            .font(.system(.subheadline, design: .monospaced).weight(.medium))
            .foregroundStyle(keyForeground(primary: primary))
            .frame(minWidth: 44, minHeight: 44)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(
                    cornerRadius: Theme.controlCornerRadius,
                    style: .continuous
                )
                .fill(keyBackground(primary: primary))
            )
            .contentShape(Rectangle())
    }

    private func keyForeground(primary: Bool) -> Color {
        if primary {
            return model.isLive ? Theme.primaryForeground : Theme.mutedForeground
        }
        return model.isLive ? Theme.foreground : Theme.mutedForeground
    }

    private func keyBackground(primary: Bool) -> Color {
        guard primary else {
            return Color.clear
        }
        return model.isLive ? Theme.primary : Theme.accent
    }

    private func keyTitle(_ key: TerminalKey) -> String {
        switch key {
        case .escape:
            return "Esc"
        case .tab:
            return "Tab"
        case .controlC:
            return "^C"
        case .controlL:
            return "^L"
        case .up:
            return "↑"
        case .down:
            return "↓"
        case .enter:
            return "↵"
        }
    }

    private func keyAccessibilityLabel(_ key: TerminalKey) -> String {
        switch key {
        case .escape:
            return "Escape"
        case .tab:
            return "Tab"
        case .controlC:
            return "Control C"
        case .controlL:
            return "Control L"
        case .up:
            return "Arrow up"
        case .down:
            return "Arrow down"
        case .enter:
            return "Return"
        }
    }

    private func toggleComposer() {
        if isComposerOpen {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            isComposerOpen = false
            isComposerFocused = false
            return
        }
        guard model.isLive else {
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isComposerOpen = true
        DispatchQueue.main.async {
            isComposerFocused = true
        }
    }
}
