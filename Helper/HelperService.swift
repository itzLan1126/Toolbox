import CryptoKit
import Foundation
import Security

// Require Toolbox's ID and the helper's signing certificate.
private func signingRequirement() throws -> String {
    var code: SecCode?
    var file: SecStaticCode?
    var info: CFDictionary?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
          SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
          SecCodeCopySigningInformation(file, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let leaf = ((info as NSDictionary?)?[kSecCodeInfoCertificates] as? [SecCertificate])?.first
    else { throw HelperError.unavailable }
    let digest = Insecure.SHA1.hash(data: SecCertificateCopyData(leaf) as Data)
    let fingerprint = digest.map { String(format: "%02x", $0) }.joined()
    return #"identifier "\#(toolboxID)" and certificate leaf = H"\#(fingerprint)""#
}

@main
final class HelperService: NSObject, NSXPCListenerDelegate, HelperProtocol {
    private var owner: NSXPCConnection?
    private let queue = DispatchQueue(label: helperID)

    static func main() {
        let service = HelperService()
        let listener = NSXPCListener(machServiceName: helperID)
        listener.delegate = service
        service.restoreSleep()
        signal(SIGTERM, SIG_IGN)
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: service.queue)
        termination.setEventHandler { service.restoreSleep(); exit(0) }
        termination.resume()
        listener.resume()
        withExtendedLifetime((listener, service, termination)) { dispatchMain() }
    }

    private func restoreSleep() {
        // launchd retries if pmset isn't ready at boot.
        do { try SleepOverride.system.apply(false) } catch {
            helperLog.error("Could not restore sleep: \(error, privacy: .public)")
            exit(1)
        }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection channel: NSXPCConnection) -> Bool {
        guard let requirement = try? signingRequirement() else {
            helperLog.error("Rejected a connection: the helper is not signed with a certificate")
            return false
        }
        guard let console = try? FileManager.default.attributesOfItem(atPath: "/dev/console")[.ownerAccountID] as? NSNumber else {
            helperLog.error("Rejected a connection: could not read the console user")
            return false
        }
        guard channel.effectiveUserIdentifier == console.uint32Value else {
            helperLog.error("Rejected a connection: user \(channel.effectiveUserIdentifier) is not the console user")
            return false
        }
        channel.setCodeSigningRequirement(requirement)
        channel.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        channel.exportedObject = self
        channel.invalidationHandler = { [weak self, weak channel] in
            guard let self, let channel else { return }
            self.queue.async {
                guard self.owner === channel else { return }
                self.owner = nil
                self.restoreSleep()
                exit(0)
            }
        }
        channel.resume()
        return true
    }

    func preventSleep(_ enabled: Bool, reply: @escaping (SleepReply) -> Void) {
        guard let channel = NSXPCConnection.current() else { reply(.failed); return }
        queue.sync {
            guard owner == nil || owner === channel else { reply(.failed); return }
            owner = channel
            do {
                try SleepOverride.system.apply(enabled)
                reply(.applied)
            } catch SleepError.conflict {
                reply(.conflict)
            } catch {
                helperLog.error("Could not set disablesleep to \(enabled, privacy: .public): \(error, privacy: .public)")
                restoreSleep()
                reply(.failed)
            }
        }
    }
}
