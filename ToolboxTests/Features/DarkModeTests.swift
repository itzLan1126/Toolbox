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
}
