import SwiftUI
import ConductorCore

/// Which picker sheet a trigger opens. One `.sheet(item:)` holds both sheets, so they never race.
enum ChatPickerKind: String, Identifiable {
    case model
    case effort

    var id: String {
        rawValue
    }
}

/// The prompt-cache note above a picker sheet on a started chat. A new chat shows none.
enum ChatPickerNote {
    case dropsCache
    case keepsCache

    var text: String {
        switch self {
        case .dropsCache:
            return "Switching model drops the prompt cache on your next message."
        case .keepsCache:
            return "Changing effort keeps the prompt cache. Applies from your next message."
        }
    }

    @MainActor var tint: Color {
        switch self {
        case .dropsCache:
            return Theme.needsYou
        case .keepsCache:
            return Theme.success
        }
    }
}

enum ChatPickerText {
    /// "high" becomes "High", as efforts have always been shown.
    static func effort(_ effort: String) -> String {
        guard let first = effort.first else {
            return effort
        }
        return String(first).uppercased() + effort.dropFirst()
    }
}

struct ChatPickerRow: Identifiable, Equatable {
    let id: String
    let title: String
}

struct ChatPickerGroup: Identifiable, Equatable {
    let id: String
    let heading: String?
    let rows: [ChatPickerRow]
}

/// The button that opens a picker sheet. `.composer` is the 30 pt capsule in the composer toolbar;
/// `.form` is the 42 pt full-width button in New Coding Chat.
struct ChatPickerTrigger: View {
    enum Size {
        case composer
        case form
    }

    let label: String
    let showsLabel: Bool
    let value: String
    var size: Size = .composer
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            switch size {
            case .composer:
                composerBody
            case .form:
                formBody
            }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    private var composerBody: some View {
        HStack(spacing: 5) {
            if showsLabel {
                Text(label)
                    .chatFont(.meta)
                    .foregroundStyle(Theme.mutedForeground)
            }
            Text(value)
                .chatFont(.control, weight: .medium)
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .truncationMode(.middle)
                .layoutPriority(1)
            Image(systemName: "chevron.down")
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Capsule().fill(Theme.background))
        .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var formBody: some View {
        HStack(spacing: 8) {
            Text(label)
                .chatFont(.meta)
                .foregroundStyle(Theme.mutedForeground)
            Text(value)
                .chatFont(.control, weight: .medium)
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(Theme.mutedForeground)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Theme.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
    }
}

/// A picker sheet. One tap picks the row, calls `onPick` and closes the sheet.
struct ChatPickerSheet: View {
    let identifier: String
    let title: String
    let note: ChatPickerNote?
    let groups: [ChatPickerGroup]
    let selectedId: String?
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let note {
                noteBanner(note)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(groups) { group in
                        groupView(group)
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
        .accessibilityIdentifier("chat-picker-\(identifier)")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(title)
                .chatFont(.h2)
                .foregroundStyle(Theme.foreground)
            Spacer(minLength: 8)
            Button("Done") {
                dismiss()
            }
            .chatFont(.control, weight: .semibold)
            .foregroundStyle(Theme.primary)
            .frame(minHeight: 44)
        }
    }

    private func noteBanner(_ note: ChatPickerNote) -> some View {
        Text(note.text)
            .chatFont(.control)
            .foregroundStyle(Theme.foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(note.tint.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(note.tint.opacity(0.45), lineWidth: 1)
            )
    }

    private func groupView(_ group: ChatPickerGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let heading = group.heading {
                Text(heading.uppercased())
                    .chatFont(.badge, weight: .semibold, mono: true)
                    .foregroundStyle(Theme.mutedForeground)
            }
            ForEach(group.rows) { row in
                rowButton(row)
            }
        }
    }

    private func rowButton(_ row: ChatPickerRow) -> some View {
        let isSelected = row.id == selectedId
        return Button {
            onPick(row.id)
            dismiss()
        } label: {
            HStack(spacing: 10) {
                Text(row.title)
                    .chatFont(.body, weight: .medium)
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Theme.primary.opacity(0.12) : Theme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(isSelected ? Theme.primary : Theme.border, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
