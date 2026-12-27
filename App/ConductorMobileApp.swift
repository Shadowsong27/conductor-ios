import SwiftUI

@main
@MainActor
struct ConductorMobileApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var session = AppSession.launched()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(session)
                .task {
                    ThemeStore.shared.setSystemIsDark(colorScheme == .dark)
                    ThemeStore.shared.applyBarAppearance()
                    await session.refreshSummary()
                }
                .onChange(of: colorScheme) { _, newScheme in
                    ThemeStore.shared.setSystemIsDark(newScheme == .dark)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        Task { @MainActor in
                            await session.refreshSummary()
                        }
                    }
                }
        }
    }
}
