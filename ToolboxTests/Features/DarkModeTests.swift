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

    func testMainMenuAndShortcutPickerFollowAppearanceWhileOpen() async {
        let original = NSApp.appearance
        defer { NSApp.appearance = original }
        NSApp.appearance = NSAppearance(named: .aqua)
        let controller = MenuBarController()
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let menu = controller.updateMenu(with: controller.settings.menuFeatures)
        let checked = expectation(description: "Checked main menu and standalone picker")
        checked.expectedFulfillmentCount = 2

        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            MainActor.assumeIsolated {
                guard let popup = note.object as? NSMenu else { return }
                Self.checkAppearanceWhileTracking(popup, checked: checked)
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        controller.showPicker(for: FeatureRegistry.keepAwake)
        await fulfillment(of: [checked], timeout: 5)
    }

    private static func checkAppearanceWhileTracking(_ menu: NSMenu, checked: XCTestExpectation) {
        // External changes need the main queue to drain while the shortcut picker is open.
        var ready = !(menu is SelectionMenu)
        if !ready { DispatchQueue.main.async { ready = true } }
        let deadline = ContinuousClock.now + .seconds(2)
        @MainActor func check(_ timer: Timer) {
            let window = NSApp.windows.first { $0.isVisible && $0.level == .popUpMenu }
            guard (ready && window != nil) || ContinuousClock.now >= deadline else { return }
            timer.invalidate()
            defer {
                menu.cancelTrackingWithoutAnimation()
                checked.fulfill()
            }
            guard let window, let content = window.contentView else { return XCTFail("Menu did not appear") }
            XCTAssertTrue(ready, "Picker blocked the main queue")
            XCTAssertEqual(window.effectiveAppearance.name, NSApp.effectiveAppearance.name)
            for name in [NSAppearance.Name.darkAqua, .aqua] {
                NSApp.appearance = NSAppearance(named: name)
                XCTAssertEqual(window.effectiveAppearance.name, name)
                assertAppearance(content, matches: name)
            }
        }
        let timer = Timer(timeInterval: 0.02, repeats: true) { timer in
            MainActor.assumeIsolated { check(timer) }
        }
        RunLoop.main.add(timer, forMode: .eventTracking)
    }

    // Native separators and picker options aren't exposed through NSMenuItem.view.
    private static func assertAppearance(_ view: NSView, matches name: NSAppearance.Name) {
        XCTAssertEqual(view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), name, "\(type(of: view))")
        // SwiftUI updates the hosted controls on a later render pass.
        if view is MenuRowView { return }
        for child in view.subviews { assertAppearance(child, matches: name) }
    }
}
