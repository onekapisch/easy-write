import AppKit
import ScreenCaptureKit

/// Freezes every display the moment Screen Translate starts, so a moving video subtitle or a
/// scrolling page holds still while the user picks the text. Frames live in memory only: they
/// are never written to disk, logged or sent anywhere, and are released when the overlay closes.
@MainActor
enum ScreenCapture {
    struct Frame {
        let screen: NSScreen
        let image: CGImage
        /// Pixels per point for this display's capture.
        var scale: CGFloat { CGFloat(image.width) / max(1, screen.frame.width) }
    }

    enum Failure: Error { case noPermission, nothingCaptured }

    /// Whether macOS already allows Easy Write to read the screen. Never prompts.
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows the macOS prompt the first time, and opens the matching Settings pane, because
    /// macOS only prompts once per app.
    static func requestPermission() {
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// One still image per display, without Easy Write's own windows (the HUD, a reader card).
    static func freezeDisplays() async throws -> [Frame] {
        guard hasPermission else { throw Failure.noPermission }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        var frames: [Frame] = []
        for screen in NSScreen.screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
                  let display = content.displays.first(where: { $0.displayID == id }) else { continue }
            let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int(screen.frame.width * scale)
            config.height = Int(screen.frame.height * scale)
            config.showsCursor = false
            config.captureResolution = .best
            config.colorSpaceName = CGColorSpace.sRGB
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            frames.append(Frame(screen: screen, image: image))
        }
        guard !frames.isEmpty else { throw Failure.nothingCaptured }
        return frames
    }

    /// The app that owns the frontmost window under a point (global, bottom-left origin), so
    /// history names the app the text came from and honors its exclusions. Looks at every
    /// window layer, so a password manager's menu-bar popover counts as the password manager,
    /// not as the window behind it. Nil when the owner is system UI or can't be identified;
    /// the caller then keeps nothing in History.
    static func app(at point: NSPoint) -> NSRunningApplication? {
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        let p = CGPoint(x: point.x, y: primary.frame.maxY - point.y)   // CoreGraphics: top-left origin
        let own = ProcessInfo.processInfo.processIdentifier
        for w in list {                                                  // front to back
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            guard layer >= 0, layer < 1_000, alpha > 0.01,            // not the cursor or shields
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b), rect.contains(p) else { continue }
            guard let app = NSRunningApplication(processIdentifier: pid),
                  let id = app.bundleIdentifier, !systemUI.contains(id) else { return nil }
            return app
        }
        return nil
    }

    /// Menu bar, Dock, Control Center and friends: text read from them isn't from "an app".
    private static let systemUI: Set<String> = [
        "com.apple.dock", "com.apple.WindowManager", "com.apple.controlcenter", "com.apple.systemuiserver",
        "com.apple.notificationcenterui", "com.apple.Spotlight", "com.apple.loginwindow",
    ]

    /// The part of a frame under `rect` (points, top-left origin within that screen).
    static func crop(_ frame: Frame, to rect: CGRect) -> CGImage? {
        let s = frame.scale
        let pixels = CGRect(x: rect.minX * s, y: rect.minY * s, width: rect.width * s, height: rect.height * s)
            .integral
            .intersection(CGRect(x: 0, y: 0, width: frame.image.width, height: frame.image.height))
        guard pixels.width >= 4, pixels.height >= 4 else { return nil }
        return frame.image.cropping(to: pixels)
    }
}
