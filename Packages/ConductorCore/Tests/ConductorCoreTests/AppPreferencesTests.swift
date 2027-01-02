import XCTest
import ConductorCore

private final class InMemoryPreferenceStore: PreferenceStore {
    private var values: [String: Any] = [:]

    func integer(forKey key: String) -> Int {
        values[key] as? Int ?? 0
    }

    func string(forKey key: String) -> String? {
        values[key] as? String
    }

    func object(forKey key: String) -> Any? {
        values[key]
    }

    func set(_ value: Any?, forKey key: String) {
        if let value {
            values[key] = value
        } else {
            values.removeValue(forKey: key)
        }
    }
}

final class AppPreferencesTests: XCTestCase {
    func testStoresAndReadsIntervalAndWindow() {
        let store = InMemoryPreferenceStore()
        let preferences = AppPreferences(store: store)

        XCTAssertEqual(preferences.refreshInterval, .thirty)
        XCTAssertEqual(preferences.runsWindow, .day)

        preferences.refreshInterval = .fifteen
        preferences.runsWindow = .week

        let reloaded = AppPreferences(store: store)
        XCTAssertEqual(reloaded.refreshInterval, .fifteen)
        XCTAssertEqual(reloaded.runsWindow, .week)
        XCTAssertEqual(reloaded.refreshInterval.seconds, 15)
        XCTAssertEqual(store.integer(forKey: AppPreferences.refreshIntervalKey), 15)
        XCTAssertEqual(store.string(forKey: AppPreferences.runsWindowKey), "7d")

        reloaded.refreshInterval = .off
        XCTAssertEqual(AppPreferences(store: store).refreshInterval, .off)
        XCTAssertEqual(store.integer(forKey: AppPreferences.refreshIntervalKey), 0)

        XCTAssertEqual(preferences.themeSelection, .default)
        preferences.themeSelection = ThemeSelection(mode: .dark, light: .gruvboxLight, dark: .nord)
        let themed = AppPreferences(store: store).themeSelection
        XCTAssertEqual(themed, ThemeSelection(mode: .dark, light: .gruvboxLight, dark: .nord))

        XCTAssertNil(AppPreferences(store: InMemoryPreferenceStore()).roadmapProjectID)
        preferences.roadmapProjectID = "p1"
        XCTAssertEqual(AppPreferences(store: store).roadmapProjectID, "p1")
        preferences.roadmapProjectID = "  "
        XCTAssertNil(AppPreferences(store: store).roadmapProjectID)
        preferences.roadmapProjectID = "p1"
        preferences.roadmapProjectID = nil
        XCTAssertNil(AppPreferences(store: store).roadmapProjectID)
    }

    func testOutOfSetStoredValuesFallBackToDefaults() {
        let store = InMemoryPreferenceStore()
        store.set(45, forKey: AppPreferences.refreshIntervalKey)
        store.set("30d", forKey: AppPreferences.runsWindowKey)

        let preferences = AppPreferences(store: store)
        XCTAssertEqual(preferences.refreshInterval, .thirty)
        XCTAssertEqual(preferences.runsWindow, .day)

        store.set("auto", forKey: AppPreferences.themeModeKey)
        store.set("nord", forKey: AppPreferences.lightThemeKey)
        store.set("missing", forKey: AppPreferences.darkThemeKey)
        XCTAssertEqual(AppPreferences(store: store).themeSelection, .default)
    }
}
