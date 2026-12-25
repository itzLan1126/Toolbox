import Foundation
import os

let helperLog = Logger(subsystem: helperID, category: "sleep")

// The root-owned marker identifies our changes across crashes and reboots.
struct SleepOverride {
    let read: () throws -> Bool
    let write: (Bool) throws -> Void
    let marker: URL
    static let systemMarker = URL(fileURLWithPath: "/var/db/\(toolboxID).KeepAwake.owned")

    func apply(_ enabled: Bool) throws {
        let owned = FileManager.default.fileExists(atPath: marker.path)
        if !enabled && !owned { return }
        if enabled {
            let current = try read()
            if current && !owned { throw SleepError.conflict }
            if !owned { try Data().write(to: marker, options: .withoutOverwriting) }
            if current { return }
        }
        // Always restore explicitly. pmset may omit disablesleep.
        try write(enabled)
        guard try read() == enabled else {
            helperLog.error("disablesleep did not change to \(enabled, privacy: .public)")
            throw SleepError.unavailable
        }
        if !enabled { try FileManager.default.removeItem(at: marker) }
    }

    static func parse(_ output: String) throws -> Bool {
        guard let line = output.split(separator: "\n").first(where: { $0.contains("SleepDisabled") }) else {
            // Missing headings indicate incomplete output.
            guard output.contains("System-wide power settings:"), output.contains("Currently in use:") else {
                helperLog.error("pmset output has no power settings")
                throw SleepError.unavailable
            }
            return false
        }
        switch line.split(whereSeparator: \.isWhitespace).last {
        case "0": return false
        case "1": return true
        default:
            helperLog.error("Unexpected pmset value: \(line, privacy: .public)")
            throw SleepError.unavailable
        }
    }

    static func pmset(_ arguments: [String], executable: String = "/usr/bin/pmset") throws -> String {
        let output = Pipe()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        task.standardOutput = output
        try task.run()
        // Allow five commands within the client's 8s timeout.
        let timeout = DispatchWorkItem { if task.isRunning { kill(task.processIdentifier, SIGKILL) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 1, execute: timeout)
        defer { timeout.cancel() }
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        task.waitUntilExit()
        guard task.terminationReason == .exit, task.terminationStatus == 0 else {
            // Timeout sends SIGKILL (reason 2, status 9).
            helperLog.error("pmset \(arguments, privacy: .public) failed: reason \(task.terminationReason.rawValue), status \(task.terminationStatus)")
            throw SleepError.unavailable
        }
        return String(decoding: data, as: UTF8.self)
    }

    static let system = SleepOverride(
        read: { try parse(pmset(["-g"])) },
        write: { _ = try pmset(["disablesleep", $0 ? "1" : "0"]) },
        marker: systemMarker)
}
