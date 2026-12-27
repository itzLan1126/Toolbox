import ServiceManagement
import XCTest
@testable import Toolbox

final class HelperClientTests: XCTestCase {
    @MainActor func testMissingDaemonRegistersBeforeAskingForApproval() throws {
        for initial in [SMAppService.Status.notFound, .notRegistered, .requiresApproval, .enabled] {
            let service = MockHelperService()
            service.status = initial
            service.afterRegister = .requiresApproval
            let client = HelperClient(defaults: try preferences(), service: service)
            do {
                try client.registerIfNeeded()
                XCTAssertEqual(initial, .enabled)
            } catch {
                XCTAssertEqual(service.status, .requiresApproval)
                XCTAssertEqual(error as? HelperError, .approvalRequired)
            }
            XCTAssertEqual(service.registrations, initial == .notFound || initial == .notRegistered ? 1 : 0)
            XCTAssertEqual(client.needsCleanup, service.registrations == 1)
        }
    }

    @MainActor func testSuccessfulRegistrationAndRealFailure() throws {
        let service = MockHelperService()
        let client = HelperClient(defaults: try preferences(), service: service)
        service.afterRegister = .notFound
        XCTAssertThrowsError(try client.registerIfNeeded()) {
            XCTAssertEqual(($0 as? CocoaError)?.code, .fileNoSuchFile)
        }
        XCTAssertFalse(client.needsCleanup)
        service.afterRegister = .enabled
        try client.registerIfNeeded()
        XCTAssertTrue(client.isApproved)
    }

    @MainActor func testMissingReplyReplacesRegistrationAndRetriesOnce() async throws {
        for failures in 1...2 {
            let service = MockHelperService()
            service.status = .enabled
            service.rejectConnections = failures
            let client = HelperClient(defaults: try preferences(), service: service, repairWindow: .zero)
            do {
                try await client.applySleep(.enable)
                XCTAssertEqual(failures, 1)
            } catch {
                XCTAssertEqual(failures, 2)
                XCTAssertEqual(error as? HelperError, .unavailable)
            }
            XCTAssertEqual(service.connections, 2)
            XCTAssertEqual(service.registrations, 1)
            XCTAssertEqual(service.removals, 1)
            XCTAssertEqual(client.needsCleanup, failures == 2)
            if failures == 1 { try await client.applySleep(.stop) }
        }
    }

    @MainActor func testNewRegistrationWithNoReplyDoesNotReplaceTheApprovedService() async throws {
        let service = MockHelperService()
        service.rejectConnections = 1
        let client = HelperClient(defaults: try preferences(), service: service, repairWindow: .zero)
        do {
            try await client.applySleep(.pause)
            XCTFail("Expected rejected connection")
        } catch { XCTAssertEqual(error as? HelperError, .unavailable) }
        XCTAssertEqual(service.connections, 1)
        XCTAssertEqual(service.registrations, 1)
        XCTAssertEqual(service.removals, 0)
        XCTAssertTrue(client.needsCleanup)
        try await client.cleanup()
        XCTAssertEqual(service.removals, 1)
    }

    @MainActor func testUnresponsiveHelperIsKeptWhileMarkerExists() async throws {
        let service = MockHelperService()
        service.status = .enabled
        service.hasMarker = true
        service.rejectConnections = 3
        let client = HelperClient(defaults: try preferences(), service: service)
        do {
            try await client.applySleep(.enable)
            XCTFail("Expected no reply")
        } catch { XCTAssertEqual(error as? HelperError, .unavailable) }
        XCTAssertEqual(service.connections, 2)
        do {
            try await client.applySleep(.stop)
            XCTFail("Must keep the helper that can restore sleep")
        } catch { XCTAssertEqual(error as? HelperError, .unregisterFailed) }
        XCTAssertEqual(service.removals, 0)
        XCTAssertTrue(client.needsCleanup)
    }

    @MainActor func testStopRemovesUnresponsiveHelperWithoutRegisteringAgain() async throws {
        let service = MockHelperService()
        service.status = .enabled
        service.rejectConnections = 1
        let client = HelperClient(defaults: try preferences(), service: service)
        try await client.applySleep(.stop)
        XCTAssertEqual(service.removals, 1)
        XCTAssertEqual(service.registrations, 0)
        XCTAssertFalse(client.needsCleanup)
    }

    @MainActor func testFingerprintTracksBothHelperFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let binary = root.appendingPathComponent("Contents/MacOS/Helper")
        let plist = root.appendingPathComponent("Contents/Library/LaunchDaemons/\(helperID).plist")
        defer { try? FileManager.default.removeItem(at: root) }
        for file in [binary, plist] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let app = Bundle.main
        try FileManager.default.copyItem(at: app.bundleURL.appendingPathComponent("Contents/MacOS/Helper"), to: binary)
        try Data([1]).write(to: plist)
        let initial = try HelperClient.fingerprint(in: root)
        try Data([2]).write(to: plist)
        XCTAssertNotEqual(try HelperClient.fingerprint(in: root), initial)
        try Data([1]).write(to: plist)
        try FileManager.default.removeItem(at: binary)
        try FileManager.default.copyItem(at: XCTUnwrap(app.executableURL), to: binary)
        XCTAssertNotEqual(try HelperClient.fingerprint(in: root), initial)
        try Data([1]).write(to: binary)
        XCTAssertThrowsError(try HelperClient.fingerprint(in: root))
        try FileManager.default.removeItem(at: binary)
        XCTAssertThrowsError(try HelperClient.fingerprint(in: root))
    }

    @MainActor func testUpdateOnlyRecordsFingerprintAfterSuccessfulReply() async throws {
        let prefs = try preferences()
        prefs.removeObject(forKey: "helperFingerprint")
        let service = MockHelperService()
        service.rejectConnections = 2
        let client = HelperClient(defaults: prefs, service: service, repairWindow: .zero)
        do {
            try await client.applySleep(.pause)
            XCTFail("Expected no reply")
        } catch { XCTAssertEqual(error as? HelperError, .unavailable) }
        XCTAssertEqual(service.registrations, 2)
        XCTAssertNil(prefs.data(forKey: "helperFingerprint"))
        try await client.applySleep(.pause)
        XCTAssertEqual(prefs.data(forKey: "helperFingerprint"), try HelperClient.fingerprint(in: Bundle.main.bundleURL))
    }

    @MainActor func testUpdateRetriesTransientRegistrationError() async throws {
        let prefs = try preferences()
        prefs.removeObject(forKey: "helperFingerprint")
        let service = MockHelperService()
        service.status = .enabled
        service.transientRegistrationFailures = 1
        try await HelperClient(defaults: prefs, service: service).applySleep(.pause)
        XCTAssertEqual(service.registrations, 2)
        XCTAssertEqual(service.removals, 1)
        XCTAssertEqual(service.requests, [false])
    }

    @MainActor func testUpdatedHelperReplacesRegistrationOnce() async throws {
        for marker in [false, true] {
            let prefs = try preferences()
            prefs.set(Data([0]), forKey: "helperFingerprint")
            let service = MockHelperService()
            service.status = .enabled
            service.hasMarker = marker
            for _ in 1...2 {
                let client = HelperClient(defaults: prefs, service: service)
                try await client.applySleep(.pause)
            }
            XCTAssertEqual(service.removals, marker ? 0 : 1)
            XCTAssertEqual(service.registrations, marker ? 0 : 1)
            service.hasMarker = false
            try await HelperClient(defaults: prefs, service: service).applySleep(.pause)
            XCTAssertEqual(service.removals, 1)
            XCTAssertEqual(service.registrations, 1)
        }
    }

    @MainActor func testFailedReplacementIsRetriedNextTime() async throws {
        let prefs = try preferences()
        prefs.set(Data([0]), forKey: "helperFingerprint")
        let service = MockHelperService()
        service.status = .enabled
        service.failRemoval = true
        let client = HelperClient(defaults: prefs, service: service)
        do {
            try await client.applySleep(.enable)
            XCTFail("Expected failed replacement")
        } catch { XCTAssertEqual(error as? HelperError, .unregisterFailed) }
        XCTAssertTrue(service.requests.isEmpty)
        service.failRemoval = false
        service.afterRegister = .requiresApproval
        do {
            try await client.applySleep(.enable)
            XCTFail("Expected approval request")
        } catch { XCTAssertEqual(error as? HelperError, .approvalRequired) }
        service.status = .enabled
        try await client.applySleep(.enable)
        XCTAssertEqual(service.registrations, 1)
        XCTAssertEqual(service.requests, [true])
    }

    @MainActor func testExplicitRefusalsDoNotRepairOrRetry() async throws {
        for status in [SMAppService.Status.requiresApproval, .enabled] {
            let service = MockHelperService()
            service.status = status
            service.enableReply = .failed
            let client = HelperClient(defaults: try preferences(), service: service)
            do {
                try await client.applySleep(.enable)
                XCTFail("Expected refusal")
            } catch {
                if status == .enabled {
                    XCTAssertEqual(error as? SleepError, .unavailable)
                } else {
                    XCTAssertEqual(error as? HelperError, .approvalRequired)
                }
            }
            XCTAssertEqual(service.connections, status == .enabled ? 1 : 0)
            XCTAssertEqual(service.removals, 0)
        }
    }

    func testBundledHelperServiceMatchesHost() throws {
        let app = Bundle.main
        XCTAssertEqual(app.bundleIdentifier, toolboxID)
        XCTAssertEqual(helperID, "com.itzlan.Toolbox.debug.Helper")
        XCTAssertEqual(SleepOverride.systemMarker.lastPathComponent, "com.itzlan.Toolbox.debug.KeepAwake.owned")
        XCTAssertEqual(app.executableURL?.lastPathComponent, "Toolbox")
        let url = app.bundleURL.appendingPathComponent("Contents/Library/LaunchDaemons/\(helperID).plist")
        let plist = try XCTUnwrap(try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        XCTAssertEqual(plist["Label"] as? String, helperID)
        XCTAssertEqual(plist["MachServices"] as? [String: Bool], [helperID: true])
        // Required for recovery after crashes and reboots.
        XCTAssertEqual(plist["RunAtLoad"] as? Bool, true)
        XCTAssertEqual(plist["KeepAlive"] as? [String: Bool], ["SuccessfulExit": false])
        let path = try XCTUnwrap(plist["BundleProgram"] as? String)
        XCTAssertEqual(path, "Contents/MacOS/Helper")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: app.bundleURL.appendingPathComponent(path).path))
    }

    @MainActor func testCleanupOfMissingServiceDoesNotRegister() async throws {
        let prefs = try preferences()
        for initial in [SMAppService.Status.notRegistered, .notFound] {
            let service = MockHelperService()
            service.status = initial
            let client = HelperClient(defaults: prefs, service: service)
            try await client.applySleep(.stop)
            XCTAssertFalse(client.needsCleanup)
            XCTAssertEqual(service.registrations, 0)
            XCTAssertEqual(service.removals, 0)
        }
    }
}
