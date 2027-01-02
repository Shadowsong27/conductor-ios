import Foundation

public protocol PreferenceStore {
    func integer(forKey key: String) -> Int
    func string(forKey key: String) -> String?
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
}

extension UserDefaults: PreferenceStore {}

public enum RefreshInterval: Int, CaseIterable, Sendable, Equatable, Hashable {
    case off = 0
    case fifteen = 15
    case thirty = 30
    case sixty = 60

    public var seconds: TimeInterval {
        TimeInterval(rawValue)
    }
}

public final class AppPreferences {
    public static let refreshIntervalKey = "refresh.intervalSeconds"
    public static let runsWindowKey = "runs.window"
    public static let roadmapProjectIDKey = "roadmap.projectId"
    public static let themeModeKey = "theme.mode"
    public static let lightThemeKey = "theme.light"
    public static let darkThemeKey = "theme.dark"

    private let store: PreferenceStore

    public init(store: PreferenceStore) {
        self.store = store
    }

    public var refreshInterval: RefreshInterval {
        get {
            guard store.object(forKey: Self.refreshIntervalKey) != nil else {
                return .thirty
            }
            return RefreshInterval(rawValue: store.integer(forKey: Self.refreshIntervalKey)) ?? .thirty
        }
        set {
            store.set(newValue.rawValue, forKey: Self.refreshIntervalKey)
        }
    }

    public var runsWindow: RunsWindow {
        get {
            guard let raw = store.string(forKey: Self.runsWindowKey) else {
                return .day
            }
            return RunsWindow(rawValue: raw) ?? .day
        }
        set {
            store.set(newValue.rawValue, forKey: Self.runsWindowKey)
        }
    }

    /// The project the Roadmap last showed (its id). Blank or missing reads nil.
    public var roadmapProjectID: String? {
        get {
            trimmedNonEmpty(store.string(forKey: Self.roadmapProjectIDKey))
        }
        set {
            store.set(newValue, forKey: Self.roadmapProjectIDKey)
        }
    }

    /// The stored theme choice. Missing or unknown values fall back to the defaults.
    /// A light slot must hold a light theme and a dark slot a dark theme.
    public var themeSelection: ThemeSelection {
        get {
            let mode = store.string(forKey: Self.themeModeKey)
                .flatMap { ThemeMode(rawValue: $0) } ?? ThemeSelection.default.mode
            let light = Self.theme(store.string(forKey: Self.lightThemeKey), kind: .light)
                ?? ThemeSelection.default.light
            let dark = Self.theme(store.string(forKey: Self.darkThemeKey), kind: .dark)
                ?? ThemeSelection.default.dark
            return ThemeSelection(mode: mode, light: light, dark: dark)
        }
        set {
            store.set(newValue.mode.rawValue, forKey: Self.themeModeKey)
            store.set(newValue.light.rawValue, forKey: Self.lightThemeKey)
            store.set(newValue.dark.rawValue, forKey: Self.darkThemeKey)
        }
    }

    private static func theme(_ raw: String?, kind: ThemeKind) -> ThemeID? {
        guard let raw, let id = ThemeID(rawValue: raw), id.palette.kind == kind else {
            return nil
        }
        return id
    }
}
