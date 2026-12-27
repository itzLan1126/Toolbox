import AppKit
import ApplicationServices
import Observation

enum Permission {
    case accessibility

    var title: String {
        switch self {
        case .accessibility: String(localized: "Accessibility")
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        }
    }
}

/// Checks permissions and guides the user to grant them. Never prompts on its own.
@MainActor
enum Permissions {
    static let didSettle = Notification.Name("Permissions.didSettle")

    static func isGranted(_ permission: Permission) -> Bool {
        switch permission {
        case .accessibility: PermissionMonitor.shared.accessibilityGranted
        }
    }

    static func checkNow(_ permission: Permission) -> Bool {
        PermissionMonitor.shared.refresh()
        return isGranted(permission)
    }

    static func recheck() {
        PermissionMonitor.shared.schedule()
    }

    static func openSystemSettings(for permission: Permission) {
        switch permission {
        case .accessibility:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    static func requestWithAlert(_ permission: Permission, reason: String) {
        let response = showAlert(
            badge: (permission.symbol, .systemBlue),
            title: String(localized: "Allow \(permission.title) access"),
            message: reason,
            buttons: [String(localized: "Open System Settings"), String(localized: "Cancel")]
        )
        if response == .alertFirstButtonReturn {
            openSystemSettings(for: permission)
        }
    }
}

@MainActor @Observable
final class PermissionMonitor {
    static let shared = PermissionMonitor(probe: canUseAccessibility)

    private(set) var accessibilityGranted: Bool
    @ObservationIgnored private let probe: () -> Bool
    @ObservationIgnored private var pendingCheck: DispatchWorkItem?

    init(probe: @escaping () -> Bool) {
        self.probe = probe
        accessibilityGranted = probe()
        let onChange: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
        _ = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main, using: onChange
        )
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: onChange
        )
    }

    /// Only writes on change, so views reading the cache don't re-render for nothing.
    func refresh() {
        let granted = probe()
        if granted != accessibilityGranted { accessibilityGranted = granted }
    }

    func schedule() {
        pendingCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingCheck = nil
                self.refresh()
                NotificationCenter.default.post(name: Permissions.didSettle, object: nil)
            }
        }
        pendingCheck = check
        // Accessibility trust can lag behind the system notification.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
    }

    /// `AXIsProcessTrusted()` can keep its first answer for the life of the process, so a revoke or grant
    /// goes unnoticed until relaunch; a listen-only event tap probe passes even without the permission. A real AX call
    /// is checked live, so ask the Dock (always running) for its role. Without a Dock, this falls back to the cached check.
    nonisolated private static func canUseAccessibility() -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return AXIsProcessTrusted() }
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(AXUIElementCreateApplication(dock.processIdentifier), kAXRoleAttribute as CFString, &role) == .success
    }
}
