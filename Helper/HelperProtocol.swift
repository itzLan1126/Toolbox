import Foundation

enum SleepError: Error { case unavailable, conflict }

enum HelperError: Error { case unavailable, approvalRequired, unregisterFailed }

@objc enum SleepReply: Int { case failed, applied, conflict }

@objc(ToolboxHelperProtocol) protocol HelperProtocol {
    func preventSleep(_ enabled: Bool, reply: @escaping (SleepReply) -> Void)
}

let toolboxID = "com.itzlan.Toolbox"
let helperID = "com.itzlan.Toolbox.Helper"
