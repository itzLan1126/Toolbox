import ServiceManagement
import XCTest
@testable import Toolbox

final class MockHelperService: NSObject, HelperConnection, NSXPCListenerDelegate, HelperProtocol {
    var status = SMAppService.Status.notRegistered
    var afterRegister = SMAppService.Status.enabled
    var registrations = 0
    var transientRegistrationFailures = 0
    var removals = 0
    var connections = 0
    var rejectConnections = 0
    var requests: [Bool] = []
    var failRemoval = false
    var hasMarker = false
    var enableReply = SleepReply.applied
    var stopReply = SleepReply.applied
    private let listener = NSXPCListener.anonymous()
    private var clients: [NSXPCConnection] = []

    override init() {
        super.init()
        listener.delegate = self
        listener.resume()
    }

    deinit { listener.invalidate() }

    func register() throws {
        registrations += 1
        if transientRegistrationFailures > 0 {
            transientRegistrationFailures -= 1
            throw NSError(domain: "SMAppServiceErrorDomain", code: 1)
        }
        status = afterRegister
        if status == .requiresApproval { throw CocoaError(.fileWriteNoPermission) }
        if status == .notFound { throw CocoaError(.fileNoSuchFile) }
    }

    func unregister() async throws {
        removals += 1
        if failRemoval { throw CocoaError(.fileWriteNoPermission) }
        status = .notRegistered
    }

    func makeConnection() -> NSXPCConnection {
        connections += 1
        return NSXPCConnection(listenerEndpoint: listener.endpoint)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        if rejectConnections > 0 {
            rejectConnections -= 1
            return false
        }
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        clients.append(connection)
        return true
    }

    func dropClients() { clients.forEach { $0.invalidate() } }

    func preventSleep(_ enabled: Bool, reply: @escaping (SleepReply) -> Void) {
        requests.append(enabled)
        reply(enabled ? enableReply : stopReply)
    }
}

extension XCTestCase {
    @MainActor func preferences() throws -> UserDefaults {
        let suite = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        prefs.set(try HelperClient.fingerprint(in: Bundle.main.bundleURL), forKey: "helperFingerprint")
        addTeardownBlock { prefs.removePersistentDomain(forName: suite) }
        return prefs
    }
}
