import XCTest
@testable import Toolbox

final class SettingsStoreTests: XCTestCase {
    @MainActor func testHostIsolatesTestPreferences() {
        XCTAssertTrue(SettingsStore.isTesting)
        XCTAssertFalse(SettingsStore.appDefaults === UserDefaults.standard)
    }

    @MainActor func testSettingsPreserveExistingPreferences() throws {
        let suite = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set(true, forKey: "keepAwake")
        prefs.set("old", forKey: "KeyboardShortcuts_keepAwake")
        prefs.set("other", forKey: "KeyboardShortcuts_hiddenFiles")
        prefs.set(["cleaningMode", "keepAwake", "hiddenFiles"], forKey: "menuOrder")
        prefs.set(["hiddenFiles", "keepAwake"], forKey: "hiddenInMenu")
        let store = SettingsStore(suiteName: suite)
        XCTAssertEqual(store.orderedFeatures.map(\.id), ["cleaningMode", "keepAwake", "hiddenFiles", "keepDisplayOn", "darkMode"])
        XCTAssertEqual(store.hiddenFeatures.map(\.id), ["keepAwake", "hiddenFiles"])
        XCTAssertTrue(prefs.bool(forKey: "keepAwake"))
        XCTAssertEqual(prefs.string(forKey: "KeyboardShortcuts_keepAwake"), "old")
        XCTAssertEqual(prefs.string(forKey: "KeyboardShortcuts_hiddenFiles"), "other")
        prefs.set("adapter", forKey: "keepAwake")
        XCTAssertEqual(SettingsStore(suiteName: suite).hiddenFeatures.map(\.id), ["keepAwake", "hiddenFiles"])
        XCTAssertEqual(prefs.string(forKey: "keepAwake"), "adapter")
    }
}
