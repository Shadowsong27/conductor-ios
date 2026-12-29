import OSLog
import SwiftUI
import UIKit

/// Temporary probe for HARN-5096. Logs each appearance layer once a second while `-ui-fixtures` runs.
/// It adds no view and no observed state.
@MainActor
enum AppearanceProbe {
    private static let logger = Logger(subsystem: "appearance-probe", category: "appearance")
    private static var timer: Timer?
    private static var lastColorScheme = "unknown"

    static func startIfNeeded() {
        guard ProcessInfo.processInfo.arguments.contains("-ui-fixtures"), timer == nil else { return }
        logNow()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                AppearanceProbe.logNow()
            }
        }
    }

    static func recordColorScheme(_ scheme: ColorScheme) {
        lastColorScheme = scheme == .dark ? "dark" : "light"
    }

    private static func logNow() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let sceneStyles = scenes.map { styleName($0.traitCollection.userInterfaceStyle) }.joined(separator: ",")
        let windows = scenes.flatMap(\.windows)
        let windowStyles = windows.map { styleName($0.traitCollection.userInterfaceStyle) }.joined(separator: ",")
        let store = ThemeStore.shared
        let epoch = String(format: "%.3f", Date().timeIntervalSince1970)
        let line = "epoch=\(epoch) scene=\(sceneStyles.isEmpty ? "none" : sceneStyles) window=\(windowStyles.isEmpty ? "none" : windowStyles) colorScheme=\(lastColorScheme) systemIsDark=\(store.systemIsDark) themeID=\(store.themeID.rawValue)"
        logger.notice("\(line, privacy: .public)")
    }

    private static func styleName(_ style: UIUserInterfaceStyle) -> String {
        switch style {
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
}
