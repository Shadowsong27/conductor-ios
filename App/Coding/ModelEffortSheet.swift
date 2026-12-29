import SwiftUI
import ConductorCore

extension CodingHarness {
    var displayName: String {
        switch self {
        case .claude:
            return "Claude Code"
        case .agy:
            return "Antigravity"
        case .codex:
            return "Codex"
        case .unknown(let raw):
            return raw
        }
    }
}

@MainActor
struct ModelEffortSheet: View {
    let models: [CodingModelOption]
    let selectedModel: String
    let selectedEffort: String
    let onSelectModel: (String) -> Void
    let onSelectEffort: (String) -> Void
    var harnesses: [CodingHarnessOption] = []
    var selectedHarness: CodingHarness? = nil
    var onSelectHarness: ((CodingHarness) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private var efforts: [String] {
        models.first { $0.model == selectedModel }?.efforts ?? []
    }

    private var effortBinding: Binding<String> {
        Binding(
            get: { selectedEffort },
            set: { onSelectEffort($0) }
        )
    }

    private var harnessChoices: [CodingHarness] {
        var seen = Set<CodingHarness>()
        var choices: [CodingHarness] = []
        for option in harnesses where option.chatReady {
            if seen.insert(option.harness).inserted {
                choices.append(option.harness)
            }
        }
        return choices
    }

    private var harnessBinding: Binding<CodingHarness> {
        Binding(
            get: { selectedHarness ?? harnessChoices.first ?? .unknown("") },
            set: { onSelectHarness?($0) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !harnessChoices.isEmpty {
                        Text("Harness")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                        SegmentedSwitcher(
                            options: harnessChoices,
                            selection: harnessBinding,
                            title: { $0.displayName },
                            size: .compact,
                            horizontalInset: 0
                        )
                    }
                    ForEach(models, id: \.model) { option in
                        modelCard(option)
                    }
                    if !efforts.isEmpty {
                        Text("Effort")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                            .padding(.top, 4)
                        SegmentedSwitcher(
                            options: efforts,
                            selection: effortBinding,
                            title: displayEffort,
                            horizontalInset: 0
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.popover.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Model & Effort")
                .font(.headline)
                .foregroundStyle(Theme.foreground)
            Spacer(minLength: 8)
            Button("Done") {
                dismiss()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.primary)
            .frame(minHeight: 44)
        }
    }

    private func modelCard(_ option: CodingModelOption) -> some View {
        let isSelected = option.model == selectedModel
        let subtitle = option.efforts.isEmpty
            ? "No effort setting"
            : option.efforts.joined(separator: " · ")
        return Button {
            onSelectModel(option.model)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(option.model)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.card)
                    if isSelected {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.primary.opacity(0.10))
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Theme.primary : Theme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func displayEffort(_ effort: String) -> String {
        guard let first = effort.first else {
            return effort
        }
        return String(first).uppercased() + effort.dropFirst()
    }
}
