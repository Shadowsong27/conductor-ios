import SwiftUI
import ConductorCore

/// The Settings tab: Appearance, Server Connection, Capabilities, and Notifications & Refresh.
/// Appearance always shows; the other sections need a paired server, as before.
@MainActor
struct SettingsTabView: View {
    @EnvironmentObject private var session: AppSession
    @State private var confirmingForget = false
    @State private var showingConnection = false

    private var themes: ThemeStore {
        ThemeStore.shared
    }

    var body: some View {
        Form {
            appearanceSection
            connectionSection

            if session.isPaired {
                Section("Capabilities") {
                    MetricRow(
                        label: "Auth required",
                        value: authRequiredText,
                        labelColor: Theme.mutedForeground,
                        style: .plain
                    )
                    .listRowBackground(Theme.card)
                    capabilityRow(
                        label: "Terminal observe",
                        supported: session.summary?.capabilities.terminalObserve
                    )
                    capabilityRow(
                        label: "Ready frame",
                        supported: session.summary?.capabilities.terminalReadyFrame
                    )
                    capabilityRow(
                        label: "Agent state",
                        supported: session.summary?.capabilities.terminalAgentState
                    )
                }

                Section("Notifications & Refresh") {
                    SettingsPushTestRow(model: session.pushTestModel)
                        .listRowBackground(Theme.card)
                    Picker("Auto-refresh", selection: $session.refreshInterval) {
                        ForEach(RefreshInterval.allCases, id: \.self) { interval in
                            Text(intervalLabel(interval)).tag(interval)
                        }
                    }
                    .listRowBackground(Theme.card)
                    Picker("Runs window", selection: $session.runsWindow) {
                        ForEach(RunsWindow.allCases, id: \.self) { window in
                            Text(windowLabel(window)).tag(window)
                        }
                    }
                    .listRowBackground(Theme.card)
                    Text("Polling pauses in the background and slows in Low Power Mode.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.card)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .sheet(isPresented: $showingConnection) {
            ConnectionSheet()
                .environmentObject(session)
        }
        .confirmationDialog(
            "Forget this server?",
            isPresented: $confirmingForget,
            titleVisibility: .visible
        ) {
            Button("Forget server", role: .destructive) {
                forgetServer()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The stored URL and token will be removed from the Keychain.")
        }
    }

    // MARK: Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            SegmentedSwitcher(
                options: [ThemeMode.light, .dark, .system],
                selection: Binding(
                    get: { themes.selection.mode },
                    set: { themes.setMode($0) }
                )
            ) { mode in
                switch mode {
                case .light: "Light"
                case .dark: "Dark"
                case .system: "System"
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            ForEach(ThemeCatalog.palettes, id: \.id) { palette in
                themeRow(palette)
                    .listRowBackground(
                        palette.id == themes.themeID ? Theme.selectedRowBackground : Theme.card
                    )
            }
        }
    }

    private func themeRow(_ palette: ThemePalette) -> some View {
        let isOnScreen = palette.id == themes.themeID
        let isOtherSlot = themes.selection.mode == .system
            && (palette.id == themes.selection.light || palette.id == themes.selection.dark)
        return Button {
            themes.select(palette.id)
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: 3) {
                    swatch(palette.background)
                    swatch(palette.sidebar)
                    swatch(palette.foreground)
                    swatch(palette.primary)
                }
                Text(palette.name)
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground)
                Spacer(minLength: 8)
                if isOnScreen || isOtherSlot {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isOnScreen ? Theme.primary : Theme.mutedForeground)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOnScreen ? .isSelected : [])
    }

    private func swatch(_ colour: RGB) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Color(colour))
            .frame(width: 10, height: 18)
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(Theme.border, lineWidth: 1)
            )
            .accessibilityHidden(true)
    }

    // MARK: Server connection

    @ViewBuilder
    private var connectionSection: some View {
        Section("Server Connection") {
            if session.isPaired {
                HStack(spacing: 8) {
                    Circle()
                        .fill(session.refreshError == nil ? Theme.success : Theme.destructive)
                        .frame(width: 7, height: 7)
                    Text(session.refreshError == nil ? "Connected" : "Not reachable")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foreground)
                    Spacer(minLength: 8)
                    if let host = session.credentials?.serverURL.host {
                        Text(host)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(1)
                    }
                }
                .listRowBackground(Theme.card)
                MetricRow(
                    label: "Server version",
                    value: session.summary?.server.daemonVersion ?? "—",
                    labelColor: Theme.mutedForeground,
                    style: .plain
                )
                .listRowBackground(Theme.card)
                MetricRow(
                    label: "Chat engine",
                    value: chatEngineText(session.summary),
                    valueColor: chatEngineColor(session.summary),
                    labelColor: Theme.mutedForeground,
                    style: .plain
                )
                .listRowBackground(Theme.card)
                Button {
                    showingConnection = true
                } label: {
                    Text("Change server")
                        .foregroundStyle(Theme.foreground)
                        .frame(minHeight: 44)
                }
                .listRowBackground(Theme.card)
                Button(role: .destructive) {
                    confirmingForget = true
                } label: {
                    Text("Forget server")
                        .foregroundStyle(Theme.destructive)
                        .frame(minHeight: 44)
                }
                .listRowBackground(Theme.card)
            } else {
                Text("Not connected")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowBackground(Theme.card)
                Button {
                    showingConnection = true
                } label: {
                    Text("Connect server")
                        .foregroundStyle(Theme.primaryForeground)
                        .frame(minHeight: 44)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
                .listRowBackground(Color.clear)
            }
        }
    }

    // MARK: Helpers

    private var authRequiredText: String {
        guard let authRequired = session.summary?.server.authRequired else {
            return "—"
        }
        return authRequired ? "Yes" : "No"
    }

    private func capabilityRow(label: String, supported: Bool?) -> some View {
        let value: String
        let valueColor: Color
        switch supported {
        case .some(true):
            value = "Supported"
            valueColor = Theme.success
        case .some(false):
            value = "Not supported"
            valueColor = Theme.mutedForeground
        case .none:
            value = "—"
            valueColor = Theme.mutedForeground
        }
        return MetricRow(
            label: label,
            value: value,
            valueColor: valueColor,
            labelColor: Theme.mutedForeground,
            style: .plain
        )
        .listRowBackground(Theme.card)
    }

    private func intervalLabel(_ interval: RefreshInterval) -> String {
        switch interval {
        case .off:
            return "Off"
        case .fifteen:
            return "15 s"
        case .thirty:
            return "30 s"
        case .sixty:
            return "60 s"
        }
    }

    private func windowLabel(_ window: RunsWindow) -> String {
        switch window {
        case .day:
            return "24 hours"
        case .week:
            return "7 days"
        }
    }

    private func forgetServer() {
        do {
            try session.forgetServer()
        } catch {
            // The stored credentials stay as they were; the next visit shows the server still paired.
        }
    }
}

@MainActor
private struct SettingsPushTestRow: View {
    @ObservedObject var model: PushTestModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    Task { @MainActor in
                        await model.send()
                    }
                } label: {
                    Text("Test Push Alert")
                        .foregroundStyle(Theme.primaryForeground)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
                .disabled(model.pushTest.isSending)
                if model.pushTest.isSending {
                    ProgressView()
                }
            }
            if let message = model.pushTest.message {
                if model.pushTest.isError {
                    InlineErrorLine(text: message)
                } else {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
