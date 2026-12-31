import SwiftUI
import UIKit
import ConductorCore

enum AppTab: Hashable {
    case code
    case desk
    case conductor
    case runs
    case settings
}

struct RootTabView: View {
    @EnvironmentObject private var session: AppSession
    @Environment(\.scenePhase) private var scenePhase
    @State private var selection: AppTab = .code

    var body: some View {
        SystemAppearanceReader {
            tabs
        }
        .overlay(alignment: .center) {
            windowStyleAccessibilityValue
        }
    }

    @ViewBuilder
    private var windowStyleAccessibilityValue: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-fixtures") {
            WindowStyleAccessibilityView()
                .frame(width: 2, height: 2)
                .allowsHitTesting(false)
        }
        #endif
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            codeTab
            deskTab
            conductorTab
            runsTab
            settingsTab
        }
        .tint(Theme.primary)
        .onAppear {
            let isActive = scenePhase == .active
            Task { @MainActor in
                session.codingChatsModel.setActive(isActive)
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            Task { @MainActor in
                session.codingChatsModel.setActive(newPhase == .active)
            }
        }
        .onChange(of: session.refreshInterval) { _, _ in
            Task { @MainActor in
                session.codingChatsModel.refreshIntervalChanged()
            }
        }
        .onChange(of: session.codingUnseenCount) { _, _ in
            Task { @MainActor in
                ThemeStore.shared.refreshBadgeAppearance()
            }
        }
        .onChange(of: deskWaitingCount) { _, _ in
            Task { @MainActor in
                ThemeStore.shared.refreshBadgeAppearance()
            }
        }
        .onChange(of: session.deskRequest) { _, request in
            if request != nil {
                selection = .desk
            }
        }
    }

    private var codeTab: some View {
        NavigationStack {
            ServerGate {
                if let credentials = session.credentials {
                    CodingTabView(
                        credentials: credentials,
                        store: session.store,
                        transport: session.transport
                    )
                    .id(credentials)
                }
            }
            .navigationTitle("Code")
        }
        .tabItem {
            Label(
                "Code",
                systemImage: "chevron.left.forwardslash.chevron.right"
            )
        }
        .tag(AppTab.code)
        .badge(session.codingUnseenCount)
    }

    private var deskTab: some View {
        NavigationStack {
            ServerGate {
                if let credentials = session.credentials {
                    DeskListView(
                        credentials: credentials,
                        transport: session.transport,
                        deskRequest: $session.deskRequest,
                        onSummaryRefresh: {
                            Task { @MainActor in
                                await session.refreshSummary()
                            }
                        }
                    )
                    .id(credentials)
                }
            }
            .navigationTitle("Desk")
        }
        .tabItem {
            Label("Desk", systemImage: "tray.full")
        }
        .tag(AppTab.desk)
        .badge(deskWaitingCount)
    }

    private var conductorTab: some View {
        NavigationStack {
            ServerGate {
                if let credentials = session.credentials {
                    ConductorChatsView(
                        credentials: credentials,
                        transport: session.transport
                    )
                    .id(credentials)
                }
            }
            .navigationTitle("Conductor")
        }
        .tabItem {
            Label("Conductor", systemImage: "bubble.left.and.bubble.right")
        }
        .tag(AppTab.conductor)
    }

    private var runsTab: some View {
        NavigationStack {
            ServerGate {
                RunsTabView()
            }
            .navigationTitle("Runs")
        }
        .tabItem {
            Label("Runs", systemImage: "play.circle")
        }
        .tag(AppTab.runs)
    }

    private var settingsTab: some View {
        NavigationStack {
            SettingsTabView()
                .navigationTitle("Settings")
        }
        .tabItem {
            Label("Settings", systemImage: "gearshape")
        }
        .tag(AppTab.settings)
    }

    private var deskWaitingCount: Int {
        session.summary?.counts.deskWaiting ?? 0
    }
}

/// Passes the root view's colour scheme to the theme store, at first appearance and on change.
/// The app-level environment does not reliably carry the window's scheme, so this view sits
/// inside the WindowGroup.
private struct SystemAppearanceReader<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        content()
            .onChange(of: colorScheme, initial: true) { _, newScheme in
                ThemeStore.shared.setSystemIsDark(newScheme == .dark)
            }
    }
}

#if DEBUG
/// Exposes the window's live UIKit interface style to UI tests launched with `-ui-fixtures`.
/// The value is read from the window's trait collection, not from `ThemeStore` or SwiftUI's
/// colour scheme, so the test can tell a lost Simulator appearance change from an app that misses it.
private struct WindowStyleAccessibilityView: UIViewRepresentable {
    func makeUIView(context: Context) -> WindowStyleAccessibilityElement {
        WindowStyleAccessibilityElement()
    }

    func updateUIView(_ uiView: WindowStyleAccessibilityElement, context: Context) {}
}

private final class WindowStyleAccessibilityElement: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = "window-appearance-style"
        accessibilityLabel = "Window appearance style"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var accessibilityValue: String? {
        get {
            switch (window ?? self).traitCollection.userInterfaceStyle {
            case .dark:
                return "dark"
            case .light:
                return "light"
            case .unspecified:
                return "unspecified"
            @unknown default:
                return "unknown"
            }
        }
        set {}
    }
}
#endif

/// Shows the content once a server is paired. Otherwise it offers Connect server, which opens the Change Server sheet.
struct ServerGate<Content: View>: View {
    @EnvironmentObject private var session: AppSession
    @State private var showingConnection = false
    private let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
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
                    showingConnection = true
                } label: {
                    Text("Connect server")
                        .foregroundStyle(Theme.primaryForeground)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .sheet(isPresented: $showingConnection) {
                ConnectionSheet()
                    .environmentObject(session)
            }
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

@MainActor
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

func countText(_ value: Int?) -> String {
    guard let value else {
        return "—"
    }
    return String(value)
}

@MainActor
func countColor(_ value: Int?, highlightWhenPositive: Bool = false) -> Color {
    guard let value else {
        return Theme.mutedForeground
    }
    if value == 0 {
        return Theme.mutedForeground
    }
    return highlightWhenPositive ? Theme.needsYou : Theme.foreground
}
