import Foundation
import SwiftUI
import ConductorCore

private enum EpicSheet: Identifiable, Hashable {
    case brief(tab: EpicBriefTab, decisionId: String?, action: EpicBriefAction?)
    case sessions
    case model
    case effort
    case quickView

    var id: String {
        switch self {
        case .brief(let tab, let decisionId, let action):
            return "brief-\(tab)-\(decisionId ?? "")-\(action.map { "\($0)" } ?? "")"
        case .sessions:
            return "sessions"
        case .model:
            return "model"
        case .effort:
            return "effort"
        case .quickView:
            return "quick-view"
        }
    }
}

private struct EpicScrollTrigger: Equatable {
    let messageCount: Int
    let pendingText: String?
    let running: Bool
    let livePartCount: Int
    let liveTextLength: Int
    let actionCount: Int
}

@MainActor
struct EpicChatView: View {
    @StateObject private var model: EpicChatModel
    @StateObject private var quickView: QuickViewModel
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var composerFocused: Bool

    @State private var sheet: EpicSheet?
    @State private var focusComposerAfterSheet = false
    @State private var showingModeConfirm = false
    @State private var isVisible = false
    @State private var isAtBottom = true
    @State private var disclosure = ToolDisclosure()

    private let route: EpicChatRoute
    private let credentials: ServerCredentials
    private let transport: HTTPTransport
    private let bottomID = "epic-chat-bottom"

    init(
        route: EpicChatRoute,
        credentials: ServerCredentials,
        transport: HTTPTransport
    ) {
        self.route = route
        self.credentials = credentials
        self.transport = transport
        _model = StateObject(
            wrappedValue: EpicChatModel(
                route: route,
                credentials: credentials,
                transport: transport
            )
        )
        _quickView = StateObject(
            wrappedValue: QuickViewModel(
                client: ConductorAPIClient(
                    baseURL: credentials.serverURL,
                    token: credentials.token,
                    transport: transport
                )
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            modeStrip
            if let past = model.chat.pastSession {
                pastBanner(past)
            }
            content
            composerArea
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(route.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbar {
            ToolbarItem(placement: .principal) {
                titleView
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                inboxButton
                briefButton
                sessionsButton
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task {
            await model.activate()
        }
        .task {
            let summary = session
            quickView.afterAnswer = {
                Task { @MainActor in
                    await summary.refreshSummary()
                }
            }
            await quickView.refresh()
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
        .sheet(item: $sheet, onDismiss: handleSheetDismiss) { item in
            sheetView(item)
        }
        .alert(confirmModeTitle, isPresented: $showingModeConfirm) {
            Button("Start") {
                Task { @MainActor in
                    await confirmModeStart()
                }
            }
            Button("Cancel", role: .cancel) {
                model.cancelMode()
            }
        } message: {
            Text("Waiting features can go to triage and start work.")
        }
    }

    // MARK: - Chrome

    private var titleView: some View {
        HStack(spacing: 6) {
            if !route.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(route.key)
                    .chatFont(.control, weight: .semibold, mono: true)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
            }
            Text(route.title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    /// The Inbox button, shown only while this epic has open decisions (board `#inbox` hidden at 0).
    @ViewBuilder
    private var inboxButton: some View {
        if let badge = EpicDecisionCounts.badgeText(inboxCount) {
            Button {
                openInbox()
            } label: {
                Image(systemName: "tray")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(width: 32, height: 30)
                    .overlay(alignment: .topTrailing) {
                        CornerCountBadge(text: badge)
                            .offset(x: 4, y: -6)
                    }
                    .frame(minWidth: 32, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(EpicDecisionCounts.waitingText(inboxCount)) for \(route.displayKey)")
            .accessibilityIdentifier("epic-inbox-button")
        }
    }

    private var inboxCount: Int {
        quickView.counts.counts[route.id] ?? 0
    }

    private var briefButton: some View {
        Button {
            presentSheet(.brief(tab: .policy, decisionId: nil, action: nil))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "book")
                    .font(.system(size: 13))
                Text("\(model.brief.decisions.count)")
                    .chatFont(.badge)
            }
            .foregroundStyle(Theme.foreground)
            .padding(.horizontal, 7)
            .frame(height: 30)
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
        .accessibilityLabel("Brief and log")
    }

    private var sessionsButton: some View {
        Button {
            presentSheet(.sessions)
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.mutedForeground)
                .frame(minWidth: 32, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sessions")
    }

    private var displayedMode: EpicMode {
        model.chat.policy == nil ? route.mode : model.chat.mode
    }

    private var modeStripEnabled: Bool {
        model.chat.policy != nil && !model.isModeRequesting
    }

    private var modeSelection: Binding<EpicMode> {
        Binding(
            get: { displayedMode },
            set: { newMode in
                guard newMode != displayedMode, modeStripEnabled else {
                    return
                }
                Task { @MainActor in
                    await model.requestMode(newMode)
                    handleModeOutcome()
                }
            }
        )
    }

    private var modeStrip: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SegmentedSwitcher(
                    options: [EpicMode.paused, EpicMode.standard, EpicMode.autopilot],
                    selection: modeSelection,
                    title: { mode in
                        switch mode {
                        case .paused:
                            return "Paused"
                        case .standard:
                            return "Standard"
                        case .autopilot:
                            return "Autopilot"
                        }
                    },
                    activeColor: { mode in
                        switch mode {
                        case .paused:
                            return Theme.foreground
                        case .standard:
                            return Theme.success
                        case .autopilot:
                            return Theme.primary
                        }
                    },
                    size: .compact,
                    horizontalInset: 0
                )
                .frame(maxWidth: 240)
                .disabled(!modeStripEnabled)
                Spacer(minLength: 0)
                contextPill
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            if let error = model.chat.modeError {
                InlineErrorLine(text: "Epic mode not saved. \(error)")
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }
        }
        .background(Theme.sidebar)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    @ViewBuilder
    private var contextPill: some View {
        let usage = model.chat.pastSession?.session.usage ?? model.chat.session?.usage
        if let usage,
           let fraction = usage.contextFraction,
           let percent = usage.contextPercent
        {
            Button {
                presentSheet(.sessions)
            } label: {
                HStack(spacing: 5) {
                    ContextRing(fraction: fraction, size: 12)
                    Text("\(percent)%")
                        .chatFont(.meta, weight: .semibold, mono: true)
                        .foregroundStyle(Theme.mutedForeground)
                }
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(Capsule().fill(Theme.card))
                .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Context")
        }
    }

    private var confirmModeTitle: String {
        let pending = model.chat.pendingMode ?? .standard
        let name = pending == .autopilot ? "Autopilot" : "Standard"
        return "Start \(route.displayKey) in \(name)?"
    }

    private func handleModeOutcome() {
        if model.chat.pendingMode != nil {
            showingModeConfirm = true
        }
        if model.chat.needsBrief {
            presentSheet(.brief(tab: .policy, decisionId: nil, action: nil))
        }
    }

    private func confirmModeStart() async {
        await model.confirmMode()
        handleModeOutcome()
    }

    private func pastBanner(_ past: EpicChatSession) -> some View {
        let number = sessionNumber(for: past.id)
        let status = past.session.status.isEmpty ? "closed" : past.session.status
        return HStack(spacing: 8) {
            Text("Past session #\(number) · \(status) · \(past.session.turns) turns")
                .chatFont(.meta)
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                Task { @MainActor in
                    await model.openActive()
                }
            } label: {
                Text("Open active")
                    .chatFont(.meta, weight: .semibold)
                    .foregroundStyle(Theme.primary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .background(Theme.card.overlay(Theme.needsYou.opacity(0.10)))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.needsYou.opacity(0.35))
                .frame(height: 1)
        }
    }

    private func sessionNumber(for id: String) -> Int {
        guard let index = model.chat.sessions.firstIndex(where: { $0.id == id }) else {
            return 1
        }
        return model.chat.sessions.count - index
    }

    // MARK: - Thread

    private var storedMessages: [CodingMessage] {
        if let past = model.chat.pastSession {
            return past.messages
        }
        return model.chat.messages
    }

    @ViewBuilder
    private var content: some View {
        if !model.chat.hasLoaded && model.chat.error == nil && !model.chat.isPast {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            thread
        }
    }

    private var scrollTrigger: EpicScrollTrigger {
        let live = model.chat.liveTurn
        let textLength = live?.parts.reduce(into: 0) { total, part in
            if case .text(let text) = part {
                total += text.count
            }
        } ?? 0
        return EpicScrollTrigger(
            messageCount: storedMessages.count,
            pendingText: model.chat.pendingText,
            running: model.chat.turnInProgress,
            livePartCount: live?.parts.count ?? 0,
            liveTextLength: textLength,
            actionCount: model.chat.actions.count
        )
    }

    private var thread: some View {
        let messages = storedMessages
        let placement = EpicActionPlacement.place(
            messages: messages,
            actions: model.chat.actions
        )
        return TimelineView(.periodic(from: .now, by: 30)) { context in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(placement.header) { action in
                            actionCard(action, now: context.date)
                        }
                        notices
                        if isEmptyChat(messages: messages, placement: placement) {
                            Text("Tell Autopilot what to do, or ask what it did.")
                                .chatFont(.meta)
                                .foregroundStyle(Theme.mutedForeground)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 40)
                        }
                        ForEach(messages.indices, id: \.self) { index in
                            storedRow(
                                index: index,
                                message: messages[index],
                                now: context.date
                            )
                            if let anchored = placement.anchored[index] {
                                ForEach(anchored) { action in
                                    actionCard(action, now: context.date)
                                }
                            }
                        }
                        if let pending = model.chat.pendingText, !model.chat.isPast {
                            UserMessageBubble(
                                text: pending,
                                style: .filled
                            )
                        }
                        ForEach(placement.footer) { action in
                            actionCard(action, now: context.date)
                        }
                        if !model.chat.isPast {
                            if let live = model.chat.liveTurn, !live.parts.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    speakerHeader(time: nil, now: context.date)
                                    CodingMessageRow(
                                        message: live.message,
                                        rowIndex: messages.count + 1,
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
                            }
                            if model.chat.turnInProgress {
                                CodingStatusRow(
                                    live: model.chat.liveTurn,
                                    startedAt: model.chat.turnStartedAt,
                                    label: "Autopilot is replying"
                                )
                            }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(bottomID)
                            .onAppear { isAtBottom = true }
                            .onDisappear { isAtBottom = false }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(TapGesture().onEnded { composerFocused = false })
                .environment(\.ticketKeyAction, { key in openTicket(key) })
                .accessibilityIdentifier("epic-transcript")
                .onAppear {
                    proxy.scrollTo(bottomID, anchor: .bottom)
                }
                .onChange(of: model.chat.pendingText != nil) { wasPending, isPending in
                    guard isPending, !wasPending else {
                        return
                    }
                    withAnimation {
                        proxy.scrollTo(bottomID, anchor: .bottom)
                    }
                }
                .onChange(of: scrollTrigger) { _, _ in
                    guard isAtBottom else {
                        return
                    }
                    withAnimation {
                        proxy.scrollTo(bottomID, anchor: .bottom)
                    }
                }
            }
            .id(model.chat.pastSession?.id ?? "active")
        }
    }

    private func isEmptyChat(
        messages: [CodingMessage],
        placement: EpicPlacedActions
    ) -> Bool {
        messages.isEmpty
            && placement.header.isEmpty
            && placement.footer.isEmpty
            && model.chat.pendingText == nil
            && !model.chat.turnInProgress
            && !model.chat.isPast
    }

    @ViewBuilder
    private var notices: some View {
        if let error = model.chat.actionsError {
            InlineErrorLine(text: "Actions not read. \(error)")
        }
        if model.chat.actionsTruncated {
            Text("Showing the newest 100 actions. Brief & Log has every decision.")
                .chatFont(.meta)
                .foregroundStyle(Theme.mutedForeground)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func storedRow(index: Int, message: CodingMessage, now: Date) -> some View {
        if message.isUser {
            UserMessageBubble(text: message.text, style: .filled)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                speakerHeader(time: message.createdAt, now: now)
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
    }

    private func speakerHeader(time: Date?, now: Date) -> some View {
        HStack(spacing: 6) {
            Text(route.displayKey)
                .chatFont(.meta, weight: .semibold, mono: true)
                .foregroundStyle(Theme.primary)
            if let time {
                Text("\(AgeFormatter.text(from: time, now: now)) ago")
                    .chatFont(.meta, mono: true)
                    .foregroundStyle(Theme.mutedForeground)
            }
        }
    }

    private func actionCard(_ action: EpicAction, now: Date) -> some View {
        let decisionId = action.decision?.id
        let isPromoted: Bool = {
            guard let decision = action.decision else {
                return false
            }
            return decision.promotedRuleId != nil
                || model.brief.promotedIds.contains(decision.id)
        }()
        let isPromoting = decisionId
            .map { model.brief.promotingIds.contains($0) } ?? false
        return EpicActionCard(
            action: action,
            now: now,
            isPromoted: isPromoted,
            isPromoting: isPromoting,
            onOverride: { id in
                presentSheet(.brief(tab: .decisions, decisionId: id, action: .override))
            },
            onPromote: { id in
                Task { @MainActor in
                    await model.promote(id: id)
                    if model.brief.promoteTextFor == id {
                        presentSheet(
                            .brief(tab: .decisions, decisionId: id, action: .promote)
                        )
                    }
                }
            },
            onReviewDesk: { id in openReviewDesk(id) }
        )
    }

    // MARK: - Composer

    private var composerArea: some View {
        VStack(spacing: 8) {
            if model.chat.agentReady == false && !model.chat.isPast {
                Text("The Autopilot agent is not set up on this daemon, so it cannot answer.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
            }
            if let error = model.chat.error {
                InlineErrorLine(text: error)
                    .padding(.horizontal, 10)
            }
            if sheet == nil, let actionError = model.brief.actionError {
                InlineErrorLine(text: actionError)
                    .padding(.horizontal, 10)
            }
            if model.chat.isPast {
                CompactButton(
                    title: "Open active session",
                    height: .large,
                    style: .primary,
                    expands: true
                ) {
                    Task { @MainActor in
                        await model.openActive()
                    }
                }
                .padding(.horizontal, 10)
            } else {
                epicDock
            }
        }
    }

    private var epicDock: some View {
        ChatComposerDock(
            text: Binding(
                get: { model.chat.composerText },
                set: { model.setComposerText($0) }
            ),
            placeholder: placeholderText,
            focus: $composerFocused,
            accessibilityId: "epic-composer",
            isRunning: model.chat.turnInProgress,
            isStopping: model.chat.isStopping,
            canSend: model.chat.canSend,
            // Edit needs the epic's session id; a follow-up queued during the first reply has none yet.
            editEnabled: model.chat.session != nil,
            queued: model.chat.queuedMessages,
            removingIds: model.chat.removingQueuedIds,
            onEdit: { id in editQueued(id: id) },
            onRemove: { id in
                Task { @MainActor in
                    await model.removeQueued(id: id)
                }
            },
            onSend: {
                Task { @MainActor in
                    await model.send()
                }
            },
            onStop: {
                Task { @MainActor in
                    await model.stop()
                }
            }
        ) {
            ChatPickerTrigger(
                label: "Model",
                showsLabel: false,
                value: modelTriggerValue,
                isEnabled: !epicGroups.isEmpty
            ) {
                presentSheet(.model)
            }
            if !epicEfforts.isEmpty {
                ChatPickerTrigger(
                    label: "Effort",
                    showsLabel: true,
                    value: effortTriggerValue
                ) {
                    presentSheet(.effort)
                }
                .fixedSize()
            }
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

    private var placeholderText: String {
        let key = route.displayKey
        return model.chat.turnInProgress
            ? "Queue a follow-up for \(key)…"
            : "Message \(key)…"
    }

    // MARK: - Sheets

    private func presentSheet(_ item: EpicSheet) {
        sheet = item
    }

    @ViewBuilder
    private func sheetView(_ item: EpicSheet) -> some View {
        switch item {
        case .brief(let tab, let decisionId, let action):
            EpicBriefSheet(
                model: model,
                key: route.displayKey,
                initialTab: tab,
                decisionId: decisionId,
                action: action,
                onStageBrief: { hasBrief in
                    stageBrief(hasBrief: hasBrief)
                }
            )
        case .sessions:
            EpicSessionsSheet(model: model)
        case .model:
            epicModelSheet
        case .effort:
            epicEffortSheet
        case .quickView:
            QuickViewSheet(
                model: quickView,
                inboxKey: route.displayKey,
                onOpenDesk: { decisionId in openDeskFromSheet(decisionId) }
            )
        }
    }

    private var pickHarnessName: String? {
        model.chat.pick.harness ?? model.chat.options?.defaultHarness
    }

    private var pickModelName: String? {
        model.chat.pick.model ?? model.chat.options?.defaultModel
    }

    private var pickHarness: CodingHarness? {
        guard let name = pickHarnessName, !name.isEmpty else {
            return nil
        }
        return CodingHarness(rawValue: name)
    }

    private var epicGroups: [ChatModelGroup] {
        ChatModelChoices.epicGroups(options: model.chat.options, pickHarness: pickHarnessName)
    }

    private var epicEfforts: [String] {
        guard let harness = pickHarness, let name = pickModelName else {
            return []
        }
        return ChatModelChoices.efforts(options: model.chat.options, harness: harness, model: name)
    }

    /// "Opus 4.6" with one harness; "Claude · Opus 4.6" once the Model sheet is grouped.
    private var modelTriggerValue: String {
        guard let name = pickModelName, !name.isEmpty else {
            return "Model"
        }
        if epicGroups.count > 1, let harness = pickHarness {
            return "\(harness.shortName) · \(name)"
        }
        return name
    }

    private var effortTriggerValue: String {
        let effort = model.chat.pick.effort ?? model.chat.options?.defaultEffort ?? ""
        return effort.isEmpty ? "Choose" : ChatPickerText.effort(effort)
    }

    private static func choiceId(_ harness: CodingHarness, _ name: String) -> String {
        "\(harness.rawValue)/\(name)"
    }

    private var epicModelSheet: some View {
        let groups = epicGroups
        let grouped = groups.count > 1
        let selected: String? = pickHarness.flatMap { harness in
            pickModelName.map { Self.choiceId(harness, $0) }
        }
        return ChatPickerSheet(
            identifier: "model",
            title: "Model",
            note: model.chat.isStarted ? .dropsCache : nil,
            groups: groups.map { group in
                ChatPickerGroup(
                    id: group.harness.rawValue,
                    heading: grouped ? group.harness.displayName : nil,
                    rows: group.models.map { option in
                        ChatPickerRow(
                            id: Self.choiceId(group.harness, option.model),
                            title: option.model
                        )
                    }
                )
            },
            selectedId: selected,
            onPick: { id in pickChoice(id) }
        )
    }

    private func pickChoice(_ id: String) {
        for group in epicGroups {
            if let option = group.models.first(where: { Self.choiceId(group.harness, $0.model) == id }) {
                model.selectChoice(harness: group.harness, model: option.model)
                return
            }
        }
    }

    private var epicEffortSheet: some View {
        ChatPickerSheet(
            identifier: "effort",
            title: "Effort",
            note: model.chat.isStarted ? .keepsCache : nil,
            groups: [
                ChatPickerGroup(
                    id: "efforts",
                    heading: nil,
                    rows: epicEfforts.map { ChatPickerRow(id: $0, title: ChatPickerText.effort($0)) }
                ),
            ],
            selectedId: model.chat.pick.effort ?? model.chat.options?.defaultEffort,
            onPick: { model.selectEffort($0) }
        )
    }

    private func stageBrief(hasBrief: Bool) {
        let key = route.displayKey
        let text = hasBrief
            ? EpicChatText.briefChangeText(key: key)
            : EpicChatText.briefDraftText(key: key)
        let wasPast = model.chat.isPast
        focusComposerAfterSheet = true
        sheet = nil
        Task { @MainActor in
            if wasPast {
                await model.openActive()
            }
            model.stageDraft(text)
            composerFocused = true
        }
    }

    /// Inbox button: the epic's open decisions, refreshed on open.
    private func openInbox() {
        quickView.open(.inbox(epicId: route.id))
        presentSheet(.quickView)
        Task { @MainActor in
            await quickView.refresh()
        }
    }

    /// A hand-off card's "Review Desk item" button (a fresh stack, board `openDeskQV(..., true)`).
    private func openReviewDesk(_ decisionId: String) {
        quickView.open(.desk(decisionId: decisionId))
        presentSheet(.quickView)
    }

    /// A ticket chip in the transcript.
    private func openTicket(_ key: String) {
        quickView.open(.ticket(QuickViewTicket(level: .task, id: key, key: key)))
        presentSheet(.quickView)
    }

    /// "Desk ↗" or "Open all on Desk ↗": close the sheet, then show the Desk tab (HARN-5397 D8).
    private func openDeskFromSheet(_ decisionId: String?) {
        quickView.close()
        sheet = nil
        let request = DeskRequest(decisionId: decisionId)
        Task { @MainActor in
            session.deskRequest = request
        }
    }

    private func handleSheetDismiss() {
        quickView.close()
        model.clearActionError()
        if focusComposerAfterSheet {
            focusComposerAfterSheet = false
            composerFocused = true
        }
    }

    // MARK: - Lifecycle

    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background, .inactive:
            model.deactivate()
            if phase == .background {
                Task { @MainActor in
                    await quickView.flush()
                }
            }
        case .active:
            guard isVisible else {
                return
            }
            Task { @MainActor in
                await model.wake()
            }
            Task { @MainActor in
                await quickView.refresh()
            }
        @unknown default:
            break
        }
    }
}
