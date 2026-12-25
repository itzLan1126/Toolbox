import IOKit.pwr_mgt
import IOKit.ps
import notify
import ServiceManagement
import SwiftUI

enum AwakeMode: String, CaseIterable, SelectionOption {
    case never, always, adapter

    var title: String {
        switch self {
        case .never: String(localized: "awake.never", defaultValue: "Off")
        case .always: String(localized: "Always")
        case .adapter: String(localized: "Plugged In")
        }
    }

    func command(onAC: Bool) -> SleepCommand {
        switch self {
        case .never: .stop
        case .always: .enable
        case .adapter: onAC ? .enable : .pause
        }
    }
}

@MainActor @Observable
final class KeepAwakeFeature: SelectionFeature {
    let id = "keepAwake"
    let title = String(localized: "Keep Awake")
    let systemImage = "cup.and.saucer.fill"
    let tint = Color.brown
    private let power: PowerSource
    private var device: PowerSource.Device
    var options: [AwakeMode] { device == .desktop ? [.never, .always] : AwakeMode.allCases }
    private(set) var current = AwakeMode.never
    private(set) var isApplying = false

    private enum Issue { case failed, service, conflict }

    private(set) var needsBackgroundApproval = false
    var isWaiting: Bool { pendingApproval != nil }

    private let defaults: UserDefaults
    private let client: HelperClient
    private var savedMode: AwakeMode { defaults.string(forKey: id).flatMap(AwakeMode.init) ?? .never }
    private var pendingApproval: AwakeMode?
    private var hasReconnected = false
    private var idleAssertion: IOPMAssertionID?
    @ObservationIgnored private var progressPanel: NSPanel?
    @ObservationIgnored private var stopObserving: (() -> Void)?

    init(defaults: UserDefaults = .standard, power: PowerSource = PowerSource(), client: HelperClient? = nil) {
        self.client = client ?? HelperClient(defaults: defaults)
        self.defaults = defaults
        self.power = power
        device = power.detect()
        refreshApproval()
    }

    private func refreshApproval() {
        needsBackgroundApproval = device == .portable && !client.checkApproval()
    }

    private func requiresApproval(_ error: Error) -> Bool {
        let failure = error as NSError
        return error as? HelperError == .approvalRequired ||
            (failure.domain == "SMAppServiceErrorDomain" && failure.code == 1)
    }

    func openApprovalSettings(open: () -> Void = SMAppService.openSystemSettingsLoginItems) {
        guard needsBackgroundApproval, !isApplying else { return }
        // Register first so Login Items can list the helper without starting a wake session.
        do {
            try client.registerIfNeeded()
        } catch {
            guard requiresApproval(error) else {
                report(.failed)
                return
            }
        }
        refreshApproval()
        open()
    }

    deinit { stopObserving?() }

    func restore() {
        client.onDisconnect = { [weak self] in self?.reconcile() }
        if savedMode == .never { select(.never) }
        else { apply(savedMode) }
    }

    func prepareDevice(for next: AwakeMode) throws {
        if device == .unknown { device = power.detect() }
        guard device != .unknown, options.contains(next) else { throw SleepError.unavailable }
        if next == .adapter, stopObserving == nil {
            stopObserving = try power.observe { [weak self] in self?.reconcile() }
        }
    }

    /// Recheck power and connection changes deferred during updates.
    private func reconcile() {
        guard !isApplying, device == .portable, current != .never else { return }
        if client.appliedSleep == .stop {
            // Limit reconnects to avoid crash loops.
            if hasReconnected {
                save(.never)
                hasReconnected = false
                // Revoking approval also disconnects the helper; that is the user's choice, not a failure.
                apply(.never, reporting: client.awaitingApproval ? nil : .failed)
            } else {
                hasReconnected = true
                apply(current)
            }
        } else if client.appliedSleep != current.command(onAC: power.onAC()) {
            apply(current)
        }
    }

    // Activation and menu opening can both signal a return.
    func resumeAfterApproval() {
        refreshApproval()
        guard !isApplying, let next = pendingApproval, !client.awaitingApproval else { return }
        pendingApproval = nil
        apply(next)
    }

    func cancelApproval() async throws {
        pendingApproval = nil
        guard current == .never else { return }
        save(.never)
        try await client.cleanup()
    }

    func select(_ next: AwakeMode) {
        guard !isApplying, options.contains(next) else { return }
        hasReconnected = false
        pendingApproval = nil
        if next == current {
            guard next == .never else { return }
            if savedMode != .never { save(.never) }
            guard device != .desktop, client.needsCleanup else { return }
        }
        apply(next)
    }

    private func apply(_ next: AwakeMode, reporting initialIssue: Issue? = nil) {
        isApplying = true
        Task {
            var issue = initialIssue
            var retry = false
            defer {
                refreshApproval()
                isApplying = false
                if retry { select(next) } else { reconcile() }
            }
            do {
                try prepareDevice(for: next)
                if device == .portable {
                    try await withProgress { try await applyPortable(next) }
                } else {
                    try applyDesktop(next == .always)
                    save(next)
                }
            } catch where pendingApproval != nil {
                // Canceling unregisters the helper, which hides a revoked approval.
                refreshApproval()
                let appName = Bundle.main.bundleURL.deletingPathExtension().lastPathComponent
                let response = showAlert(
                    badge: ("lock.fill", .systemBlue),
                    title: String(localized: "Allow background activity"),
                    message: String(localized: "In System Settings, turn on “\(appName)” in the background activity list. Your choice will apply automatically."),
                    buttons: [String(localized: "Open System Settings"), String(localized: "Cancel")]
                )
                if response == .alertFirstButtonReturn {
                    SMAppService.openSystemSettingsLoginItems()
                } else {
                    do { try await cancelApproval() }
                    catch { _ = await checkRecovery() }
                }
            } catch {
                pendingApproval = nil
                if next != .never || device != .portable {
                    if error as? HelperError == .unavailable && client.isApproved {
                        issue = .service
                    } else if error as? HelperError != .approvalRequired {
                        issue = error as? SleepError == .conflict ? .conflict : .failed
                    }
                    if current == .never { save(.never) }
                }
                if device == .portable, client.appliedSleep == .stop, await checkRecovery() { return }
            }
            if let issue { retry = report(issue) }
        }
    }

    /// Returns whether the user chose to retry.
    @discardableResult
    private func report(_ issue: Issue) -> Bool {
        let title, message: String
        var buttons: [String] = []
        switch issue {
        case .conflict:
            title = String(localized: "Conflict")
            message = String(localized: "Another app or system setting is already preventing sleep. Turn it off first.")
        case .service:
            title = String(localized: "No response")
            message = String(localized: "Background activity is allowed, but the service didn’t respond. Please try again.")
            buttons = [String(localized: "Retry"), String(localized: "OK")]
        case .failed:
            title = String(localized: "Failed")
            message = String(localized: "Toolbox couldn’t change the sleep setting.")
        }
        let response = showAlert(badge: ("exclamationmark.triangle.fill", .systemOrange), title: title, message: message, buttons: buttons)
        return response == .alertFirstButtonReturn && !buttons.isEmpty
    }

    /// Quick changes finish before the notice would appear.
    private func withProgress(_ work: () async throws -> Void) async rethrows {
        let notice = Task {
            try await Task.sleep(for: .seconds(1))
            try Task.checkCancellation()
            progressPanel = makeProgressPanel(String(localized: "Applying…"))
        }
        // Close it here: an alert that follows would block the task from doing so.
        defer {
            notice.cancel()
            progressPanel?.close()
            progressPanel = nil
        }
        try await work()
    }

    /// Returns whether it showed an alert.
    private func checkRecovery() async -> Bool {
        guard client.sleepMayBeDisabled else { return false }
        save(.never)
        // A failed unregister is safe to defer once sleep has been restored.
        try? await client.applySleep(.stop)
        var alerted = false
        while client.sleepMayBeDisabled {
            alerted = true
            let response = showAlert(
                badge: ("exclamationmark.triangle.fill", .systemOrange),
                title: String(localized: "Couldn’t restore sleep"),
                message: String(localized: "Your Mac may still be awake. Retry before closing the lid."),
                buttons: [String(localized: "Retry"), String(localized: "OK")]
            )
            guard response == .alertFirstButtonReturn else { break }
            try? await withProgress { try await client.applySleep(.stop) }
        }
        return alerted
    }

    func applyPortable(_ next: AwakeMode) async throws {
        // Remember explicit stops even if cleanup fails.
        if next == .never { save(.never) }
        do {
            try await client.applySleep(next.command(onAC: power.onAC())) {
                current != next ? current.command(onAC: power.onAC()) : nil
            }
            if next != .never { save(next) }
        } catch {
            // Reconnecting must not prompt for approval.
            if next != .never, current != next, requiresApproval(error) {
                pendingApproval = next
            }
            // Keep the saved mode on launch failure.
            if current != .never && client.appliedSleep == .stop { save(.never) }
            throw error
        }
    }

    private func save(_ value: AwakeMode) {
        current = value
        defaults.set(value.rawValue, forKey: id)
    }

    private func applyDesktop(_ enabled: Bool) throws {
        if enabled {
            var value: IOPMAssertionID = 0
            guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn), "Toolbox Keep Awake" as CFString, &value) == kIOReturnSuccess
            else { throw SleepError.unavailable }
            idleAssertion = value
        } else if let value = idleAssertion {
            guard IOPMAssertionRelease(value) == kIOReturnSuccess else { throw SleepError.unavailable }
            idleAssertion = nil
        }
    }
}

struct PowerSource {
    enum Device { case desktop, portable, unknown }

    var detect: () -> Device = {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return .unknown }
        let hasBattery = list.contains { source in
            let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any]
            return details?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
        return hasBattery ? .portable : .desktop
    }

    var onAC: () -> Bool = {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSACPowerValue
    }

    var observe: (@escaping @MainActor () -> Void) throws -> () -> Void = { changed in
        var token: Int32 = 0
        guard notify_register_dispatch(kIOPSNotifyPowerSource, &token, .main, { _ in
            MainActor.assumeIsolated { changed() }
        }) == NOTIFY_STATUS_OK else { throw SleepError.unavailable }
        return { notify_cancel(token) }
    }
}
