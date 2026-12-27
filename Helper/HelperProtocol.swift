import Foundation

enum SleepError: Error { case unavailable, conflict }

enum HelperError: Error { case unavailable, approvalRequired, unregisterFailed }

@objc enum SleepReply: Int { case failed, applied, conflict }

@objc(ToolboxHelperProtocol) protocol HelperProtocol {
    func preventSleep(_ enabled: Bool, reply: @escaping (SleepReply) -> Void)
}

// Keep in sync with the bundle IDs in project.yml.
#if DEBUG
let toolboxID = "com.itzlan.Toolbox.debug"
#else
let toolboxID = "com.itzlan.Toolbox"
#endif
let helperID = toolboxID + ".Helper"
