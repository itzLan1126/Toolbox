// Run .github/scripts/render-readme.sh from the repository root.
import SwiftUI
import ScreenCaptureKit

// The standalone renderer has no global shortcuts or access to the app's preferences.
struct ShortcutManager {
    static let shared = ShortcutManager()
    static func register(showPicker: @escaping (any SelectionFeature) -> Void) {}
    func label(for id: String) -> String? { nil }
}

@MainActor final class PreviewFeature: ToggleFeature {
    let source: any Feature
    init(_ source: any Feature) { self.source = source }
    var id: String { source.id }
    var title: String { source.title }
    var systemImage: String { source.systemImage }
    var tint: Color { source.tint }
    var isOn: Bool { id == "keepDisplayOn" }
    func setOn(_ on: Bool) {}
}

final class PreviewWindow: NSPanel, NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) { makeKeyAndOrderFront(nil) }
    override var canBecomeKey: Bool { true }
}

@main @MainActor struct Preview {
    let chinese: Bool
    let wallpaper: NSImage
    let icon = NSImage(contentsOfFile: "Toolbox/Resources/Assets.xcassets/MenuBarIcon.imageset/MenuBarIcon.svg")!
    let barHeight: CGFloat = 33
    let gap: CGFloat = 1
    let bottomInset: CGFloat = 35

    var bar: some View {
        HStack(spacing: 20) {
            Image(nsImage: icon).renderingMode(.template)
                .background { Capsule().fill(.white.opacity(0.16)).frame(width: 36, height: 24) }
            Text(chinese ? "拼" : "A").font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(white: 0.32)).frame(width: 22, height: 16)
                .background(.white, in: RoundedRectangle(cornerRadius: 5))
            Image(systemName: "wifi").font(.system(size: 14, weight: .semibold))
            Image(systemName: "battery.100percent.bolt").font(.system(size: 18))
            Text(chinese ? "10月10日 10:10" : "Oct 10 10:10")
        }
        .padding(.leading, 10) // Include the selection capsule in the measured bounds.
        .padding(.trailing, 20)
        .font(.system(size: 13.5, weight: .regular))
        .foregroundStyle(.white.opacity(0.96))
        .shadow(color: .black.opacity(0.10), radius: 1, y: 1)
        .fixedSize().frame(height: barHeight)
    }

    func desktop(width: CGFloat, height: CGFloat) -> some View {
        Image(nsImage: wallpaper).resizable()
            .frame(width: 1512, height: 1512 * wallpaper.size.height / wallpaper.size.width)
            .frame(width: width, height: height, alignment: .topTrailing)
            .clipped()
    }

    func capture(menu: NSMenu, width: CGFloat, height: CGFloat) throws -> CGImage {
        let screen = NSScreen.screens[0]
        var frame = CGRect(x: screen.visibleFrame.maxX - width - 50,
                           y: screen.visibleFrame.maxY - height - 50, width: width, height: height)
        if frame.contains(NSEvent.mouseLocation) { frame.origin.x = screen.visibleFrame.minX + 50 }
        guard screen.visibleFrame.contains(frame) else { throw CaptureError.menuNotReady }
        let window = PreviewWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: desktop(width: width, height: height)
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(0.16), .clear], startPoint: .top, endPoint: .bottom).frame(height: 68)
            }
            .overlay(alignment: .topLeading) { bar.offset(x: (width - menu.size.width) / 2 + 6) })
        window.level = .floating
        menu.delegate = window
        window.makeKeyAndOrderFront(nil)
        window.displayIfNeeded()
        defer { window.orderOut(nil) }
        let expected = CGRect(x: frame.midX - menu.size.width / 2, y: frame.minY + bottomInset,
                              width: menu.size.width, height: menu.size.height)
        let rect = CGRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: width, height: height)
        var result: Result<CGImage, Error>?
        let capture = Task {
            defer { menu.cancelTrackingWithoutAnimation() }
            do {
                try await Task.sleep(for: .milliseconds(350))
                guard let popup = menu.items.first?.view?.window, popup.frame == expected,
                      popup.isKeyWindow, menu.highlightedItem == nil else {
                    throw CaptureError.menuNotReady
                }
                result = .success(try await screenshot(rect: rect, background: CGWindowID(window.windowNumber)))
            } catch {
                result = .failure(error)
            }
        }
        let cancel: @MainActor @Sendable () -> Void = { menu.cancelTrackingWithoutAnimation() }
        let timeout = Timer(timeInterval: 5, repeats: false) { _ in MainActor.assumeIsolated { cancel() } }
        RunLoop.main.add(timeout, forMode: .eventTracking)
        defer { timeout.invalidate(); capture.cancel() }

        // AppKit positions the menu contents 5 pt below the outer edge on this system.
        menu.popUp(positioning: nil, at: CGPoint(x: expected.minX, y: expected.maxY - 5), in: nil)
        guard let result else { throw CaptureError.interrupted }
        return try result.get()
    }

    enum CaptureError: Error {
        case menuNotReady, missingWindows, interrupted
    }

    func screenshot(rect: CGRect, background: CGWindowID) async throws -> CGImage {
        let content = try await SCShareableContent.currentProcess
        // AppKit can present the menu through a separate visible window with a different ID.
        let windows = content.windows.filter {
            $0.owningApplication?.processID == getpid() && $0.isOnScreen && $0.frame.intersects(rect)
        }
        guard windows.count == 2, windows.contains(where: { $0.windowID == background }),
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else {
            throw CaptureError.missingWindows
        }
        let filter = SCContentFilter(display: display, including: windows)
        let config = SCStreamConfiguration()
        config.width = Int(rect.width * 2)
        config.height = Int(rect.height * 2)
        config.sourceRect = rect
        config.showsCursor = false
        config.ignoreShadowsDisplay = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    static func main() {
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        NSApp.setActivationPolicy(.accessory)
        _ = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { _ in
            MainActor.assumeIsolated {
                do {
                    try render()
                    exit(0)
                } catch {
                    print("README rendering failed: \(error)")
                    exit(1)
                }
            }
        }
        NSApp.run()
    }

    static func render() throws {
        let controller = MenuBarController()
        let features = controller.settings.menuFeatures.map { feature -> any Feature in
            if case .toggle = feature.control { PreviewFeature(feature) } else { feature }
        }
        let menu = controller.updateMenu(with: features)
        menu.autoenablesItems = false
        let wallpaperPath = ".github/scripts/wallpaper.jpg"
        guard let wallpaper = NSImage(contentsOfFile: wallpaperPath) else {
            throw CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: wallpaperPath])
        }

        let chinese = Bundle.main.preferredLocalizations.first == "zh-Hans"
        let preview = Preview(chinese: chinese, wallpaper: wallpaper)
        let barWidth = NSHostingView(rootView: preview.bar).fittingSize.width
        let panel = menu.size
        // The status icon is 18 pt inside its selection and 24 pt inside the native menu.
        let margin = max(preview.bottomInset, ceil(barWidth + 6 - panel.width))
        let width = panel.width + 2 * margin
        let height = preview.barHeight + preview.gap + panel.height + preview.bottomInset
        let image = try preview.capture(menu: menu, width: width, height: height)
        precondition(image.width == Int(width * 2) && image.height == Int(height * 2))
        let path = ".github/img/\(preview.chinese ? "zh-CN" : "en")/menu-bar-panel.png"
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
        let readme = URL(fileURLWithPath: chinese ? "README.zh-CN.md" : "README.md")
        var markdown = try String(contentsOf: readme, encoding: .utf8)
        let prefix = "src=\"\(path)\" height=\""
        guard let tag = markdown.range(of: prefix),
              let digits = markdown.range(of: #"[0-9]+(?=")"#, options: [.regularExpression, .anchored],
                                          range: tag.upperBound..<markdown.endIndex) else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: readme.path])
        }
        try png.write(to: URL(fileURLWithPath: path), options: .atomic)
        if markdown[digits] != String(Int(height)) {
            markdown.replaceSubrange(digits, with: String(Int(height)))
            try markdown.write(to: readme, atomically: true, encoding: .utf8)
        }
        print("\(path)  README height=\(Int(height))")
    }
}
