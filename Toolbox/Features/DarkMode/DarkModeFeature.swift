import SwiftUI

/// Switches the whole system between light and dark. With Auto selected, the system takes over again at its next change, as with Control Center's switch.
@MainActor @Observable
final class DarkModeFeature: ToggleFeature {
    let id = "darkMode"
    let title = String(localized: "Dark Mode")
    let systemImage = "moon.fill"
    let tint = Color.purple

    private let read: () -> Bool
    private let write: (Bool) -> Void
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?

    private(set) var isOn: Bool

    init(read: @escaping () -> Bool, write: @escaping (Bool) -> Void) {
        self.read = read
        self.write = write
        isOn = read()
        // Follows changes made in System Settings, Control Center or by Auto.
        appearanceObservation = NSApplication.shared.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.isOn = read() }
        }
    }

    /// macOS has no public API for this, so look up SkyLight's private functions; `nil` if a future macOS drops them.
    convenience init?() {
        guard let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let getter = dlsym(skyLight, "SLSGetAppearanceThemeLegacy"),
              let setter = dlsym(skyLight, "SLSSetAppearanceThemeLegacy") else { return nil }
        self.init(read: unsafeBitCast(getter, to: (@convention(c) () -> Bool).self),
                  write: unsafeBitCast(setter, to: (@convention(c) (Bool) -> Void).self))
    }

    func toggle() {
        setOn(!read())
    }

    func setOn(_ on: Bool) {
        write(on)
        isOn = read()
    }
}
