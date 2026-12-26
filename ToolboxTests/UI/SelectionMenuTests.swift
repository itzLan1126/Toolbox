import SwiftUI
import XCTest
@testable import Toolbox

final class SelectionMenuTests: XCTestCase {
    @MainActor func testShortcutOpensOnePickerAtATime() async throws {
        let controller = MenuBarController()
        controller.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        let feature = FakeSelection(id: "shortcut")
        var openings: [[String]] = []
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { notification in
            MainActor.assumeIsolated {
                guard let menu = notification.object as? NSMenu else { return }
                openings.append(menu.items.map(\.title))
                controller.showPicker(for: feature) // Ignored while the picker is open.
                let timer = Timer(timeInterval: 0.05, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTrackingWithoutAnimation() } }
                RunLoop.main.add(timer, forMode: .eventTracking)
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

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
        let observer = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { notification in
            MainActor.assumeIsolated {
                guard let menu = notification.object as? NSMenu else { return }
                openedOverAlert = NSApp.modalWindow != nil
                let timer = Timer(timeInterval: 0.05, repeats: false) { _ in MainActor.assumeIsolated { menu.cancelTrackingWithoutAnimation() } }
                RunLoop.main.add(timer, forMode: .eventTracking)
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }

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
    let tint = Color.gray
    let options = [Option.a, .b]
    private(set) var current = Option.a
    var isApplying = false

    init(id: String) { self.id = id }
    func select(_ option: Option) { current = option }
}
