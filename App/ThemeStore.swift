import ConductorCore
import SwiftUI
import UIKit

/// Holds the chosen theme in memory and writes every change to the device's preferences.
/// The in-memory copy is the source of truth, so a launch argument cannot undo a tap.
@MainActor
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    private(set) var selection: ThemeSelection
    private(set) var systemIsDark = false
    private let preferences: AppPreferences

    init(preferences: AppPreferences = AppPreferences(store: UserDefaults.standard)) {
        self.preferences = preferences
        selection = preferences.themeSelection
    }

    /// The theme on screen now.
    var themeID: ThemeID {
        selection.resolve(systemIsDark: systemIsDark)
    }

    var palette: ThemePalette {
        themeID.palette
    }

    func select(_ id: ThemeID) {
        update(selection.select(id))
    }

    func setMode(_ mode: ThemeMode) {
        var next = selection
        next.mode = mode
        update(next)
    }

    /// Called by the root view with its colour scheme, at first appearance and on change.
    func setSystemIsDark(_ isDark: Bool) {
        guard isDark != systemIsDark else { return }
        systemIsDark = isDark
        applyWindowStyle()
    }

    private func update(_ next: ThemeSelection) {
        selection = next
        preferences.themeSelection = next
        applyWindowStyle()
    }

    /// Sets the light or dark appearance of every window, so sheets, alerts and the keyboard match.
    /// System mode leaves the phone's own choice in place.
    func applyWindowStyle() {
        let style: UIUserInterfaceStyle
        switch selection.mode {
        case .system: style = .unspecified
        case .light: style = .light
        case .dark: style = .dark
        }
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.overrideUserInterfaceStyle = style
            }
        }
        applyBarAppearance()
    }

    /// Paints the navigation bar, the tab bar and the tab badge from the active theme.
    func applyBarAppearance() {
        let sidebar = UIColor(palette.sidebar)
        let foreground = UIColor(palette.foreground)

        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = sidebar
        navigation.titleTextAttributes = [.foregroundColor: foreground]
        navigation.largeTitleTextAttributes = [.foregroundColor: foreground]
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation
        UINavigationBar.appearance().tintColor = UIColor(palette.primary)

        let tabBar = UITabBarAppearance()
        tabBar.configureWithOpaqueBackground()
        tabBar.backgroundColor = sidebar
        UITabBar.appearance().standardAppearance = tabBar
        UITabBar.appearance().scrollEdgeAppearance = tabBar
        UITabBar.appearance().tintColor = UIColor(palette.primary)
        UITabBarItem.appearance().badgeColor = UIColor(palette.warning)
    }
}
