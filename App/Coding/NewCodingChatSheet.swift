import SwiftUI
import ConductorCore

private enum CodingWorkspaceKind: String, CaseIterable {
    case repository
    case newFolder
    case folder

    var title: String {
        switch self {
        case .repository:
            return "Repository"
        case .newFolder:
            return "New folder"
        case .folder:
            return "Existing folder"
        }
    }
}

@MainActor
struct NewCodingChatSheet: View {
    @ObservedObject var model: CodingChatsModel
    let onCreated: (CodingChatSummary) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft = CodingChatDraft()
    @State private var workspaceKind: CodingWorkspaceKind = .repository
    @State private var selectedRepoId: String?
    @State private var folderPath = ""
    @State private var errorMessage: String?
    @State private var isCreating = false

    private let harnesses: [CodingHarness] = [.claude, .agy, .codex]

    init(model: CodingChatsModel, onCreated: @escaping (CodingChatSummary) -> Void) {
        self._model = ObservedObject(wrappedValue: model)
        self.onCreated = onCreated
    }

    var body: some View {
        NavigationStack {
            Form {
                if let errorMessage {
                    Section {
                        InlineErrorLine(text: errorMessage)
                            .listRowBackground(Theme.card)
                    }
                }
                toolSection
                workspaceSection
                modeSection
                modelSection
                labelSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("New Coding Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("Start") {
                            start()
                        }
                        .disabled(draft.request == nil || !isChatReady(draft.harness))
                    }
                }
            }
            .task {
                await loadInitialData()
            }
            .onChange(of: model.state.options) { _, _ in
                syncOptions()
            }
        }
        .interactiveDismissDisabled(isCreating)
    }

    private var toolSection: some View {
        Section("Tool") {
            ForEach(harnesses, id: \.self) { harness in
                harnessRow(harness)
            }
        }
    }

    private func harnessRow(_ harness: CodingHarness) -> some View {
        let ready = isChatReady(harness)
        return Button {
            selectHarness(harness)
        } label: {
            HStack(spacing: 8) {
                Text(harnessTitle(harness))
                    .foregroundStyle(ready ? Theme.foreground : Theme.mutedForeground)
                Spacer(minLength: 8)
                if !ready {
                    Text("not ready")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                } else if draft.harness == harness {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Theme.primary)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!ready || isCreating)
        .listRowBackground(Theme.elevated)
    }

    private var workspaceSection: some View {
        Section {
            Picker(
                "Workspace",
                selection: Binding(
                    get: { workspaceKind },
                    set: { selectWorkspaceKind($0) }
                )
            ) {
                ForEach(CodingWorkspaceKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .listRowBackground(Theme.elevated)
            .disabled(isCreating)

            switch workspaceKind {
            case .repository:
                Picker(
                    "Repository",
                    selection: Binding(
                        get: { selectedRepoId },
                        set: { newValue in
                            selectedRepoId = newValue
                            draft.workspace = .repository(id: newValue)
                        }
                    )
                ) {
                    Text("Select a repository").tag(nil as String?)
                    ForEach(model.state.repos, id: \.id) { repo in
                        Text("\(repo.org)/\(repo.name)").tag(Optional(repo.id))
                    }
                }
                .listRowBackground(Theme.elevated)
                .disabled(isCreating)

                Toggle(
                    "Worktree",
                    isOn: Binding(
                        get: { draft.worktree },
                        set: { draft.worktree = $0 }
                    )
                )
                .listRowBackground(Theme.elevated)
                .disabled(isCreating)
            case .newFolder:
                EmptyView()
            case .folder:
                TextField(
                    "/absolute/folder",
                    text: Binding(
                        get: { folderPath },
                        set: { newValue in
                            folderPath = newValue
                            draft.workspace = .folder(path: newValue)
                        }
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(isCreating)
                .listRowBackground(Theme.elevated)
            }
        } header: {
            Text("Workspace")
        } footer: {
            if let reposError = model.state.reposError {
                InlineErrorLine(text: reposError)
            }
        }
    }

    private var modeSection: some View {
        Section {
            Picker(
                "Mode",
                selection: Binding(
                    get: { draft.buildAvailable ? draft.mode : .plan },
                    set: { draft.mode = $0 }
                )
            ) {
                Text("Plan").tag(CodingMode.plan)
                Text("Build").tag(CodingMode.build)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Theme.elevated)
            .disabled(!draft.buildAvailable || isCreating)
        } header: {
            Text("Mode")
        } footer: {
            if !draft.buildAvailable {
                Text("Build needs a worktree.")
            }
        }
    }

    private var modelSection: some View {
        let options = model.state.options?.option(for: draft.harness)?.models ?? []
        let efforts = options.first { $0.model == draft.model }?.efforts ?? []
        return Section("Model and effort") {
            if options.isEmpty {
                Text("The server picks the model. You can change it in the chat.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowBackground(Theme.elevated)
            } else {
                Picker(
                    "Model",
                    selection: Binding(
                        get: { draft.model },
                        set: { draft.selectModel($0) }
                    )
                ) {
                    ForEach(options, id: \.model) { option in
                        Text(option.model).tag(option.model)
                    }
                }
                .listRowBackground(Theme.elevated)
                .disabled(isCreating)

                if !efforts.isEmpty {
                    Picker(
                        "Effort",
                        selection: Binding(
                            get: { draft.effort },
                            set: { draft.selectEffort($0) }
                        )
                    ) {
                        ForEach(efforts, id: \.self) { effort in
                            Text(effort).tag(effort)
                        }
                    }
                    .listRowBackground(Theme.elevated)
                    .disabled(isCreating)
                }
            }
        }
    }

    private var labelSection: some View {
        Section("Label") {
            TextField("Label", text: $draft.label)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(isCreating)
                .listRowBackground(Theme.elevated)
        }
    }

    private func harnessTitle(_ harness: CodingHarness) -> String {
        switch harness {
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

    private func isChatReady(_ harness: CodingHarness) -> Bool {
        guard let options = model.state.options else {
            return true
        }
        guard let option = options.option(for: harness) else {
            return false
        }
        return option.chatReady
    }

    private func selectHarness(_ harness: CodingHarness) {
        draft.selectHarness(harness)
        syncModelSelection()
    }

    private func selectWorkspaceKind(_ kind: CodingWorkspaceKind) {
        workspaceKind = kind
        switch kind {
        case .repository:
            draft.selectWorkspace(.repository(id: selectedRepoId))
        case .newFolder:
            draft.selectWorkspace(.newFolder)
        case .folder:
            draft.selectWorkspace(.folder(path: folderPath))
        }
    }

    private func syncOptions() {
        draft.options = model.state.options
        draft.selectReadyHarnessIfNeeded()
        syncModelSelection()
    }

    private func syncModelSelection() {
        let models = model.state.options?.option(for: draft.harness)?.models ?? []
        guard !models.isEmpty else {
            return
        }
        if !models.contains(where: { $0.model == draft.model }) {
            draft.selectModel(models[0].model)
        }
    }

    private func loadInitialData() async {
        syncOptions()
        if let first = model.state.chats.first {
            await model.loadOptions(chatId: first.id, forceRefresh: true)
            syncOptions()
        }
        await model.loadRepos()
        syncOptions()
    }

    private func start() {
        guard let request = draft.request, !isCreating else {
            return
        }
        errorMessage = nil
        isCreating = true
        Task { @MainActor in
            let created = await model.create(request)
            isCreating = false
            if let created {
                dismiss()
                onCreated(created)
            } else {
                errorMessage = model.state.error
            }
        }
    }
}
