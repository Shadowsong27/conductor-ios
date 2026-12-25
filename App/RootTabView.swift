import SwiftUI
import ConductorCore

struct RootTabView: View {
    @EnvironmentObject private var session: AppSession
    @State private var showingSettings = false

    var body: some View {
        TabView {
            NavigationStack {
                ServerGate(showingSettings: $showingSettings) {
                    SessionInboxView()
                }
                .navigationTitle("Terminals")
                .toolbar { settingsToolbar }
            }
            .tabItem {
                Label("Terminals", systemImage: "terminal")
            }

            NavigationStack {
                ServerGate(showingSettings: $showingSettings) {
                    PlaceholderList {
                        DeskPanel()
                    }
                }
                .navigationTitle("Desk")
                .toolbar { settingsToolbar }
            }
            .tabItem {
                Label("Desk", systemImage: "tray.full")
            }

            NavigationStack {
                ServerGate(showingSettings: $showingSettings) {
                    PlaceholderList {
                        ConductorPanel()
                    }
                }
                .navigationTitle("Conductor")
                .toolbar { settingsToolbar }
            }
            .tabItem {
                Label("Conductor", systemImage: "bubble.left.and.bubble.right")
            }

            NavigationStack {
                ServerGate(showingSettings: $showingSettings) {
                    PlaceholderList {
                        RunsPanel()
                    }
                }
                .navigationTitle("Runs")
                .toolbar { settingsToolbar }
            }
            .tabItem {
                Label("Runs", systemImage: "play.circle")
            }
        }
        .tint(Theme.primary)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingSettings) {
            PairingSettingsSheet()
                .environmentObject(session)
        }
    }

    private var settingsToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Settings")
        }
    }
}

struct ServerGate<Content: View>: View {
    @EnvironmentObject private var session: AppSession
    @Binding var showingSettings: Bool
    private let content: () -> Content

    init(showingSettings: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
        self._showingSettings = showingSettings
        self.content = content
    }

    var body: some View {
        if !session.isPaired {
            ContentUnavailableView {
                Label("No server connected", systemImage: "antenna.radiowaves.left.and.right")
            } description: {
                VStack(spacing: 8) {
                    Text("Connect to your Conductor server to load live data.")
                    if let error = session.refreshError {
                        InlineErrorLine(text: error, alignment: .center)
                            .multilineTextAlignment(.center)
                    }
                }
            } actions: {
                Button {
                    showingSettings = true
                } label: {
                    Text("Connect server")
                        .foregroundStyle(Theme.background)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
        } else {
            content()
        }
    }
}

struct PlaceholderList<Content: View>: View {
    @EnvironmentObject private var session: AppSession
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 8) {
                if let error = session.refreshError {
                    InlineErrorLine(text: error)
                }
                content()
                Text("The full view is not in this build.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.top, 4)
            }
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .refreshable {
            await session.refreshSummary()
        }
    }
}

struct MetricRow: View {
    enum Style {
        case card
        case plain
    }

    let label: String
    let value: String
    var valueColor: Color = Theme.foreground
    var labelColor: Color = Theme.foreground
    var style: Style = .card

    var body: some View {
        switch style {
        case .card:
            rowContent
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .frame(minHeight: 44)
                .background(
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .fill(Theme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.panelCornerRadius, style: .continuous)
                        .strokeBorder(Theme.border, lineWidth: 1)
                )
        case .plain:
            rowContent
                .frame(minHeight: 44)
        }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(labelColor)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }
}

func chatEngineText(_ summary: MobileSummary?) -> String {
    guard let name = summary?.server.chatEngineName, !name.isEmpty else {
        return "—"
    }
    return name
}

func chatEngineColor(_ summary: MobileSummary?) -> Color {
    guard let name = summary?.server.chatEngineName, !name.isEmpty else {
        return Theme.mutedForeground
    }
    return Theme.foreground
}

struct InlineErrorLine: View {
    let text: String
    var alignment: Alignment = .leading

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.destructive)
            .frame(maxWidth: .infinity, alignment: alignment)
    }
}

struct DeskPanel: View {
    @EnvironmentObject private var session: AppSession

    var body: some View {
        let counts = session.summary?.counts
        VStack(spacing: 8) {
            MetricRow(
                label: "Waiting decisions",
                value: countText(counts?.deskWaiting),
                valueColor: countColor(counts?.deskWaiting)
            )
        }
    }
}

struct ConductorPanel: View {
    @EnvironmentObject private var session: AppSession

    var body: some View {
        let server = session.summary?.server
        VStack(spacing: 8) {
            MetricRow(
                label: "Chat engine",
                value: chatEngineText(session.summary),
                valueColor: chatEngineColor(session.summary)
            )
            MetricRow(
                label: "Status",
                value: conductorStatusText(server),
                valueColor: server?.chatEngineConnected == true ? Theme.success : Theme.mutedForeground
            )
        }
    }

    private func conductorStatusText(_ server: MobileServer?) -> String {
        guard let server else {
            return "—"
        }
        return server.chatEngineConnected ? "Connected" : "Offline"
    }
}

struct RunsPanel: View {
    @EnvironmentObject private var session: AppSession

    var body: some View {
        let counts = session.summary?.counts
        VStack(spacing: 8) {
            MetricRow(
                label: "Running runs",
                value: countText(counts?.runningRuns),
                valueColor: countColor(counts?.runningRuns)
            )
        }
    }
}

func countText(_ value: Int?) -> String {
    guard let value else {
        return "—"
    }
    return String(value)
}

func countColor(_ value: Int?, highlightWhenPositive: Bool = false) -> Color {
    guard let value else {
        return Theme.mutedForeground
    }
    if value == 0 {
        return Theme.mutedForeground
    }
    return highlightWhenPositive ? Theme.needsYou : Theme.foreground
}
