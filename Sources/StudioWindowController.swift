import AppKit
import SwiftUI

@MainActor
final class StudioWindowController: NSObject, NSWindowDelegate, ObservableObject {
    static let shared = StudioWindowController()

    static let defaultSize = CGSize(width: 1060, height: 720)
    static let minWindowSize = CGSize(width: 860, height: 560)

    private(set) var window: NSWindow?
    @Published var selectedSection: StudioSection = .overview

    func show(section: StudioSection? = nil) {
        if let section { selectedSection = section }
        ScreenSaverManager.shared.refreshStatus()

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let targetFrame = Self.clampedInitialFrame(for: Self.targetScreen())
        let win = NSWindow(
            contentRect: targetFrame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = "DockPaper 管理中心"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isReleasedWhenClosed = false
        win.minSize = Self.minWindowSize
        win.delegate = self
        win.contentView = NSHostingView(rootView: StudioView())
        win.setFrame(targetFrame, display: true)
        window = win

        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // Keep the window reference released cleanly so reopening recreates fresh view bindings
        // without terminating the menu-bar resident app.
        window = nil
    }

    /// Computes a clamped initial frame centered inside the screen's visible area
    /// so smaller 13"/13.6" MacBook Airs never clip under the menu bar, notch, or Dock.
    static func clampedInitialFrame(for visibleFrame: CGRect, margin: CGFloat = 24) -> CGRect {
        let usableWidth = max(640, visibleFrame.width - margin * 2)
        let usableHeight = max(480, visibleFrame.height - margin * 2)
        let width = min(defaultSize.width, usableWidth)
        let height = min(defaultSize.height, usableHeight)
        let x = round(visibleFrame.midX - width * 0.5)
        let y = round(visibleFrame.midY - height * 0.5)
        return CGRect(x: x, y: y, width: round(width), height: round(height))
    }

    private static func targetScreen() -> CGRect {
        let screen = NSScreen.main ?? NSScreen.screens.first
        return screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
