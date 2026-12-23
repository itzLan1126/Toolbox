import XCTest
@testable import Toolbox

final class SettingsStoreTests: XCTestCase {
    @MainActor func testHostIsolatesTestPreferences() {
        XCTAssertTrue(SettingsStore.isTesting)
        XCTAssertFalse(SettingsStore.appDefaults === UserDefaults.standard)
    }
}
