import SwiftUI
import ConductorCore

@MainActor
struct TerminalScreen: View {
    let route: TerminalRoute
    let onStopFailure: (String) -> Void
    @StateObject private var model: TerminalScreenModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var showingStopDialog = false
    @State private var hasLeftScreen = false

    init(
        route: TerminalRoute,
        store: CredentialStore = KeychainCredentialStore(),
        transport: HTTPTransport = URLSessionTransport(),
        onStopFailure: @escaping (String) -> Void = { _ in }
    ) {
        self.route = route
        self.onStopFailure = onStopFailure
        _model = StateObject(
            wrappedValue: TerminalScreenModel(
                route: route,
                store: store,
                transport: transport
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            TerminalHostView(controller: model.host)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: ThemeStore.shared.themeID) { _, _ in
                    model.host.apply(palette: ThemeStore.shared.palette.terminal)
                }
                .overlay(alignment: .top) {
                    topOverlays
                }
                .overlay(alignment: .bottomTrailing) {
                    bottomPillOverlay
                }
                .simultaneousGesture(
                    MagnificationGesture()
                        .onEnded { value in
                            model.setFontSize(model.fontSize * value)
                        }
                )
            TerminalKeybar(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            toolbarContent
        }
        .onAppear {
            model.start()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                model.becameActive()
            case .background:
                model.enteredBackground()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        .onDisappear {
            hasLeftScreen = true
            model.close()
        }
        .alert(
            "Stop \(route.title)?",
            isPresented: $showingStopDialog
        ) {
            Button("Stop", role: .destructive) {
                Task { @MainActor in
                    let stopped = await model.stop()
                    if stopped {
                        if !hasLeftScreen {
                            dismiss()
                        }
                    } else if hasLeftScreen, let message = model.stopError {
                        onStopFailure(message)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The tmux session ends. This cannot be undone.")
        }
    }

    @ViewBuilder
    private var topOverlays: some View {
        VStack(spacing: 8) {
            if let stopError = model.stopError {
                InlineErrorLine(text: stopError)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(
                            cornerRadius: Theme.panelCornerRadius,
                            style: .continuous
                        )
                        .fill(Theme.popover)
                    )
            }
            if let text = model.statusPillText {
                if model.isEnded {
                    Button {
                        model.reconnect()
                    } label: {
                        statusPillLabel(text, interactive: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(text)
                } else {
                    statusPillLabel(text, interactive: false)
                        .allowsHitTesting(false)
                }
            }
        }
        .padding(.top, 8)
        .padding(.horizontal, 12)
    }

    private func statusPillLabel(_ text: String, interactive: Bool) -> some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.foreground)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Theme.popover))
            .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
            .frame(minHeight: interactive ? 44 : 0)
            .contentShape(Capsule())
    }

    @ViewBuilder
    private var bottomPillOverlay: some View {
        if model.isScrolledUp {
            Button {
                model.scrollToBottom()
            } label: {
                Text("↓ Bottom")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.popover))
                    .overlay(Capsule().strokeBorder(Theme.border, lineWidth: 1))
                    .frame(minHeight: 44)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Scroll to bottom")
            .padding(.trailing, 12)
            .padding(.bottom, 12)
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text(route.title)
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                if let latency = model.latencyText {
                    Text(latency)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
            .accessibilityElement(children: .combine)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let source = route.sourceBadge {
                SourceBadge(source: source)
            }
            SegmentedSwitcher(
                options: [TerminalMode.peek, .fit],
                selection: Binding(
                    get: { model.mode },
                    set: { model.setMode($0) }
                ),
                title: { $0 == .peek ? "Peek" : "Fit" },
                size: .compact,
                horizontalInset: 0
            )
            .frame(width: 104)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Terminal mode")
            Menu {
                Button {
                    model.decreaseFontSize()
                } label: {
                    Label("Smaller Font", systemImage: "minus.magnifyingglass")
                }
                .disabled(!model.canDecreaseFontSize)
                Button {
                    model.increaseFontSize()
                } label: {
                    Label("Larger Font", systemImage: "plus.magnifyingglass")
                }
                .disabled(!model.canIncreaseFontSize)
                Button {
                    model.reconnect()
                } label: {
                    Label("Reconnect", systemImage: "arrow.clockwise")
                }
                if route.isConductor {
                    Divider()
                    Button(role: .destructive) {
                        showingStopDialog = true
                    } label: {
                        Label("Stop", systemImage: "stop.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Terminal menu")
        }
    }
}
