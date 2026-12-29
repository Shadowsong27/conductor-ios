import Foundation
import SwiftUI
import ConductorCore

private struct CodingScrollTrigger: Equatable {
    let messageCount: Int
    let pendingText: String?
    let running: Bool
    let livePartCount: Int
    let liveTextLength: Int
    let queuedCount: Int
}

@MainActor
struct CodingChatThreadView: View {
    @StateObject private var model: CodingChatThreadModel
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var composerFocused: Bool
    @State private var expandedTools: Set<String> = []
    @State private var groupOverrides: [String: Bool] = [:]
    @State private var terminalRoute: TerminalRoute?
    @State private var showModelSheet = false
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
                                .font(.headline)
                                .foregroundStyle(Theme.foreground)
                                .lineLimit(1)
                            Text(subtitle)
                                .font(.system(size: 11, design: .monospaced))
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
    }

    private func contextPill(_ percent: Int) -> some View {
        Button {
            showContextSheet = true
        } label: {
            HStack(spacing: 6) {
                ContextRing(fraction: model.state.chat?.usage?.contextFraction ?? 0)
                Text("\(percent)%")
                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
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
            liveTextLength: textLength,
            queuedCount: model.state.queuedMessages.count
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
                        UserMessageBubble(text: pending, isPending: true)
                    }
                    if let live = model.state.liveTurn, !live.parts.isEmpty {
                        CodingMessageRow(
                            message: live.message,
                            rowIndex: model.state.messages.count + 1,
                            expandedTools: expandedTools,
                            groupOverrides: groupOverrides,
                            isLive: !live.isEnded,
                            onToggleTool: { key in
                                toggleTool(key)
                            },
                            onToggleGroup: { key, isRunning in
                                toggleGroup(key, isRunning: isRunning)
                            }
                        )
                    }
                    if model.state.hasTurnRunning {
                        CodingStatusRow(
                            live: model.state.liveTurn,
                            startedAt: model.state.turnStartedAt
                        )
                    }
                    if !model.state.queuedMessages.isEmpty {
                        VStack(spacing: 6) {
                            ForEach(model.state.queuedMessages, id: \.id) { queued in
                                QueuedMessageCard(
                                    message: queued,
                                    isRemoving: model.state.removingQueuedIds.contains(queued.id),
                                    onRemove: {
                                        Task { @MainActor in
                                            await model.removeQueued(id: queued.id)
                                        }
                                    }
                                )
                            }
                        }
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("coding-chat-bottom")
                        .onAppear { isAtBottom = true }
                        .onDisappear { isAtBottom = false }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { composerFocused = false })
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
                expandedTools: expandedTools,
                groupOverrides: groupOverrides,
                isLive: false,
                onToggleTool: { key in
                    toggleTool(key)
                },
                onToggleGroup: { key, isRunning in
                    toggleGroup(key, isRunning: isRunning)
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
            && old.queuedCount == new.queuedCount
            && old.liveTextLength != new.liveTextLength
    }

    private func toggleTool(_ key: String) {
        if expandedTools.contains(key) {
            expandedTools.remove(key)
        } else {
            expandedTools.insert(key)
        }
    }

    private func toggleGroup(_ key: String, isRunning: Bool) {
        let expanded = groupOverrides[key] ?? isRunning
        groupOverrides[key] = !expanded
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
            }
            if model.state.isClosed {
                Text("This chat is closed.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                controlsBar
                composerRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.sidebar)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 8) {
            ModelPill(
                model: model.state.turnOptions.model,
                effort: model.state.turnOptions.effort,
                isEnabled: !modelOptions.isEmpty
            ) {
                showModelSheet = true
            }
            Spacer(minLength: 4)
            if composerFocused {
                hideKeyboardButton
            }
        }
        .sheet(isPresented: $showModelSheet) {
            ModelEffortSheet(
                models: modelOptions,
                selectedModel: model.state.turnOptions.model,
                selectedEffort: model.state.turnOptions.effort,
                onSelectModel: { model.selectModel($0) },
                onSelectEffort: { model.selectEffort($0) }
            )
        }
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

    private var chatHarness: CodingHarness {
        model.state.chat?.harness ?? .unknown("")
    }

    private var modelOptions: [CodingModelOption] {
        model.state.options?.option(for: chatHarness)?.models ?? []
    }

    private var composerRow: some View {
        let running = model.state.hasTurnRunning
        return HStack(alignment: .bottom, spacing: 8) {
            ComposerTextField(
                placeholder: running ? "Queue a follow-up…" : "Message",
                text: Binding(
                    get: { model.state.composerText },
                    set: { model.setComposerText($0) }
                ),
                isDisabled: false
            )
            .focused($composerFocused)
            .accessibilityIdentifier("coding-composer")
            if running {
                stopButton
            }
            ComposerSendButton(canSend: canTapSend) {
                sendMessage()
            }
        }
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

    private var stopButton: some View {
        Button {
            Task { @MainActor in
                await model.stop()
            }
        } label: {
            Image(systemName: "stop.circle.fill")
                .font(.system(size: 30))
                .foregroundStyle(Theme.destructive)
                .frame(width: 44, height: 44)
        }
        .disabled(model.state.isStopping)
        .accessibilityLabel("Stop")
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
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .fixedSize()
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
        .padding(.vertical, 4)
    }
}

@MainActor
private struct ContextRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.border, lineWidth: 2.4)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(
                    Theme.primary,
                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 15, height: 15)
    }
}

@MainActor
private struct ModelPill: View {
    let model: String
    let effort: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(model.isEmpty ? "Model" : model)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 150, alignment: .leading)
                if !effort.isEmpty {
                    Text(effort)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.primary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Theme.primary.opacity(0.14))
                        )
                }
                Image(systemName: "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(Theme.mutedForeground)
            }
            .padding(.horizontal, 10)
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
        .disabled(!isEnabled)
        .accessibilityLabel("Model and effort")
    }
}
