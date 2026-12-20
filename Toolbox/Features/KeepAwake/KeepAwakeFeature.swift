import IOKit.pwr_mgt
import SwiftUI

/// Holds a PreventUserIdleDisplaySleep assertion while on. The system drops it if the process exits.
@MainActor @Observable
final class KeepAwakeFeature: Feature {
    let id = "keepAwake"
    let title = String(localized: "Keep Awake")
    let systemImage = "sun.max.fill"
    let tint = Color.orange

    private let defaults: UserDefaults
    private let createAssertion: () -> IOPMAssertionID?
    private var assertionID: IOPMAssertionID?
    var isOn: Bool { assertionID != nil }

    init(defaults: UserDefaults = .standard,
         createAssertion: @escaping () -> IOPMAssertionID? = KeepAwakeFeature.requestAssertion) {
        self.defaults = defaults
        self.createAssertion = createAssertion
        if defaults.bool(forKey: id) {
            assertionID = createAssertion()
        }
    }

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        if let assertionID {
            guard IOPMAssertionRelease(assertionID) == kIOReturnSuccess else { return }
            self.assertionID = nil
        } else {
            guard let id = createAssertion() else { return }
            assertionID = id
        }
        defaults.set(on, forKey: id)
    }

    private nonisolated static func requestAssertion() -> IOPMAssertionID? {
        var id: IOPMAssertionID = 0
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Toolbox Keep Awake" as CFString,
            &id
        )
        return result == kIOReturnSuccess ? id : nil
    }
}
