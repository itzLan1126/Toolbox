import CoreGraphics
import Foundation

/// A session event tap that swallows everything except single-finger pointer movement and left clicks.
/// Movement in screen corners is swallowed too, so hot corners don't fire behind the overlay.
/// Exists only while Cleaning Mode is running.
@MainActor
final class InputBlocker {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Fixed for the session: Cleaning Mode ends when the screen layout changes.
    private let displays = InputBlocker.activeDisplayBounds()
    private let onDisabledByUser: () -> Void

    init(onDisabledByUser: @escaping () -> Void) {
        self.onDisabledByUser = onDisabledByUser
    }

    func start() -> Bool {
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask.max, // every type, incl. gestures and media keys
            callback: { _, type, event, info in
                let blocker = Unmanaged<InputBlocker>.fromOpaque(info!).takeUnretainedValue()
                return MainActor.assumeIsolated { blocker.handle(type, event) }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFMachPortInvalidate(tap)
        self.tap = nil
        source = nil
    }

    func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Keep this light: the system disables slow taps.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout:
            reenable()
            return nil
        case .tapDisabledByUserInput:
            onDisabledByUser()
            return nil
        default:
            guard Self.allows(type), !Self.triggersHotCorner(type, at: event.location, displays: displays) else { return nil }
            return Unmanaged.passUnretained(event)
        }
    }

    /// Pointer movement and left clicks only, so the Exit button stays reachable.
    /// Keyboard, scroll, gestures, right/other clicks and media keys are swallowed.
    nonisolated static func allows(_ type: CGEventType) -> Bool {
        switch type {
        case .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged: true
        default: false
        }
    }

    /// Clicks stay allowed in corners: dropping a mouse-up would leave the button pressed.
    nonisolated static func triggersHotCorner(_ type: CGEventType, at point: CGPoint, displays: [CGRect]) -> Bool {
        guard type == .mouseMoved || type == .leftMouseDragged else { return false }
        let margin: CGFloat = 8
        return displays.contains { display in
            display.contains(point)
                && min(point.x - display.minX, display.maxX - point.x) < margin
                && min(point.y - display.minY, display.maxY - point.y) < margin
        }
    }

    private static func activeDisplayBounds() -> [CGRect] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        return ids.prefix(Int(count)).map(CGDisplayBounds)
    }
}
