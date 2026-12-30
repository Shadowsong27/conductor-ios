import Foundation
import SwiftUI
import ConductorCore

private struct CodingScrollTrigger: Equatable {
    let messageCount: Int
    let pendingText: String?
    let running: Bool
    let livePartCount: Int
    let liveTextLength: Int
}

@MainActor
struct CodingChatThreadView: View {
    @StateObject private var model: CodingChatThreadModel
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var composerFocused: Bool
    @State private var disclosure = ToolDisclosure()
    @State private var terminalRoute: TerminalRoute?
    @State private var pickerKind: ChatPickerKind?
    @State private var showContextSheet = false
    @State private var isVisible = false
    @State private var isAtBottom = true
    private let title: String
    private let store: CredentialStore
    private let transport: HTTPTransport

    init(
        chatId: String,
        title: String,
        credentials: ServerCredentials,
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport,
        onMarkSeen: @escaping @MainActor (String, Date?) -> Void
    ) {
        self.store = store
        self.transport = transport
        _model = StateObject(
            wrappedValue: CodingChatThreadModel(
                chatId: chatId,
                credentials: credentials,
                transport: transport,
                onMarkSeen: onMarkSeen
            )
        )
        self.title = title
    }

    var body: some View {
        content
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(displayedTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let subtitle = resumedSubtitle {
                    ToolbarItem(placement: .principal) {
                        VStack(spacing: 0) {
                            Text(displayedTitle)
                                .chatFont(.h2)
                                .foregroundStyle(Theme.foreground)
                                .lineLimit(1)
                            Text(subtitle)
                                .chatFont(.badge)
                                .foregroundStyle(Theme.mutedForeground)
                                .lineLimit(1)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let percent = model.state.chat?.usage?.contextPercent {
                        contextPill(percent)
                    }
                    terminalButton
                }
            }
            .toolbar(.hidden, for: .tabBar)
            .task {
                await model.activate()
            }
            .onAppear {
                isVisible = true
            }
            .onDisappear {
                isVisible = false
                model.deactivate()
            }
            .onChange(of: scenePhase) { _, newPhase in
                handleScenePhase(newPhase)
            }
            .onChange(of: model.state.openedTerminal) { _, record in
                guard let record else {
                    return
                }
                terminalRoute = TerminalRoute(
                    target: .conductor(id: record.id),
                    title: record.label ?? record.tmuxSession,
                    initialMode: .fit,
                    isConductor: true
                )
                model.clearOpenedTerminal()
            }
            .navigationDestination(item: $terminalRoute) { route in
                TerminalScreen(route: route, store: store, transport: transport)
            }
            .sheet(isPresented: $showContextSheet) {
                CodingContextSheet(model: model)
            }
            .sheet(item: $pickerKind) { kind in
                pickerView(kind)
            }
    }

    private func contextPill(_ percent: Int) -> some View {
        Button {
            showContextSheet = true
        } label: {
            HStack(spacing: 6) {
                ContextRing(fraction: model.state.chat?.usage?.contextFraction ?? 0)
                Text("\(percent)%")
                    .chatFont(.meta, weight: .semibold, mono: true)
                    .foregroundStyle(Theme.foreground)
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(
                Capsule()
                    .fill(Theme.card)
            )
            .overlay(
                Capsule()
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Context")
    }

    private var terminalButton: some View {
        Button {
            Task { @MainActor in
                await model.openTerminal()
            }
        } label: {
            Image(systemName: "terminal")
        }
        .accessibilityLabel("Open in Terminal")
        .disabled(!canOpenTerminal)
    }

    private var canOpenTerminal: Bool {
        guard let chat = model.state.chat else {
            return false
        }
        return chat.sessionId != nil
            && chat.status != .closed
            && !model.state.hasTurnRunning
            && !model.isOpeningTerminal
    }

    private var displayedTitle: String {
        if resumedSubtitle != nil,
           let label = model.state.chat?.label,
           !label.isEmpty
        {
            return label
        }
        return title
    }

    private var resumedSubtitle: String? {
        guard model.state.messages.contains(where: { $0.imported }),
              let sessionId = model.state.chat?.sessionId,
              !sessionId.isEmpty
        else {
            return nil
        }
        let harness = model.state.chat?.harness.rawValue ?? ""
        let shortId = String(sessionId.prefix(8))
        let cwd = model.state.chat?.cwd ?? ""
        let folder = URL(fileURLWithPath: cwd).lastPathComponent
        var parts: [String] = []
        if !harness.isEmpty {
            parts.append(harness)
        }
        parts.append("external \(shortId)")
        if !folder.isEmpty {
            parts.append(folder)
        }
        return parts.joined(separator: " · ")
    }

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            model.deactivate()
        case .inactive:
            model.deactivate()
        case .active:
            guard isVisible else {
                return
            }
            Task { @MainActor in
                await model.wake()
            }
        @unknown default:
            break
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.state.chat == nil {
            if let error = model.state.error, !model.state.isLoading {
                firstLoadError(error)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            VStack(spacing: 0) {
                transcript
                composer
            }
        }
    }

    private func firstLoadError(_ error: String) -> some View {
        VStack(spacing: 12) {
            InlineErrorLine(text: error, alignment: .center)
                .multilineTextAlignment(.center)
            Button("Try again") {
                Task { @MainActor in
                    await model.reload()
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.primary)
            .disabled(model.state.isLoading)
            .frame(minHeight: 44)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var scrollTrigger: CodingScrollTrigger {
        let live = model.state.liveTurn
        let textLength = live?.parts.reduce(into: 0) { total, part in
            if case .text(let text) = part {
                total += text.count
            }
        } ?? 0
        return CodingScrollTrigger(
            messageCount: model.state.messages.count,
            pendingText: model.state.pendingText,
            running: model.state.hasTurnRunning,
            livePartCount: live?.parts.count ?? 0,
            liveTextLength: textLength
        )
    }

    private var transcript: some View {
        let markers = ImportedHistory.markers(model.state.messages)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.state.messages.indices, id: \.self) { index in
                        if let start = markers.importedStart, index == start {
                            HistoryDivider(
                                text: "Imported external history · \(markers.importedCount) messages"
                            )
                        }
                        if let resumedAt = markers.resumedAt, index == resumedAt {
                            HistoryDivider(text: "Resumed in Conductor Coding Chat")
                        }
                        storedRow(index: index)
                    }
                    if let pending = model.state.pendingText {
                        UserMessageBubble(text: pending)
                    }
                    if let live = model.state.liveTurn, !live.parts.isEmpty {
                        CodingMessageRow(
                            message: live.message,
                            rowIndex: model.state.messages.count + 1,
                            disclosure: disclosure,
                            isLive: !live.isEnded,
                            onToggleTool: { key in
                                disclosure.toggleTool(key)
                            },
                            onToggleGroup: { key in
                                disclosure.toggleGroup(key)
                            }
                        )
                    }
                    if model.state.hasTurnRunning {
                        CodingStatusRow(
                            live: model.state.liveTurn,
                            startedAt: model.state.turnStartedAt
                        )
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("coding-chat-bottom")
                        .onAppear { isAtBottom = true }
                        .onDisappear { isAtBottom = false }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { composerFocused = false })
            .accessibilityIdentifier("coding-transcript")
            .onAppear {
                proxy.scrollTo("coding-chat-bottom", anchor: .bottom)
            }
            .onChange(of: model.state.pendingText != nil) { wasPending, isPending in
                guard isPending, !wasPending else {
                    return
                }
                withAnimation {
                    proxy.scrollTo("coding-chat-bottom", anchor: .bottom)
                }
            }
            .onChange(of: scrollTrigger) { oldValue, newValue in
                guard isAtBottom else {
                    return
                }
                if isTextGrowthOnly(old: oldValue, new: newValue) {
                    proxy.scrollTo("coding-chat-bottom", anchor: .bottom)
                } else {
                    withAnimation {
                        proxy.scrollTo("coding-chat-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func storedRow(index: Int) -> some View {
        let message = model.state.messages[index]
        if message.isUser {
            UserMessageBubble(text: message.text)
        } else {
            CodingMessageRow(
                message: message,
                rowIndex: index,
                disclosure: disclosure,
                isLive: false,
                onToggleTool: { key in
                    disclosure.toggleTool(key)
                },
                onToggleGroup: { key in
                    disclosure.toggleGroup(key)
                }
            )
            .equatable()
        }
    }

    private func isTextGrowthOnly(
        old: CodingScrollTrigger,
        new: CodingScrollTrigger
    ) -> Bool {
        old.messageCount == new.messageCount
            && old.pendingText == new.pendingText
            && old.running == new.running
            && old.livePartCount == new.livePartCount
            && old.liveTextLength != new.liveTextLength
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let error = model.state.error {
                HStack(spacing: 8) {
                    InlineErrorLine(text: error)
                    Button("Try again") {
                        Task { @MainActor in
                            await model.wake()
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .disabled(model.state.isLoading)
                    .frame(minHeight: 44)
                }
                .padding(.horizontal, 10)
            }
            if model.state.isClosed {
                Text("This chat is closed.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.horizontal, 10)
            } else {
                dock
            }
        }
    }

    private var dock: some View {
        let running = model.state.hasTurnRunning
        return ChatComposerDock(
            text: Binding(
                get: { model.state.composerText },
                set: { model.setComposerText($0) }
            ),
            placeholder: running ? "Queue a follow-up…" : "Message",
            focus: $composerFocused,
            accessibilityId: "coding-composer",
            isRunning: running,
            isStopping: model.state.isStopping,
            canSend: canTapSend,
            queued: model.state.queuedMessages,
            removingIds: model.state.removingQueuedIds,
            onEdit: { id in editQueued(id: id) },
            onRemove: { id in
                Task { @MainActor in
                    await model.removeQueued(id: id)
                }
            },
            onSend: { sendMessage() },
            onStop: {
                Task { @MainActor in
                    await model.stop()
                }
            }
        ) {
            ChatPickerTrigger(
                label: "Model",
                showsLabel: false,
                value: modelValue,
                isEnabled: !modelOptions.isEmpty
            ) {
                pickerKind = .model
            }
            if !efforts.isEmpty {
                ChatPickerTrigger(
                    label: "Effort",
                    showsLabel: true,
                    value: effortValue
                ) {
                    pickerKind = .effort
                }
                .fixedSize()
            }
        }
    }

    @ViewBuilder
    private func pickerView(_ kind: ChatPickerKind) -> some View {
        switch kind {
        case .model:
            ChatPickerSheet(
                identifier: "model",
                title: "Model",
                note: model.state.isStarted ? .dropsCache : nil,
                groups: [
                    ChatPickerGroup(
                        id: "models",
                        heading: nil,
                        rows: modelOptions.map { ChatPickerRow(id: $0.model, title: $0.model) }
                    ),
                ],
                selectedId: model.state.turnOptions.model,
                onPick: { model.selectModel($0) }
            )
        case .effort:
            ChatPickerSheet(
                identifier: "effort",
                title: "Effort",
                note: model.state.isStarted ? .keepsCache : nil,
                groups: [
                    ChatPickerGroup(
                        id: "efforts",
                        heading: nil,
                        rows: efforts.map { ChatPickerRow(id: $0, title: ChatPickerText.effort($0)) }
                    ),
                ],
                selectedId: model.state.turnOptions.effort,
                onPick: { model.selectEffort($0) }
            )
        }
    }

    private var chatHarness: CodingHarness {
        model.state.chat?.harness ?? .unknown("")
    }

    private var modelOptions: [CodingModelOption] {
        model.state.options?.option(for: chatHarness)?.models ?? []
    }

    private var efforts: [String] {
        let current = model.state.turnOptions.model
        return modelOptions.first { $0.model == current }?.efforts ?? []
    }

    private var modelValue: String {
        let current = model.state.turnOptions.model
        return current.isEmpty ? "Model" : current
    }

    private var effortValue: String {
        let current = model.state.turnOptions.effort
        return current.isEmpty ? "Choose" : ChatPickerText.effort(current)
    }

    private var canTapSend: Bool {
        model.state.canSend
            && !model.state.composerText
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .isEmpty
    }

    private func sendMessage() {
        Task { @MainActor in
            await model.send()
        }
    }

    private func editQueued(id: String) {
        Task { @MainActor in
            let added = await model.editQueued(id: id)
            if added {
                // Focus after this update: the queue row is still leaving the tree here.
                DispatchQueue.main.async { composerFocused = true }
            }
        }
    }
}

private struct HistoryDivider: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
            Text(text)
                .chatFont(.meta, mono: true)
                .foregroundStyle(Theme.mutedForeground)
                .fixedSize()
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
        .padding(.vertical, 4)
    }
}
