import CoreGraphics
import KeyboardShortcuts
import SwiftUI
import XCTest
@testable import Toolbox

final class ToolboxTests: XCTestCase {
    @MainActor func testRegisteredControlsUseTheirOwnFeature() {
        for feature in FeatureRegistry.all {
            switch feature.control {
            case .toggle(let toggle):
                XCTAssertTrue(toggle === feature)
            case .selection(let selection):
                XCTAssertTrue(selection === feature)
            }
        }
    }

    @MainActor func testKeepDisplayOnRestoresLastSwitchState() throws {
        let suiteName = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = KeepDisplayOnFeature(defaults: defaults)
        defer { first.setOn(false) }
        XCTAssertFalse(first.isOn)
        first.toggle()
        XCTAssertTrue(first.isOn)

        let restored = KeepDisplayOnFeature(defaults: defaults)
        XCTAssertTrue(restored.isOn)
        restored.setOn(false)
        XCTAssertFalse(restored.isOn)
        let next = KeepDisplayOnFeature(defaults: defaults)
        defer { next.setOn(false) }
        XCTAssertFalse(next.isOn)
    }

    @MainActor func testKeepDisplayOnRetriesFailedRestoreOnNextLaunch() throws {
        let suiteName = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(true, forKey: "keepDisplayOn")

        let failed = KeepDisplayOnFeature(defaults: defaults, createAssertion: { nil })
        XCTAssertFalse(failed.isOn)
        let retry = KeepDisplayOnFeature(defaults: defaults)
        defer { retry.setOn(false) }
        XCTAssertTrue(retry.isOn)
    }

    func testCleaningModeOnlyLetsPointerAndLeftClickThrough() {
        for type: CGEventType in [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged] {
            XCTAssertTrue(InputBlocker.allows(type), "\(type.rawValue)")
        }
        let blocked: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .scrollWheel,
                                      .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]
        for type in blocked { XCTAssertFalse(InputBlocker.allows(type), "\(type.rawValue)") }
        // Gesture / magnify / swipe / media keys (NSEvent types with no CGEventType case).
        for raw: UInt32 in [14, 29, 30, 31, 18, 34] {
            XCTAssertFalse(InputBlocker.allows(CGEventType(rawValue: raw)!), "\(raw)")
        }
    }

    func testCleaningModeBlocksMovementInScreenCorners() {
        // A second display to the left, so its coordinates are negative.
        let displays = [CGRect(x: 0, y: 0, width: 1600, height: 1200), CGRect(x: -1000, y: 200, width: 1000, height: 800)]
        let blocks = { (type: CGEventType, x: CGFloat, y: CGFloat) in
            InputBlocker.triggersHotCorner(type, at: CGPoint(x: x, y: y), displays: displays)
        }
        for (x, y): (CGFloat, CGFloat) in [(0, 0), (1599, 0), (0, 1199), (1599.9, 1199.9), (7, 7),
                                          (-1000, 200), (-1, 200), (-1000, 999), (-1, 999)] {
            XCTAssertTrue(blocks(.mouseMoved, x, y), "\(x), \(y)")
            XCTAssertTrue(blocks(.leftMouseDragged, x, y), "\(x), \(y)")
            XCTAssertFalse(blocks(.leftMouseDown, x, y), "\(x), \(y)")
            XCTAssertFalse(blocks(.leftMouseUp, x, y), "\(x), \(y)")
        }
        // Center, edges away from corners, and just outside the margin.
        for (x, y): (CGFloat, CGFloat) in [(800, 600), (800, 0), (0, 600), (1599, 600), (8, 8), (-500, 200)] {
            XCTAssertFalse(blocks(.mouseMoved, x, y), "\(x), \(y)")
        }
    }

    @MainActor func testMenuVisibilityAndOrder() {
        let suiteName = UUID().uuidString
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(suiteName: suiteName)
        XCTAssertEqual(store.menuFeatures.map(\.id), ["keepDisplayOn", "hiddenFiles", "cleaningMode", "keepAwake", "darkMode"])

        store.setShownInMenu("hiddenFiles", false)
        XCTAssertEqual(store.menuFeatures.map(\.id), ["keepDisplayOn", "cleaningMode", "keepAwake", "darkMode"])
        XCTAssertEqual(store.hiddenFeatures.map(\.id), ["hiddenFiles"])

        store.moveMenuFeature("cleaningMode", onto: "keepDisplayOn")
        XCTAssertEqual(store.menuFeatures.map(\.id), ["cleaningMode", "keepDisplayOn", "keepAwake", "darkMode"])

        // Persists across launches.
        XCTAssertEqual(SettingsStore(suiteName: suiteName).menuFeatures.map(\.id), ["cleaningMode", "keepDisplayOn", "keepAwake", "darkMode"])
    }

    @MainActor func testMoveMenuFeatureMovesUpAndDown() {
        let suiteName = UUID().uuidString
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(suiteName: suiteName)
        store.moveMenuFeature("keepAwake", onto: "keepDisplayOn")
        XCTAssertEqual(store.menuFeatures.map(\.id), ["keepAwake", "keepDisplayOn", "hiddenFiles", "cleaningMode", "darkMode"])

        store.moveMenuFeature("keepAwake", onto: "cleaningMode")
        XCTAssertEqual(store.menuFeatures.map(\.id), ["keepDisplayOn", "hiddenFiles", "cleaningMode", "keepAwake", "darkMode"])
    }

    @MainActor func testMoveMenuFeatureIgnoresSelfAndUnknownIDs() {
        let suiteName = UUID().uuidString
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(suiteName: suiteName)
        store.moveMenuFeature("hiddenFiles", onto: "hiddenFiles")
        store.moveMenuFeature("missing", onto: "cleaningMode")
        store.moveMenuFeature("keepAwake", onto: "missing")

        XCTAssertEqual(store.menuFeatures.map(\.id), ["keepDisplayOn", "hiddenFiles", "cleaningMode", "keepAwake", "darkMode"])
        XCTAssertNil(UserDefaults().persistentDomain(forName: suiteName)?["menuOrder"])
    }

    @MainActor func testLanguageUsesSuiteDomain() throws {
        let suiteName = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = SettingsStore(suiteName: suiteName)
        XCTAssertNil(store.language)

        store.language = "fr"
        XCTAssertEqual(SettingsStore(suiteName: suiteName).language, "fr")

        store.language = nil
        XCTAssertNil(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"])
    }

    @MainActor func testPermissionIsCachedUntilRefreshed() {
        var granted = false
        var probes = 0
        let monitor = PermissionMonitor { probes += 1; return granted }
        XCTAssertFalse(monitor.accessibilityGranted)

        granted = true
        XCTAssertFalse(monitor.accessibilityGranted) // reading never asks the system
        XCTAssertEqual(probes, 1)

        monitor.refresh()
        XCTAssertTrue(monitor.accessibilityGranted)
        XCTAssertEqual(probes, 2)
    }

    @MainActor func testPermissionCacheIsFreshWhenSettled() {
        var granted = true
        let monitor = PermissionMonitor { granted }
        granted = false
        // Other monitors may settle too; wait for one where this monitor already saw the revoke.
        expectation(forNotification: Permissions.didSettle, object: nil) { _ in
            MainActor.assumeIsolated { !monitor.accessibilityGranted }
        }
        monitor.schedule()
        waitForExpectations(timeout: 2)
    }

    @MainActor func testHiddenFilesShortcutTogglesExternallyChangedPreference() throws {
        let suiteName = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let key = "AppleShowAllFiles"

        for cached in [true, false] {
            defaults.set(cached, forKey: key)
            let feature: any ToggleFeature = HiddenFilesFeature(finder: suiteName as CFString)

            defaults.set(!cached, forKey: key)
            XCTAssertEqual(feature.isOn, cached) // No window gained focus to refresh the display.
            feature.toggle()
            XCTAssertEqual(defaults.bool(forKey: key), cached)
        }
    }

    @MainActor func testShortcutUsedByAnotherFeatureIsFound() {
        // Unique ids, because KeyboardShortcuts always stores in the standard defaults.
        let first = StubFeature(), second = StubFeature()
        let features: [any Feature] = [first, second]
        let shortcut = KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .option, .control])
        let owner = { (id: String) in ShortcutManager.feature(using: shortcut, besides: id, in: features)?.id }
        defer { KeyboardShortcuts.setShortcut(nil, for: .init(first.id)) }

        XCTAssertNil(owner(second.id))
        KeyboardShortcuts.setShortcut(shortcut, for: .init(first.id))
        XCTAssertEqual(owner(second.id), first.id)
        XCTAssertNil(owner(first.id)) // Recording its own shortcut again is fine.
        KeyboardShortcuts.setShortcut(.init(.j, modifiers: [.command, .option, .control]), for: .init(first.id))
        XCTAssertNil(owner(second.id))
    }

    func testReorderTargetCoversGapsAndOutside() {
        // Rows at y 0-40, 50-90, 100-140 with 10pt gaps.
        let frames = [0, 50, 100].map { CGRect(x: 0, y: $0, width: 100, height: 40) }
        let target = { (y: CGFloat, from: Int) in FeaturesSettingsView.reorderTarget(y: y, frames: frames, from: from) }
        XCTAssertNil(target(70, 1))      // still over itself
        XCTAssertEqual(target(45, 2), 1) // up into the gap above row 1 → passed row 1
        XCTAssertEqual(target(30, 2), 0) // up onto row 0
        XCTAssertEqual(target(-20, 2), 0) // above everything
        XCTAssertEqual(target(95, 0), 1) // down past row 1 into the gap
        XCTAssertEqual(target(105, 0), 2) // down onto row 2
        XCTAssertEqual(target(300, 0), 2) // below everything
    }
}

@MainActor @Observable
private final class StubFeature: ToggleFeature {
    let id = UUID().uuidString
    let title = "Stub"
    let systemImage = "circle"
    let tint = Color.gray
    let isOn = false
    func setOn(_ on: Bool) {}
}
