import ConductorCore
import Observation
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
    @ObservationIgnored private var appliedThemeID: ThemeID?
    @ObservationIgnored private var styledTabBars = NSHashTable<UITabBar>.weakObjects()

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
    /// Bars of tabs that are not selected sit in detached view hierarchies, so the view controller
    /// tree is walked as well as the window's view tree.
    func applyBarAppearance() {
        let styling = makeBarStyling()
        appliedThemeID = themeID
        styledTabBars.removeAllObjects()

        let navigationProxy = UINavigationBar.appearance()
        navigationProxy.standardAppearance = styling.navigationAppearance
        navigationProxy.scrollEdgeAppearance = styling.navigationAppearance
        navigationProxy.compactAppearance = styling.navigationAppearance
        navigationProxy.tintColor = styling.primary

        let tabBarProxy = UITabBar.appearance()
        tabBarProxy.standardAppearance = styling.tabBarAppearance
        tabBarProxy.scrollEdgeAppearance = styling.tabBarAppearance
        tabBarProxy.tintColor = styling.primary
        tabBarProxy.unselectedItemTintColor = styling.muted
        tabBarProxy.backgroundColor = styling.sidebar
        UITabBarItem.appearance().badgeColor = styling.warning

        for window in windows {
            for view in Self.descendants(of: window) {
                if let navigationBar = view as? UINavigationBar {
                    apply(styling, to: navigationBar)
                } else if let tabBar = view as? UITabBar {
                    apply(styling, to: tabBar)
                }
            }
            for controller in Self.viewControllers(in: window) {
                if let navigationController = controller as? UINavigationController {
                    apply(styling, to: navigationController.navigationBar)
                }
                if let tabBarController = controller as? UITabBarController {
                    apply(styling, to: tabBarController.tabBar)
                }
            }
        }
    }

    /// Updates the badge colour on the tab bars styled by the last `applyBarAppearance()`.
    /// Falls back to a full pass when the theme changed or no styled tab bar is still alive.
    func refreshBadgeAppearance() {
        if appliedThemeID != themeID || styledTabBars.allObjects.isEmpty {
            applyBarAppearance()
            return
        }
        let warning = UIColor(palette.warning)
        for tabBar in styledTabBars.allObjects {
            tabBar.items?.forEach { $0.badgeColor = warning }
        }
    }

    private struct BarStyling {
        let navigationAppearance: UINavigationBarAppearance
        let tabBarAppearance: UITabBarAppearance
        let sidebar: UIColor
        let muted: UIColor
        let primary: UIColor
        let warning: UIColor
    }

    private func makeBarStyling() -> BarStyling {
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

        let tabBar = UITabBarAppearance()
        tabBar.configureWithOpaqueBackground()
        tabBar.backgroundColor = sidebar
        tabBar.shadowColor = border
        tabBar.stackedLayoutAppearance = itemAppearance
        tabBar.inlineLayoutAppearance = itemAppearance
        tabBar.compactInlineLayoutAppearance = itemAppearance

        return BarStyling(
            navigationAppearance: navigation,
            tabBarAppearance: tabBar,
            sidebar: sidebar,
            muted: muted,
            primary: primary,
            warning: warning
        )
    }

    private func apply(_ styling: BarStyling, to bar: UINavigationBar) {
        bar.standardAppearance = styling.navigationAppearance
        bar.scrollEdgeAppearance = styling.navigationAppearance
        bar.compactAppearance = styling.navigationAppearance
        bar.tintColor = styling.primary
    }

    private func apply(_ styling: BarStyling, to bar: UITabBar) {
        bar.standardAppearance = styling.tabBarAppearance
        bar.scrollEdgeAppearance = styling.tabBarAppearance
        bar.tintColor = styling.primary
        bar.unselectedItemTintColor = styling.muted
        bar.backgroundColor = styling.sidebar
        bar.items?.forEach { $0.badgeColor = styling.warning }
        styledTabBars.add(bar)
    }

    private static func viewControllers(in window: UIWindow) -> [UIViewController] {
        guard let root = window.rootViewController else {
            return []
        }
        var controllers: [UIViewController] = []
        var pending: [UIViewController] = [root]
        while let controller = pending.popLast() {
            controllers.append(controller)
            pending.append(contentsOf: controller.children)
            if let presented = controller.presentedViewController {
                pending.append(presented)
            }
        }
        return controllers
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
