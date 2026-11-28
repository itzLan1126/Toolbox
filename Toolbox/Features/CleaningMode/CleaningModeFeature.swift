import SwiftUI

/// Blocks keyboard/trackpad input behind a full-screen overlay until the user clicks Exit.
@MainActor @Observable
final class CleaningModeFeature: Feature {
    let id = "cleaningMode"
    let title = String(localized: "Cleaning Mode")
    let systemImage = "sparkles"
    let tint = Color.teal
    let requiredPermissions: [Permission] = [.accessibility]
    let closesMenu = true

    private var session: CleaningSession?
    var isOn: Bool { session != nil }

    /// Off is the same path as the overlay's Exit button. While on, input is blocked, so Exit is the only way there.
    func setOn(_ on: Bool) {
        guard on else { session?.end(); return }
        guard !isOn else { return }

        guard Permissions.isGranted(.accessibility) else {
            Permissions.requestWithAlert(.accessibility, reason: String(localized: "Cleaning Mode needs it to lock the screen and keyboard."))
            return
        }

        guard let session = CleaningSession(onEnd: { [weak self] endedSession in
            guard let self, self.session === endedSession else { return }
            self.session = nil
        }) else {
            NSApp.activate()
            let alert = NSAlert()
            alert.icon = AppInfo.icon(badge: ("exclamationmark", .systemOrange))
            alert.messageText = String(localized: "Couldn't start Cleaning Mode")
            alert.informativeText = String(localized: "Please try again.")
            alert.runModal()
            return
        }
        self.session = session
    }
}

@MainActor
private final class CleaningSession {
    private let blocker: InputBlocker
    private var overlay: CleaningOverlay?
    private var observers: [NSObjectProtocol] = []
    private var onEnd: ((CleaningSession) -> Void)?

    init?(onEnd: @escaping (CleaningSession) -> Void) {
        blocker = InputBlocker { Permissions.recheck() }
        guard blocker.start() else { return nil }
        self.onEnd = onEnd
        overlay = CleaningOverlay { [weak self] in self?.end() }

        let center = NotificationCenter.default
        let permissionObserver = center.addObserver(
            forName: Permissions.didSettle, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.onEnd != nil else { return }
                if Permissions.isGranted(.accessibility) {
                    self.blocker.reenable()
                } else {
                    self.end()
                }
            }
        }
        let screenObserver = center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.end() }
        }
        observers = [permissionObserver, screenObserver]
    }

    func end() {
        guard let onEnd else { return }
        self.onEnd = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        blocker.stop()
        overlay?.close()
        overlay = nil
        onEnd(self)
    }
}
