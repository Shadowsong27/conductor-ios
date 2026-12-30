import SwiftUI
import ConductorCore

enum CodingChatSheetMode: String, CaseIterable, Hashable, Identifiable {
    case new
    case existing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .new:
            return "New"
        case .existing:
            return "Existing"
        }
    }
}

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
    let onOpenExisting: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mode: CodingChatSheetMode
    @StateObject private var resumeModel: ResumeExistingModel
    @State private var draft = CodingChatDraft()
    @State private var workspaceKind: CodingWorkspaceKind = .repository
    @State private var selectedRepoId: String?
    @State private var folderPath = ""
    @State private var errorMessage: String?
    @State private var isCreating = false
    @State private var pickerKind: ChatPickerKind?

    private let harnesses: [CodingHarness] = [.claude, .agy, .codex]

    init(
        model: CodingChatsModel,
        credentials: ServerCredentials,
        transport: HTTPTransport,
        initialMode: CodingChatSheetMode = .new,
        onCreated: @escaping (CodingChatSummary) -> Void,
        onOpenExisting: @escaping (String, String) -> Void
    ) {
        self._model = ObservedObject(wrappedValue: model)
        self._mode = State(initialValue: initialMode)
        self._resumeModel = StateObject(
            wrappedValue: ResumeExistingModel(credentials: credentials, transport: transport)
        )
        self.onCreated = onCreated
        self.onOpenExisting = onOpenExisting
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SegmentedSwitcher(
                    options: CodingChatSheetMode.allCases,
                    selection: $mode,
                    title: { $0.title }
                )
                .disabled(isCreating || resumeModel.isResuming)
                .background(Theme.popover)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Theme.border)
                        .frame(height: 1)
                }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                footer
            }
            .background(Theme.popover.ignoresSafeArea())
            .navigationTitle("Coding Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isCreating || resumeModel.isResuming)
                }
            }
            .task(id: mode) {
                if mode == .new {
                    await loadInitialData()
                }
            }
            .onChange(of: model.state.options) { _, _ in
                syncOptions()
            }
        }
        .interactiveDismissDisabled(isCreating || resumeModel.isResuming)
        .sheet(item: $pickerKind) { kind in
            pickerView(kind)
        }
    }

    /// New chats show no cache note: there is no prompt cache yet.
    @ViewBuilder
    private func pickerView(_ kind: ChatPickerKind) -> some View {
        switch kind {
        case .model:
            ChatPickerSheet(
                identifier: "model",
                title: "Model",
                note: nil,
                groups: [
                    ChatPickerGroup(
                        id: "models",
                        heading: nil,
                        rows: modelsForHarness.map { ChatPickerRow(id: $0.model, title: $0.model) }
                    ),
                ],
                selectedId: draft.model,
                onPick: { draft.selectModel($0) }
            )
        case .effort:
            ChatPickerSheet(
                identifier: "effort",
                title: "Effort",
                note: nil,
                groups: [
                    ChatPickerGroup(
                        id: "efforts",
                        heading: nil,
                        rows: draftEfforts.map { ChatPickerRow(id: $0, title: ChatPickerText.effort($0)) }
                    ),
                ],
                selectedId: draft.effort,
                onPick: { draft.selectEffort($0) }
            )
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .new:
            newBody
        case .existing:
            ResumeExistingView(model: resumeModel)
        }
    }

    private var newBody: some View {
        Form {
            if let errorMessage {
                Section {
                    InlineErrorLine(text: errorMessage)
                        .listRowBackground(Theme.card)
                }
            }
            toolSection
            workspaceSection
            modelSection
            labelSection
        }
        .scrollContentBackground(.hidden)
        .background(Theme.popover.ignoresSafeArea())
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
            Button {
                footerAction()
            } label: {
                HStack(spacing: 6) {
                    if isBusy {
                        ProgressView()
                            .tint(Theme.primaryForeground)
                    } else {
                        Text(footerTitle)
                    }
                }
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.primaryForeground)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(
                    RoundedRectangle(cornerRadius: Theme.controlCornerRadius, style: .continuous)
                        .fill(Theme.primary)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!footerEnabled)
            .opacity(footerEnabled ? 1 : 0.45)
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 16)
        }
        .background(Theme.sidebar)
    }

    private var isBusy: Bool {
        isCreating || resumeModel.isResuming
    }

    private var footerTitle: String {
        switch mode {
        case .new:
            return "Start New Coding Chat"
        case .existing:
            return resumeModel.buttonText
        }
    }

    private var footerEnabled: Bool {
        switch mode {
        case .new:
            return draft.request != nil && draft.harnessReady && !isBusy
        case .existing:
            return resumeModel.canResume && !isBusy
        }
    }

    private func footerAction() {
        switch mode {
        case .new:
            start()
        case .existing:
            Task { @MainActor in
                guard let outcome = await resumeModel.resume(using: model) else {
                    return
                }
                dismiss()
                switch outcome {
                case .created(let summary):
                    onCreated(summary)
                case .existing(let chatId, let title):
                    onOpenExisting(chatId, title)
                }
            }
        }
    }

    private var modelsForHarness: [CodingModelOption] {
        model.state.options?.option(for: draft.harness)?.models ?? []
    }

    private var toolSection: some View {
        Section("Tool") {
            ForEach(harnesses, id: \.self) { harness in
                harnessRow(harness)
            }
        }
    }

    private func harnessRow(_ harness: CodingHarness) -> some View {
        let ready = draft.isHarnessReady(harness)
        return Button {
            selectHarness(harness)
        } label: {
            HStack(spacing: 8) {
                Text(harness.displayName)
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
        .listRowBackground(Theme.card)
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
            .listRowBackground(Theme.card)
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
                .listRowBackground(Theme.card)
                .disabled(isCreating)

                Toggle(
                    "Worktree",
                    isOn: Binding(
                        get: { draft.worktree },
                        set: { draft.worktree = $0 }
                    )
                )
                .listRowBackground(Theme.card)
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
                .listRowBackground(Theme.card)
            }
        } header: {
            Text("Workspace")
        } footer: {
            if let reposError = model.state.reposError {
                InlineErrorLine(text: reposError)
            }
        }
    }

    private var draftEfforts: [String] {
        modelsForHarness.first { $0.model == draft.model }?.efforts ?? []
    }

    private var modelSection: some View {
        let options = modelsForHarness
        return Section("Model & Effort") {
            if options.isEmpty {
                Text("The server picks the model. You can change it in the chat.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowBackground(Theme.card)
            } else {
                HStack(spacing: 8) {
                    ChatPickerTrigger(
                        label: "Model",
                        showsLabel: true,
                        value: draft.model.isEmpty ? "Model" : draft.model,
                        size: .form,
                        isEnabled: !isCreating
                    ) {
                        pickerKind = .model
                    }
                    .frame(maxWidth: .infinity)
                    if !draftEfforts.isEmpty {
                        ChatPickerTrigger(
                            label: "Effort",
                            showsLabel: true,
                            value: draft.effort.isEmpty ? "Choose" : ChatPickerText.effort(draft.effort),
                            size: .form,
                            isEnabled: !isCreating
                        ) {
                            pickerKind = .effort
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .listRowBackground(Theme.card)
            }
        }
    }

    private var labelSection: some View {
        Section("Label") {
            TextField("Label", text: $draft.label)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(isCreating)
                .listRowBackground(Theme.card)
        }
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
        await model.loadOptions(forceRefresh: true)
        syncOptions()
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
