import SwiftUI
import ConductorCore

@MainActor
struct NewSessionSheet: View {
    @ObservedObject var model: SessionInboxModel
    let onCreated: (TerminalRecord) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var preset: TerminalPreset = .claude
    @State private var label = ""
    @State private var cwd = ""
    @State private var errorMessage: String?
    @State private var isStarting = false
    @State private var startTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Section {
                        InlineErrorLine(text: errorMessage)
                            .listRowBackground(Theme.card)
                    }
                }

                Section("Tool") {
                    Picker("Tool", selection: $preset) {
                        ForEach(TerminalPreset.creatable, id: \.self) { item in
                            Text(displayName(for: item))
                                .tag(item)
                        }
                    }
                    .listRowBackground(Theme.elevated)
                    .disabled(isStarting)
                }

                Section("Label") {
                    TextField("Label", text: $label)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isStarting)
                        .listRowBackground(Theme.elevated)
                }

                Section {
                    TextField("/absolute/folder", text: $cwd)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(isStarting)
                        .listRowBackground(Theme.elevated)
                } header: {
                    Text("Folder")
                } footer: {
                    Text("Home folder when empty")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("New Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isStarting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isStarting {
                        ProgressView()
                    } else {
                        Button("Start") {
                            start()
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(isStarting)
    }

    private func displayName(for preset: TerminalPreset) -> String {
        switch preset {
        case .claude:
            return "Claude Code"
        case .agy:
            return "Antigravity"
        case .codex:
            return "Codex"
        case .pi:
            return "Pi Agent"
        case .shell:
            return "Shell"
        case .unrecognized(let raw):
            return raw
        }
    }

    private func start() {
        startTask?.cancel()
        errorMessage = nil
        isStarting = true
        let selectedPreset = preset
        let selectedLabel = label
        let selectedCwd = cwd
        startTask = Task { @MainActor in
            do {
                let record = try await model.create(
                    preset: selectedPreset,
                    label: selectedLabel,
                    cwd: selectedCwd
                )
                guard !Task.isCancelled else {
                    return
                }
                isStarting = false
                dismiss()
                onCreated(record)
            } catch is CancellationError {
                guard !Task.isCancelled else {
                    return
                }
                isStarting = false
            } catch {
                guard !Task.isCancelled else {
                    return
                }
                isStarting = false
                errorMessage = AppSessionCore.message(for: error)
            }
        }
    }
}
