import SwiftUI
import XCTest
@testable import Toolbox

final class SelectionMenuTests: XCTestCase {
    @MainActor func testShortcutOpensOnePickerAtATime() async throws {
        let controller = MenuBarController()
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let feature = FakeSelection(id: "shortcut")
        var openings: [[String]] = []
        onMenuOpen { menu in
            openings.append(menu.items.map(\.title))
            controller.showPicker(for: feature)
            Self.closeSoon(menu)
        }

        for expected in 1...2 {
            controller.showPicker(for: feature)
            controller.showPicker(for: feature)
            let deadline = ContinuousClock.now + .seconds(10)
            while openings.count < expected && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(openings, Array(repeating: ["Fake", "A", "B"], count: expected))
        }
    }

    @MainActor func testShortcutOpensThePickerWhileAnAlertIsOpen() async throws {
        let controller = MenuBarController()
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        var openedOverAlert: Bool?
        onMenuOpen { menu in
            openedOverAlert = NSApp.modalWindow != nil
            Self.closeSoon(menu)
        }

        let open = Timer(timeInterval: 0.05, repeats: false) { _ in
            MainActor.assumeIsolated { controller.showPicker(for: FakeSelection(id: "alert")) }
        }
        let close = Timer(timeInterval: 0.5, repeats: false) { _ in MainActor.assumeIsolated { NSApp.abortModal() } }
        for timer in [open, close] { RunLoop.main.add(timer, forMode: .modalPanel) }
        NSAlert().runModal()
        // A late picker must still be seen and closed, or it would block the next test.
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(openedOverAlert, true)
    }

    @MainActor func testRowSubmenuUsesTheOptionsOfItsOwnFeature() async throws {
        let features = [FakeSelection(id: "first"), FakeSelection(id: "second")]
        let menu = MenuBarController().updateMenu(with: features)
        let submenu = try XCTUnwrap(menu.items[1].submenu as? SelectionMenu)
        submenu.menuNeedsUpdate(submenu)
        XCTAssertEqual(submenu.items.map(\.title), ["A", "B"])
        XCTAssertEqual(submenu.items.map(\.state), [.on, .off])

        submenu.performActionForItem(at: 1)
        let deadline = ContinuousClock.now + .seconds(10)
        while features[1].current != .b && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(features.map(\.current), [.a, .b])

        features[1].isApplying = true
        submenu.menuNeedsUpdate(submenu)
        XCTAssertEqual(submenu.items.map(\.state), [.off, .on])
        XCTAssertFalse(submenu.items.contains(where: \.isEnabled))

        let pressReturn = {
            let row = try XCTUnwrap(submenu.items[0].view as? MenuRowView)
            row.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
            )))
            try await Task.sleep(for: .milliseconds(50))
        }
        try await pressReturn()
        XCTAssertEqual(features[1].current, .b)
        features[1].isApplying = false
        submenu.menuNeedsUpdate(submenu)
        try await pressReturn()
        XCTAssertEqual(features[1].current, .a)
    }

    @MainActor func testMainMenuAndShortcutPickerFollowAppearanceWhileOpen() async {
        let original = NSApp.appearance
        defer { NSApp.appearance = original }
        NSApp.appearance = NSAppearance(named: .aqua)
        let controller = MenuBarController()
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let menu = controller.updateMenu(with: controller.settings.menuFeatures)
        let checked = expectation(description: "Checked main menu and standalone picker")
        checked.expectedFulfillmentCount = 2

        onMenuOpen { Self.checkAppearanceWhileTracking($0, checked: checked) }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        controller.showPicker(for: FeatureRegistry.keepAwake)
        await fulfillment(of: [checked], timeout: 5)
    }

    @MainActor private static func checkAppearanceWhileTracking(_ menu: NSMenu, checked: XCTestExpectation) {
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
    @MainActor private static func assertAppearance(_ view: NSView, matches name: NSAppearance.Name) {
        XCTAssertEqual(view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]), name, "\(type(of: view))")
        // SwiftUI updates the hosted controls on a later render pass.
        if view is MenuRowView { return }
        for child in view.subviews { assertAppearance(child, matches: name) }
    }

    @MainActor private func onMenuOpen(_ action: @escaping @MainActor (NSMenu) -> Void) {
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { notification in
            MainActor.assumeIsolated {
                if let menu = notification.object as? NSMenu { action(menu) }
            }
        }
        addTeardownBlock { NotificationCenter.default.removeObserver(observer) }
    }

    @MainActor private static func closeSoon(_ menu: NSMenu) {
        let timer = Timer(timeInterval: 0.05, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTrackingWithoutAnimation() } }
        RunLoop.main.add(timer, forMode: .eventTracking)
    }
}

@MainActor @Observable
private final class FakeSelection: SelectionFeature {
    enum Option: String, SelectionOption {
        case a = "A", b = "B"
        var title: String { rawValue }
    }

    let id: String
    let title = "Fake"
    let systemImage = "circle"
    let options = [Option.a, .b]
    private(set) var current = Option.a
    let isActive = false
    var isApplying = false

    init(id: String) { self.id = id }
    func select(_ option: Option) { current = option }
}
