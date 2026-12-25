import SwiftUI

@main
@MainActor
struct ConductorMobileApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session = AppSession()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(session)
                .preferredColorScheme(.dark)
                .task {
                    await session.refreshSummary()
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
