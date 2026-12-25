import XCTest
@testable import Toolbox

final class SleepOverrideTests: XCTestCase {
    func testCommandOutputAndExitStatus() throws {
        XCTAssertEqual(try SleepOverride.pmset(["-c", "printf 'SleepDisabled 1'"], executable: "/bin/sh"), "SleepDisabled 1")
        XCTAssertThrowsError(try SleepOverride.pmset(["-c", "echo 'SleepDisabled 1'; exit 1"], executable: "/bin/sh"))
    }

    func testHungVerificationLeavesMarkerForRecovery() throws {
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let pidFile = marker.appendingPathExtension("pid")
        defer {
            try? FileManager.default.removeItem(at: marker)
            try? FileManager.default.removeItem(at: pidFile)
        }
        var disabled = false
        var hang = true
        let control = SleepOverride(read: {
            if disabled && hang {
                let script = #"trap '' TERM; printf %s $$ > "$1"; echo 'SleepDisabled 1'; exec /bin/sleep 10"#
                return try SleepOverride.parse(SleepOverride.pmset(["-c", script, "test", pidFile.path], executable: "/bin/sh"))
            }
            return disabled
        }, write: { disabled = $0 }, marker: marker)

        let start = ContinuousClock.now
        XCTAssertThrowsError(try control.apply(true))
        XCTAssertLessThan(start.duration(to: .now), .seconds(3))
        let pid = try XCTUnwrap(pid_t(String(contentsOf: pidFile, encoding: .utf8)))
        XCTAssertEqual(kill(pid, 0), -1)
        XCTAssertTrue(disabled)
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        hang = false
        try control.apply(false)
        XCTAssertFalse(disabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testSystemSettings() throws {
        XCTAssertTrue(try SleepOverride.parse("System-wide power settings:\n SleepDisabled\t1\n"))
        XCTAssertFalse(try SleepOverride.parse(" SleepDisabled  0"))
        XCTAssertFalse(try SleepOverride.parse("System-wide power settings:\nCurrently in use:\n sleep 1"))
        XCTAssertThrowsError(try SleepOverride.parse("System-wide power settings:\n SleepDisabled X\nCurrently in use:"))
        XCTAssertThrowsError(try SleepOverride.parse(""))
    }

    func testFailedWriteVerification() throws {
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        let control = SleepOverride(read: { false }, write: { _ in }, marker: marker)
        XCTAssertThrowsError(try control.apply(true))
        try control.apply(false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testRecoveryOnlyRevertsOwnedChanges() throws {
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        var disabled = true
        var writes: [Bool] = []
        var fail = false
        let control = SleepOverride(read: { disabled }, write: {
            if fail { throw SleepError.unavailable }
            writes.append($0)
            disabled = $0
        }, marker: marker)
        XCTAssertThrowsError(try control.apply(true)) {
            XCTAssertEqual($0 as? SleepError, .conflict)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        try control.apply(false)
        XCTAssertTrue(writes.isEmpty)
        disabled = false
        try control.apply(true)
        try control.apply(true)
        fail = true
        XCTAssertThrowsError(try control.apply(false))
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        fail = false
        let restarted = SleepOverride(read: control.read, write: control.write, marker: marker)
        try restarted.apply(false)
        try restarted.apply(false)
        XCTAssertEqual(writes, [true, false])
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testRestoreWritesEvenWhenSettingLooksRestored() throws {
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        try Data().write(to: marker)
        var writes: [Bool] = []
        let control = SleepOverride(read: { false }, write: { writes.append($0) }, marker: marker)
        try control.apply(false)
        XCTAssertEqual(writes, [false])
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }
}
