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

    /// SF Symbol badged on the app icon when asking for it.
    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        }
    }
}

/// Checks permissions and guides the user to grant them. Never prompts on its own.
@MainActor
enum Permissions {
    /// Posted on the main thread once trust has settled after a change; read `isGranted` again.
    static let didSettle = Notification.Name("Permissions.didSettle")

    static func isGranted(_ permission: Permission) -> Bool {
        _ = PermissionMonitor.shared.revision
        return switch permission {
        case .accessibility: canUseAccessibility()
        }
    }

    /// ponytail: `AXIsProcessTrusted()` can keep its first answer for the life of the process, so a revoke or grant
    /// goes unnoticed until relaunch; a listen-only event tap probe passes even without the permission. A real AX call
    /// is checked live, so ask the Dock (always running) for its role. Ceiling: without a Dock, falls back to the cached check.
    private static func canUseAccessibility() -> Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return AXIsProcessTrusted() }
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(AXUIElementCreateApplication(dock.processIdentifier), kAXRoleAttribute as CFString, &role) == .success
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

    /// Native alert explaining why the permission is needed.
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
private final class PermissionMonitor {
    static let shared = PermissionMonitor()

    private(set) var revision = 0
    @ObservationIgnored private var pendingCheck: DispatchWorkItem?

    private init() {
        let onChange: @Sendable (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.schedule() }
        }
        // These observers live for the lifetime of the singleton.
        _ = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main, using: onChange
        )
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: onChange
        )
    }

    func schedule() {
        pendingCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingCheck = nil
                self.revision += 1
                NotificationCenter.default.post(name: Permissions.didSettle, object: nil)
            }
        }
        pendingCheck = check
        // Accessibility trust can lag behind the system notification.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: check)
    }
}
