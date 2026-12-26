import AppKit
import XCTest
@testable import Toolbox

/// Uses a fake system value, so tests never change this Mac's appearance.
@MainActor
final class DarkModeTests: XCTestCase {
    private var systemIsDark = false

    private func makeFeature() -> DarkModeFeature {
        DarkModeFeature(read: { self.systemIsDark }, write: { self.systemIsDark = $0 })
    }

    func testSwitchChangesTheSystem() {
        let feature = makeFeature()
        XCTAssertFalse(feature.isOn)
        feature.setOn(true)
        XCTAssertTrue(systemIsDark)
        XCTAssertTrue(feature.isOn)
    }

    func testSwitchShowsWhatTheSystemDid() {
        let feature = DarkModeFeature(read: { false }, write: { _ in })
        feature.setOn(true)
        XCTAssertFalse(feature.isOn)
    }

    func testShortcutInvertsTheSystemValue() {
        let feature: any ToggleFeature = makeFeature()
        systemIsDark = true // Changed elsewhere, not observed yet.
        feature.toggle()
        XCTAssertFalse(systemIsDark)
        XCTAssertFalse(feature.isOn)
    }

    func testFollowsChangesMadeElsewhere() {
        let original = NSApp.appearance
        defer { NSApp.appearance = original }
        NSApp.appearance = NSAppearance(named: .aqua)
        let feature = makeFeature()
        systemIsDark = true
        NSApp.appearance = NSAppearance(named: .darkAqua)
        XCTAssertTrue(feature.isOn)
    }

    func testOpenMenuFollowsAppearanceInBothDirections() {
        let original = NSApp.appearance
        defer { NSApp.appearance = original }
        NSApp.appearance = NSAppearance(named: .aqua)
        let controller = MenuBarController()
        let menu = controller.updateMenu(with: controller.settings.menuFeatures)
        menu.delegate = controller

        // Check the actual popup while AppKit is tracking it, before a reopen can mask stale colors.
        @MainActor func checkAppearance() {
            defer { menu.cancelTrackingWithoutAnimation() }
            let rows = menu.items.compactMap(\.view)
            XCTAssertFalse(rows.isEmpty)
            for name in [NSAppearance.Name.darkAqua, .aqua] {
                NSApp.appearance = NSAppearance(named: name)
                XCTAssertEqual(rows.first?.window?.effectiveAppearance.name, name)
                for row in rows { XCTAssertEqual(row.effectiveAppearance.name, name) }
            }
        }
        let timer = Timer(timeInterval: 0.05, repeats: false) { _ in
            MainActor.assumeIsolated { checkAppearance() }
        }
        RunLoop.main.add(timer, forMode: .eventTracking)
        _ = withExtendedLifetime(controller) {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        XCTAssertFalse(timer.isValid)
        timer.invalidate()
    }
}
