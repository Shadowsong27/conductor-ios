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
}
