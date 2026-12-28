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
        systemIsDark = UITraitCollection.current.userInterfaceStyle == .dark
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
        let mode = selection.mode
        for window in windows {
            switch mode {
            case .system:
                window.overrideUserInterfaceStyle = .unspecified
            case .light:
                window.overrideUserInterfaceStyle = .light
            case .dark:
                window.overrideUserInterfaceStyle = .dark
            }
        }
        applyBarAppearance()
    }

    /// Paints the navigation bar, the tab bar and the tab badge from the active theme.
    /// UIKit appearance proxies only reach bars created afterwards, so live bars are updated too.
    func applyBarAppearance() {
        let sidebar = UIColor(palette.sidebar)
        let border = UIColor(palette.border)
        let foreground = UIColor(palette.foreground)
        let muted = UIColor(palette.mutedForeground)
        let primary = UIColor(palette.primary)
        let warning = UIColor(palette.warning)

        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = sidebar
        navigation.shadowColor = border
        navigation.titleTextAttributes = [.foregroundColor: foreground]
        navigation.largeTitleTextAttributes = [.foregroundColor: foreground]
        let navigationProxy = UINavigationBar.appearance()
        navigationProxy.standardAppearance = navigation
        navigationProxy.scrollEdgeAppearance = navigation
        navigationProxy.compactAppearance = navigation
        navigationProxy.tintColor = primary

        let badgeText: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor(palette.background),
        ]
        let itemAppearance = UITabBarItemAppearance()
        itemAppearance.normal.iconColor = muted
        itemAppearance.normal.titleTextAttributes = [.foregroundColor: muted]
        itemAppearance.normal.badgeBackgroundColor = warning
        itemAppearance.normal.badgeTextAttributes = badgeText
        itemAppearance.selected.iconColor = primary
        itemAppearance.selected.titleTextAttributes = [.foregroundColor: primary]
        itemAppearance.selected.badgeBackgroundColor = warning
        itemAppearance.selected.badgeTextAttributes = badgeText
        itemAppearance.disabled.iconColor = muted
        itemAppearance.disabled.titleTextAttributes = [.foregroundColor: muted]
        itemAppearance.disabled.badgeBackgroundColor = warning
        itemAppearance.disabled.badgeTextAttributes = badgeText

        let tabBarAppearance = UITabBarAppearance()
        tabBarAppearance.configureWithOpaqueBackground()
        tabBarAppearance.backgroundColor = sidebar
        tabBarAppearance.shadowColor = border
        tabBarAppearance.stackedLayoutAppearance = itemAppearance
        tabBarAppearance.inlineLayoutAppearance = itemAppearance
        tabBarAppearance.compactInlineLayoutAppearance = itemAppearance
        let tabBarProxy = UITabBar.appearance()
        tabBarProxy.standardAppearance = tabBarAppearance
        tabBarProxy.scrollEdgeAppearance = tabBarAppearance
        tabBarProxy.tintColor = primary
        tabBarProxy.unselectedItemTintColor = muted
        tabBarProxy.backgroundColor = sidebar
        UITabBarItem.appearance().badgeColor = warning

        for window in windows {
            for view in Self.descendants(of: window) {
                if let navigationBar = view as? UINavigationBar {
                    navigationBar.standardAppearance = navigation
                    navigationBar.scrollEdgeAppearance = navigation
                    navigationBar.compactAppearance = navigation
                    navigationBar.tintColor = primary
                } else if let tabBar = view as? UITabBar {
                    tabBar.standardAppearance = tabBarAppearance
                    tabBar.scrollEdgeAppearance = tabBarAppearance
                    tabBar.tintColor = primary
                    tabBar.unselectedItemTintColor = muted
                    tabBar.backgroundColor = sidebar
                    tabBar.items?.forEach { $0.badgeColor = warning }
                }
            }
        }
    }

    private var windows: [UIWindow] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
    }

    private static func descendants(of view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap { descendants(of: $0) }
    }
}
