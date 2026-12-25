import CryptoKit
import Foundation
import Security
import ServiceManagement

protocol HelperConnection {
    func makeConnection() -> NSXPCConnection
    var hasMarker: Bool { get }
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() async throws
}

extension SMAppService: HelperConnection {
    func makeConnection() -> NSXPCConnection {
        NSXPCConnection(machServiceName: helperID, options: .privileged)
    }

    var hasMarker: Bool { FileManager.default.fileExists(atPath: SleepOverride.systemMarker.path) }
}

enum SleepCommand { case enable, pause, stop }

@MainActor
final class HelperClient {
    private let service: any HelperConnection
    private let defaults: UserDefaults
    // Keep cleanup pending across launches.
    private(set) var needsCleanup: Bool {
        get { defaults.bool(forKey: "awakeCleanupPending") }
        set { defaults.set(newValue, forKey: "awakeCleanupPending") }
    }

    static func fingerprint(in bundle: URL) throws -> Data {
        let binary = bundle.appendingPathComponent("Contents/MacOS/Helper")
        let plist = bundle.appendingPathComponent("Contents/Library/LaunchDaemons/\(helperID).plist")
        // Use the native slice’s code directory so re-signing alone need not replace the daemon.
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(binary as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, [], &info) == errSecSuccess,
              let cdHash = (info as NSDictionary?)?[kSecCodeInfoUnique] as? Data
        else { throw HelperError.unavailable }
        return cdHash + Data(SHA256.hash(data: try Data(contentsOf: plist)))
    }

    private static let bundledFingerprint = Result { try fingerprint(in: Bundle.main.bundleURL) }
    private let repairWindow: Duration

    init(defaults: UserDefaults, service: any HelperConnection = SMAppService.daemon(plistName: helperID + ".plist"),
         repairWindow: Duration = .seconds(12)) {
        self.repairWindow = repairWindow
        self.defaults = defaults
        self.service = service
    }

    private var connection: NSXPCConnection?
    var isApproved: Bool { service.status == .enabled }
    var awaitingApproval: Bool { service.status == .requiresApproval }

    /// Unregistering hides the user's approval, so remember the last known answer.
    func checkApproval() -> Bool {
        if isApproved { defaults.set(true, forKey: "helperApproved") }
        else if awaitingApproval { defaults.set(false, forKey: "helperApproved") }
        return defaults.bool(forKey: "helperApproved")
    }

    private(set) var appliedSleep = SleepCommand.stop
    var onDisconnect: (() -> Void)?

    func registerIfNeeded() throws {
        // First registration can start at .notFound.
        if service.status == .notRegistered || service.status == .notFound {
            do { try service.register() } catch where service.status == .requiresApproval {}
            needsCleanup = true
        }
        switch service.status {
        case .enabled: return
        case .requiresApproval: throw HelperError.approvalRequired
        default: throw HelperError.unavailable
        }
    }

    /// Never replace the helper while its sleep marker exists.
    private func reregister() async throws {
        guard !service.hasMarker else { throw HelperError.unavailable }
        disconnect()
        if awaitingApproval { throw HelperError.approvalRequired }
        if isApproved {
            do { try await service.unregister() } catch { throw HelperError.unregisterFailed }
        }
        // smd can still return EPERM just after async unregistration completes.
        for attempt in 0...3 {
            do {
                try registerIfNeeded()
                return
            } catch let error as NSError where error.domain == "SMAppServiceErrorDomain" && error.code == 1 && attempt < 3 {
                try await Task.sleep(for: .milliseconds(400 << attempt))
            }
        }
    }

    private func connect() throws -> NSXPCConnection {
        if let connection { return connection }
        try registerIfNeeded()
        let channel = service.makeConnection()
        channel.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        channel.interruptionHandler = { [weak channel] in channel?.invalidate() }
        channel.invalidationHandler = { [weak self, weak channel] in
            Task { @MainActor in
                guard let self, let channel, self.connection === channel else { return }
                self.connection = nil
                guard self.appliedSleep != .stop else { return }
                self.appliedSleep = .stop
                self.needsCleanup = true
                self.onDisconnect?()
            }
        }
        connection = channel
        channel.resume()
        return channel
    }

    func applySleep(_ command: SleepCommand, rollback: () -> SleepCommand? = { nil }) async throws {
        if command == .stop {
            needsCleanup = true
            try await cleanup()
            return
        }

        do {
            try await requestSleep(command)
        } catch {
            if let previous = rollback(), previous != .stop, connection != nil,
               (try? await requestSleep(previous)) != nil {
                throw error
            }
            if appliedSleep != .stop { needsCleanup = true }
            appliedSleep = .stop
            // Without a connection, retry cleanup at launch.
            if needsCleanup, connection != nil { try await cleanup() } else { disconnect() }
            throw error
        }
    }

    private func requestSleep(_ command: SleepCommand) async throws {
        let fingerprint = try Self.bundledFingerprint.get()
        let changed = defaults.data(forKey: "helperFingerprint") != fingerprint
        let canReplace = connection == nil && !service.hasMarker
        let existing = isApproved && !needsCleanup
        if changed && existing && canReplace { try await reregister() }
        let start = ContinuousClock.now
        var reply = try await sendSleep(command == .enable)
        if reply == nil, awaitingApproval { throw HelperError.approvalRequired }
        if reply == nil {
            // macOS can change enabled to requiresApproval on the next launchd attempt.
            if canReplace && !service.hasMarker {
                try await Task.sleep(until: start + repairWindow, clock: .continuous)
                if awaitingApproval { throw HelperError.approvalRequired }
                if existing || changed { try await reregister() }
            }
            if existing || changed { reply = try await sendSleep(command == .enable) }
        }
        switch reply {
        case .applied: break
        case .conflict: throw SleepError.conflict
        case .failed: throw SleepError.unavailable
        default: throw awaitingApproval ? HelperError.approvalRequired : HelperError.unavailable
        }
        if changed && canReplace { defaults.set(fingerprint, forKey: "helperFingerprint") }
        stopRejected = false
        appliedSleep = command
        needsCleanup = false
    }

    var sleepMayBeDisabled: Bool { service.hasMarker || stopRejected }
    private var stopRejected = false

    func cleanup() async throws {
        guard needsCleanup else { return }
        appliedSleep = .stop
        defer { disconnect() }
        do {
            // Another client may own the helper. Check the marker if no reply arrives.
            if service.status == .enabled, let reply = try await sendSleep(false) {
                stopRejected = reply != .applied
            }
            guard !sleepMayBeDisabled else { throw HelperError.unavailable }
            if service.status != .notRegistered && service.status != .notFound {
                try await service.unregister()
            }
            needsCleanup = false
        } catch { throw HelperError.unregisterFailed }
    }

    private func disconnect() {
        connection?.invalidate()
        connection = nil
    }

    /// `nil` means the helper's state is unknown.
    private func sendSleep(_ enabled: Bool) async throws -> SleepReply? {
        let channel = try connect()
        // Stale launchd jobs can stall XPC indefinitely.
        let timeout = Task {
            try await Task.sleep(for: .seconds(8))
            channel.invalidate()
        }
        defer { timeout.cancel() }
        // XPC invokes exactly one callback.
        let reply: SleepReply? = await withCheckedContinuation { continuation in
            let helper = channel.remoteObjectProxyWithErrorHandler { _ in
                continuation.resume(returning: nil)
            } as! HelperProtocol
            helper.preventSleep(enabled) { continuation.resume(returning: $0) }
        }
        // Keep the helper alive for rollback.
        if reply == nil { disconnect() }
        return connection === channel ? reply : nil
    }
}
