import SwiftUI
import UIKit
import ConductorCore

/// The Settings tab: Appearance, Server Connection, Capabilities, and Notifications & Refresh.
/// Appearance always shows; the other sections need a paired server, as before.
@MainActor
struct SettingsTabView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.colorScheme) private var probeColorScheme
    @State private var confirmingForget = false
    @State private var showingConnection = false
    @State private var forgetError: String?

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

    @ViewBuilder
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
            .listRowSeparator(.hidden)
            #if DEBUG
            Text(probeText)
                .font(.caption)
                .foregroundStyle(Theme.foreground)
                .listRowBackground(Theme.card)
            #endif
        }

        // The 17 themes form one card of their own, so its top corners are rounded and no
        // separator sits above the first row.
        Section {
            ForEach(ThemeCatalog.palettes, id: \.id) { palette in
                themeRow(palette)
                    .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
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
            HStack(spacing: 10) {
                swatch(palette)
                Text(palette.name)
                    .font(.subheadline.weight(isOnScreen ? .semibold : .regular))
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

    /// One 44x18 pt rounded bar split into four equal colour segments.
    private func swatch(_ palette: ThemePalette) -> some View {
        HStack(spacing: 0) {
            Color(palette.background)
            Color(palette.sidebar)
            Color(palette.foreground)
            Color(palette.primary)
        }
        .frame(width: 44, height: 18)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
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
                        .fill(connectionStatusColor)
                        .frame(width: 7, height: 7)
                    Text(connectionStatusText)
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
                if let error = session.refreshError {
                    InlineErrorLine(text: error)
                        .listRowBackground(Theme.card)
                }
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
                if let forgetError {
                    InlineErrorLine(text: forgetError)
                        .listRowBackground(Theme.card)
                }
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

    #if DEBUG
    private var probeText: String {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let window = windows.first
        let windowTrait = window.map { String($0.traitCollection.userInterfaceStyle.rawValue) } ?? "nil"
        let windowOverride = window.map { String($0.overrideUserInterfaceStyle.rawValue) } ?? "nil"
        let plist = Bundle.main.object(forInfoDictionaryKey: "UIUserInterfaceStyle") as? String ?? "nil"
        let count = String(windows.count)
        return "cs=\(probeColorScheme == .dark ? "dark" : "light") ui=\(UITraitCollection.current.userInterfaceStyle.rawValue) screen=\(UIScreen.main.traitCollection.userInterfaceStyle.rawValue) window=\(windowTrait) override=\(windowOverride) windows=\(count) plist=\(plist) sys=\(themes.systemIsDark ? 1 : 0) theme=\(themes.themeID.rawValue)"
    }
    #endif

    private var connectionStatusColor: Color {
        if session.refreshError != nil {
            return Theme.destructive
        }
        return session.summary != nil ? Theme.success : Theme.mutedForeground
    }

    private var connectionStatusText: String {
        if session.refreshError != nil {
            return "Not reachable"
        }
        return session.summary != nil ? "Connected" : "Checking…"
    }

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
            forgetError = nil
        } catch {
            forgetError = "Could not remove the stored credentials. \(error.localizedDescription)"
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
