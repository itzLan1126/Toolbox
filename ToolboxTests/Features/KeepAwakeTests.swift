import ServiceManagement
import XCTest
@testable import Toolbox

final class KeepAwakeTests: XCTestCase {
    @MainActor func testUnknownDeviceMustBeResolvedBeforeApplying() throws {
        var result = PowerSource.Device.unknown
        let feature = KeepAwakeFeature(defaults: try preferences(), power: PowerSource(detect: { result }))
        XCTAssertThrowsError(try feature.prepareDevice(for: .always))
        XCTAssertEqual(feature.current, .never)
        result = .desktop
        try feature.prepareDevice(for: .always)
        XCTAssertEqual(feature.options, [.never, .always])
        XCTAssertThrowsError(try feature.prepareDevice(for: .adapter))
    }

    @MainActor func testPowerChangesAreInstanceScopedAndObservationEndsWithFeature() async throws {
        var pluggedIn = true
        var callbacks: [@MainActor () -> Void] = []
        var cancellations = 0
        let power = PowerSource(detect: { .portable }, onAC: { pluggedIn }, observe: { changed in
            callbacks.append(changed)
            return { cancellations += 1 }
        })
        for index in 0..<2 {
            let prefs = try preferences()
            prefs.set("adapter", forKey: "keepAwake")
            let service = MockHelperService()
            let client = HelperClient(defaults: prefs, service: service)
            var feature: KeepAwakeFeature? = KeepAwakeFeature(defaults: prefs, power: power, client: client)
            feature?.restore()
            while feature?.isApplying == true { await Task.yield() }
            feature?.restore()
            XCTAssertEqual(callbacks.count, index + 1)
            pluggedIn.toggle()
            callbacks.forEach { $0() }
            while feature?.isApplying == true { await Task.yield() }
            XCTAssertEqual(service.requests, [!pluggedIn, pluggedIn])
            try await client.applySleep(.stop)
            feature = nil
            XCTAssertEqual(cancellations, index + 1)
        }
    }

    @MainActor func testPolicies() {
        XCTAssertEqual(KeepAwakeFeature(power: PowerSource(detect: { .portable }, onAC: { true })).options, [.never, .always, .adapter])
        XCTAssertEqual(KeepAwakeFeature(power: PowerSource(detect: { .desktop })).options, [.never, .always])
        XCTAssertEqual(AwakeMode.allCases.map { $0.command(onAC: true) }, [.stop, .enable, .enable])
        XCTAssertEqual(AwakeMode.allCases.map { $0.command(onAC: false) }, [.stop, .enable, .pause])
    }

    @MainActor func testBackgroundApprovalDoesNotStartWakeSession() throws {
        let prefs = try preferences()
        let service = MockHelperService()
        service.afterRegister = .requiresApproval
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client)
        XCTAssertFalse(KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .desktop }), client: client).needsBackgroundApproval)
        XCTAssertTrue(feature.needsBackgroundApproval)
        XCTAssertEqual(service.registrations, 0)
        var opened = false
        feature.openApprovalSettings {
            XCTAssertEqual(service.status, .requiresApproval)
            opened = true
        }
        XCTAssertTrue(opened)
        XCTAssertTrue(feature.needsBackgroundApproval)
        service.status = .enabled
        feature.resumeAfterApproval()
        XCTAssertFalse(feature.needsBackgroundApproval)
        XCTAssertFalse(feature.isApplying)
        XCTAssertEqual(feature.current, .never)
        XCTAssertTrue(service.requests.isEmpty)

        // Unregistering keeps the approval; revoking it doesn't.
        service.status = .notRegistered
        feature.resumeAfterApproval()
        XCTAssertFalse(feature.needsBackgroundApproval)
        XCTAssertFalse(KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client).needsBackgroundApproval)
        service.status = .requiresApproval
        feature.resumeAfterApproval()
        XCTAssertTrue(feature.needsBackgroundApproval)
    }

    @MainActor func testPendingModeRequiresApprovalAndIsConsumedOnce() async throws {
        let prefs = try preferences()
        let service = MockHelperService()
        service.afterRegister = .requiresApproval
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
        do {
            try await feature.applyPortable(.always)
            XCTFail("Expected approval request")
        } catch { XCTAssertEqual(error as? HelperError, .approvalRequired) }
        XCTAssertEqual(feature.current, .never)
        XCTAssertNil(prefs.string(forKey: feature.id))
        XCTAssertTrue(feature.isWaiting)
        feature.resumeAfterApproval()
        XCTAssertTrue(feature.isWaiting)
        while feature.isApplying { await Task.yield() }
        XCTAssertEqual(service.removals, 0)
        service.status = .enabled
        feature.resumeAfterApproval()
        feature.resumeAfterApproval()
        while feature.isApplying { await Task.yield() }
        XCTAssertEqual(feature.current, .always)
        XCTAssertFalse(client.needsCleanup)
        XCTAssertEqual(service.removals, 0)
        feature.select(.never)
        while feature.isApplying { await Task.yield() }
        feature.resumeAfterApproval()
        XCTAssertFalse(feature.isApplying)
        XCTAssertEqual(service.registrations, 1)
        XCTAssertEqual(service.removals, 1)
    }

    @MainActor func testApprovalAndServiceFailureEachShowOneAlert() async throws {
        for approval in [true, false] {
            let prefs = try preferences()
            prefs.set(true, forKey: "helperApproved")
            let service = MockHelperService()
            service.afterRegister = approval ? .requiresApproval : .enabled
            service.rejectConnections = 1
            let client = HelperClient(defaults: prefs, service: service, repairWindow: .zero)
            let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client)
            let alerts = AlertClicker(button: String(localized: approval ? "Cancel" : "OK"))
            defer { alerts.stop() }
            feature.select(.always)
            try await wait { !feature.isApplying }
            XCTAssertEqual(alerts.count, 1)
            XCTAssertEqual(alerts.texts.contains(String(localized: "Allow background activity")), approval)
            XCTAssertEqual(alerts.texts.contains(String(localized: "No response")), !approval)
            XCTAssertEqual(feature.current, .never)
            XCTAssertEqual(service.registrations, 1)
            XCTAssertEqual(service.removals, approval ? 1 : 0)
            // Revoked while off: canceling unregisters, but the prompt must stay.
            XCTAssertEqual(feature.needsBackgroundApproval, approval)
            if !approval {
                XCTAssertEqual(service.connections, 1)
                feature.select(.always)
                try await wait { !feature.isApplying }
                XCTAssertEqual(feature.current, .always)
                XCTAssertEqual(alerts.count, 1)
                try await client.applySleep(.stop)
            }
        }
    }

    @MainActor func testServiceFailureRetriesTheSameModeFromItsAlert() async throws {
        let service = MockHelperService()
        service.rejectConnections = 1
        let client = HelperClient(defaults: try preferences(), service: service, repairWindow: .zero)
        let feature = KeepAwakeFeature(defaults: try preferences(), power: PowerSource(detect: { .portable }), client: client)
        let alerts = AlertClicker(button: String(localized: "Retry"))
        defer { alerts.stop() }
        feature.select(.always)
        try await wait { feature.current == .always && !feature.isApplying }
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(client.appliedSleep, .enable)
        try await client.applySleep(.stop)
    }

    @MainActor func testLateApprovalAfterLaunchRejectionPromptsOnce() async throws {
        for fresh in [false, true] {
            let prefs = try preferences()
            if fresh { prefs.removeObject(forKey: "helperFingerprint") }
            let service = MockHelperService()
            service.rejectConnections = 1
            let client = HelperClient(defaults: prefs, service: service, repairWindow: .milliseconds(300))
            let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client)
            let alerts = AlertClicker(button: String(localized: "Cancel"))
            defer { alerts.stop() }
            feature.select(.always)
            try await wait { service.connections == 1 }
            service.status = .requiresApproval
            try await wait { !feature.isApplying }
            XCTAssertEqual(alerts.count, 1)
            XCTAssertTrue(alerts.texts.contains(String(localized: "Allow background activity")))
            XCTAssertEqual(service.registrations, 1)
            XCTAssertEqual(service.removals, 1)
            XCTAssertFalse(feature.isWaiting)
        }
    }

    @MainActor func testUpdateNeedingApprovalAsksAtLaunch() async throws {
        let prefs = try preferences()
        prefs.set("always", forKey: "keepAwake")
        prefs.set(Data([0]), forKey: "helperFingerprint")
        let service = MockHelperService()
        service.status = .enabled
        service.afterRegister = .requiresApproval
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client)
        let alerts = AlertClicker(button: String(localized: "Cancel"))
        defer { alerts.stop() }
        feature.restore()
        try await wait { !feature.isApplying }
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts.texts.contains(String(localized: "Allow background activity")))
        XCTAssertFalse(feature.isWaiting)
        XCTAssertEqual(prefs.string(forKey: feature.id), "never")
    }

    @MainActor func testRegistrationDenialOffersSettingsOnce() async throws {
        let service = MockHelperService()
        service.transientRegistrationFailures = 1
        let prefs = try preferences()
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client)
        let alerts = AlertClicker(button: String(localized: "Cancel"))
        defer { alerts.stop() }
        feature.select(.always)
        try await wait { !feature.isApplying }
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts.texts.contains(String(localized: "Allow background activity")))
        XCTAssertFalse(feature.isWaiting)
        feature.resumeAfterApproval()
        XCTAssertEqual(service.registrations, 1)
    }

    @MainActor func testFirstUseAndModeChangesAreSilent() async throws {
        let prefs = try preferences()
        let service = MockHelperService()
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)

        let alerts = AlertClicker()
        defer { alerts.stop() }
        for mode in [AwakeMode.always, .adapter, .always] {
            feature.select(mode)
            try await wait { !feature.isApplying }
            XCTAssertEqual(feature.current, mode)
        }
        XCTAssertEqual(alerts.count, 0)
        try await client.applySleep(.stop)
    }

    @MainActor func testFailedChangeRestoresAdapterUsingCurrentPower() async throws {
        let prefs = try preferences()
        let service = MockHelperService()
        let client = HelperClient(defaults: prefs, service: service)
        let power = PowerSource(detect: { .portable }, onAC: { service.requests.count < 2 })
        let feature = KeepAwakeFeature(defaults: prefs, power: power, client: client)
        try await feature.applyPortable(.adapter)
        service.enableReply = .failed
        do {
            try await feature.applyPortable(.always)
            XCTFail("The original failure must still be reported")
        } catch { XCTAssertEqual(error as? SleepError, .unavailable) }
        XCTAssertEqual(service.requests, [true, true, false])
        XCTAssertEqual(client.appliedSleep, .pause)
        XCTAssertEqual(feature.current, .adapter)
        XCTAssertEqual(prefs.string(forKey: feature.id), "adapter")
        try await client.applySleep(.stop)
    }

    @MainActor func testFailedRollbackStopsAndCleansUp() async throws {
        let prefs = try preferences()
        let service = MockHelperService()
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
        try await feature.applyPortable(.always)
        service.enableReply = .failed
        do {
            try await feature.applyPortable(.adapter)
            XCTFail("Expected failure")
        } catch { XCTAssertEqual(error as? SleepError, .unavailable) }
        XCTAssertEqual(service.requests, [true, true, true, false])
        XCTAssertEqual(service.removals, 1)
        XCTAssertEqual(feature.current, .never)
        XCTAssertEqual(prefs.string(forKey: feature.id), "never")
    }

    @MainActor func testFailedStopNeverReenablesAndRetriesCleanup() async throws {
        let prefs = try preferences()
        let service = MockHelperService()
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
        try await feature.applyPortable(.always)
        service.stopReply = .failed
        do {
            try await feature.applyPortable(.never)
            XCTFail("Expected failed stop")
        } catch { XCTAssertEqual(error as? HelperError, .unregisterFailed) }
        XCTAssertEqual(service.requests, [true, false])
        XCTAssertEqual(service.removals, 0)
        XCTAssertTrue(client.needsCleanup)
        XCTAssertEqual(feature.current, .never)
        XCTAssertEqual(prefs.string(forKey: feature.id), "never")
        service.stopReply = .applied
        try await HelperClient(defaults: prefs, service: service).cleanup()
        XCTAssertEqual(service.requests, [true, false, false])
        XCTAssertEqual(service.removals, 1)
        XCTAssertFalse(client.needsCleanup)
    }

    @MainActor func testConflictCrossesXPCAndOnlyRemovesNewRegistration() async throws {
        for initial in [SMAppService.Status.notRegistered, .enabled] {
            let prefs = try preferences()
            let service = MockHelperService()
            service.status = initial
            service.enableReply = .conflict
            let client = HelperClient(defaults: prefs, service: service)
            let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
            do {
                try await feature.applyPortable(.always)
                XCTFail("Expected conflict")
            } catch { XCTAssertEqual(error as? SleepError, .conflict) }
            XCTAssertEqual(service.status, initial)
            XCTAssertEqual(service.removals, initial == .enabled ? 0 : 1)
            XCTAssertFalse(client.needsCleanup)
            XCTAssertEqual(client.appliedSleep, .stop)
        }
    }

    @MainActor func testCancellationOrExplicitOffRemovesPendingRegistrationOnce() async throws {
        for cancel in [false, true] {
            let prefs = try preferences()
            prefs.set("adapter", forKey: "keepAwake")
            let service = MockHelperService()
            service.afterRegister = .requiresApproval
            let client = HelperClient(defaults: prefs, service: service)
            let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
            do {
                try await feature.applyPortable(.adapter)
                XCTFail("Expected approval request")
            } catch { XCTAssertEqual(error as? HelperError, .approvalRequired) }
            XCTAssertEqual(service.removals, 0)
            XCTAssertEqual(prefs.string(forKey: feature.id), "adapter")
            if cancel { try await feature.cancelApproval() } else { feature.select(.never) }
            while feature.isApplying { await Task.yield() }
            feature.resumeAfterApproval()
            XCTAssertEqual(service.removals, 1)
            XCTAssertEqual(prefs.string(forKey: feature.id), "never")
            XCTAssertFalse(client.needsCleanup)
        }
    }

    @MainActor func testFailedUnregisterRetriesWithoutRegisteringOrTakingOwnership() async throws {
        let prefs = try preferences()
        let service = MockHelperService()
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
        try await feature.applyPortable(.always)
        XCTAssertFalse(client.needsCleanup)
        service.failRemoval = true
        do {
            try await feature.applyPortable(.never)
            XCTFail("Expected unregister failure")
        } catch { XCTAssertEqual(error as? HelperError, .unregisterFailed) }
        XCTAssertEqual(feature.current, .never)
        service.failRemoval = false
        let retry = HelperClient(defaults: prefs, service: service)
        for marker in [true, false] {
            service.hasMarker = marker
            service.stopReply = marker ? .applied : .failed
            do {
                try await retry.cleanup()
                XCTFail("Must preserve recovery and other clients")
            } catch { XCTAssertEqual(error as? HelperError, .unregisterFailed) }
            XCTAssertEqual(service.removals, 1)
            XCTAssertTrue(retry.needsCleanup)
        }
        service.stopReply = .applied
        let restarted = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: retry)
        restarted.select(.never)
        while restarted.isApplying { await Task.yield() }
        XCTAssertEqual(service.removals, 2)
        XCTAssertEqual(service.registrations, 1)
        XCTAssertFalse(retry.needsCleanup)
        restarted.select(.never)
        XCTAssertFalse(restarted.isApplying)
    }

    @MainActor func testTransientLaunchFailurePreservesInactiveChoiceUntilRecoveryOrExplicitStop() async throws {
        for stop in [true, false] {
            let prefs = try preferences()
            prefs.set("always", forKey: "keepAwake")
            let service = MockHelperService()
            service.enableReply = .failed
            let client = HelperClient(defaults: prefs, service: service)
            let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
            do {
                try await feature.applyPortable(.always)
                XCTFail("Expected temporary failure")
            } catch { XCTAssertEqual(error as? SleepError, .unavailable) }
            XCTAssertEqual(feature.current, .never)
            XCTAssertEqual(prefs.string(forKey: feature.id), "always")
            XCTAssertEqual(service.removals, 1)
            if stop { feature.select(.never) }
            service.enableReply = .applied
            let restarted = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
            restarted.restore()
            while restarted.isApplying { await Task.yield() }
            XCTAssertEqual(restarted.current, stop ? .never : .always)
            XCTAssertEqual(service.registrations, stop ? 1 : 2)
            if !stop { try await client.applySleep(.stop) }
        }
    }

    @MainActor func testHelperDisconnectReconnectsOnceThenStops() async throws {
        let alerts = AlertClicker()
        defer { alerts.stop() }
        let prefs = try preferences()
        prefs.set("adapter", forKey: "keepAwake")
        let service = MockHelperService()
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
        feature.restore()
        try await wait { !feature.isApplying }

        service.dropClients()
        try await wait { service.requests.count == 2 && !feature.isApplying }
        XCTAssertEqual(feature.current, .adapter)
        XCTAssertEqual(client.appliedSleep, .enable)
        XCTAssertEqual(service.requests, [true, true])
        XCTAssertEqual(alerts.count, 0)

        service.dropClients()
        try await wait { feature.current == .never && !feature.isApplying }
        XCTAssertEqual(service.requests, [true, true, false])
        XCTAssertEqual(prefs.string(forKey: feature.id), "never")
        XCTAssertEqual(service.removals, 1)
        XCTAssertFalse(client.needsCleanup)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts.texts.contains(String(localized: "Failed")))
    }

    @MainActor func testOnlyUnexpectedReconnectFailureShowsAnAlert() async throws {
        for (revoked, reconnected) in [(false, false), (true, false), (true, true)] {
            let alerts = AlertClicker()
            defer { alerts.stop() }
            let prefs = try preferences()
            prefs.set("adapter", forKey: "keepAwake")
            let service = MockHelperService()
            let client = HelperClient(defaults: prefs, service: service)
            let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }, onAC: { true }), client: client)
            feature.restore()
            try await wait { !feature.isApplying }

            if reconnected {
                service.dropClients()
                try await wait { service.requests.count == 2 && !feature.isApplying }
            }
            if revoked { service.status = .requiresApproval } else { service.enableReply = .failed }
            service.dropClients()
            try await wait { feature.current == .never && !feature.isApplying }
            XCTAssertEqual(prefs.string(forKey: feature.id), "never")
            XCTAssertEqual(alerts.count, revoked ? 0 : 1)
            XCTAssertEqual(alerts.texts.contains(String(localized: "Failed")), !revoked)
            // Stale approval would reapply the mode.
            service.status = .enabled
            service.enableReply = .applied
            feature.resumeAfterApproval()
            XCTAssertFalse(feature.isApplying)
            XCTAssertEqual(feature.current, .never)
        }
    }

    @MainActor func testOnlyUnresolvedSleepShowsWarningAndCanBeRetried() async throws {
        for unsafe in [false, true] {
            let prefs = try preferences()
            let service = MockHelperService()
            let client = HelperClient(defaults: prefs, service: service)
            let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client)
            let alerts = AlertClicker(button: String(localized: "OK"))
            defer { alerts.stop() }
            feature.select(.always)
            try await wait { !feature.isApplying }
            service.hasMarker = unsafe
            service.failRemoval = !unsafe
            feature.select(.never)
            try await wait { !feature.isApplying }
            XCTAssertEqual(alerts.count, unsafe ? 1 : 0)
            XCTAssertTrue(client.needsCleanup)
            XCTAssertEqual(service.requests, unsafe ? [true, false, false] : [true, false])
            service.hasMarker = false
            service.failRemoval = false
            feature.select(.never)
            try await wait { !feature.isApplying }
            XCTAssertFalse(client.needsCleanup)
        }
    }

    @MainActor func testLaunchFailureAndConflictShowAnAlert() async throws {
        let alerts = AlertClicker()
        defer { alerts.stop() }
        let prefs = try preferences()
        prefs.set("always", forKey: "keepAwake")
        let service = MockHelperService()
        let client = HelperClient(defaults: prefs, service: service)
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .portable }), client: client)
        service.enableReply = .failed
        feature.restore()
        try await wait { !feature.isApplying }
        XCTAssertEqual(alerts.count, 1)
        XCTAssertTrue(alerts.texts.contains(String(localized: "Failed")))
        XCTAssertEqual(prefs.string(forKey: feature.id), "never")
        service.enableReply = .conflict
        feature.select(.always)
        try await wait { !feature.isApplying }
        XCTAssertEqual(alerts.count, 2)
        XCTAssertTrue(alerts.texts.contains(String(localized: "Conflict")))
    }

    @MainActor private func wait(until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() {
            guard ContinuousClock.now < deadline else { return XCTFail("Timed out") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor func testDesktopRestoreAndStop() async throws {
        let suite = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set("always", forKey: "keepAwake")
        let feature = KeepAwakeFeature(defaults: prefs, power: PowerSource(detect: { .desktop }))
        feature.restore()
        while feature.isApplying { await Task.yield() }
        XCTAssertEqual(feature.current, .always)
        feature.select(.adapter)
        XCTAssertEqual(feature.current, .always)
        feature.select(.never)
        while feature.isApplying { await Task.yield() }
        XCTAssertEqual(feature.current, .never)
        XCTAssertEqual(prefs.string(forKey: "keepAwake"), "never")
    }
}

/// A timer can dismiss alerts during `runModal`.
@MainActor private final class AlertClicker {
    private(set) var count = 0
    private(set) var texts: [String] = []
    private var timer: Timer?

    /// Defaults to the last button.
    init(button: String? = nil) {
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let alert = NSApp.modalWindow else { return }
                self.count += 1
                self.texts += subviews(NSTextField.self, in: alert.contentView).map(\.stringValue)
                click(button, in: alert)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() { timer?.invalidate() }
}

@MainActor private func subviews<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
    guard let view else { return [] }
    return (view as? View).map { [$0] } ?? view.subviews.flatMap { subviews(type, in: $0) }
}

@MainActor private func click(_ title: String?, in alert: NSWindow) {
    let buttons = subviews(NSButton.self, in: alert.contentView).filter { !$0.isHidden && !$0.title.isEmpty }
    (title == nil ? buttons.last : buttons.first { $0.title == title })?.performClick(nil)
}
