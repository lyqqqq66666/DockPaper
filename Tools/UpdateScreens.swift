import AppKit
import SwiftUI

/// Render the actual SwiftUI controls without capturing the desktop or asking
/// for Screen Recording access. Only compiled into the disposable test app.
@MainActor
enum UpdateScreens {
    static var directory: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("screens")
    }

    static func capture(_ label: String, panel: Bool = true, settings: Bool = true) async {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        for dark in [false, true] {
            let style: ColorScheme = dark ? .dark : .light
            let suffix = dark ? "dark" : "light"
            if panel {
                let view = ControlPanelView(layoutState: PanelLayoutState())
                    .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                await render(view, label + "-panel-" + suffix, width: 324, scheme: style)
            }
            if settings {
                let view = UpdateSettings(updates: AppConfig.shared.updates)
                    .frame(width: 600).padding(20).background(Color(nsColor: .windowBackgroundColor))
                await render(view, label + "-settings-" + suffix, width: 640, scheme: style)
            }
        }
    }

    private static func render<V: View>(_ view: V, _ name: String, width: CGFloat, scheme: ColorScheme) async {
        let controller = NSHostingController(rootView: view.environment(\.colorScheme, scheme).frame(width: width).fixedSize())
        let host = controller.view
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: width, height: 500),
                             styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentView = host
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            window.setContentSize(CGSize(width: width, height: ceil(controller.sizeThatFits(in: CGSize(width: width, height: 1000)).height)))
            try? await Task.sleep(for: .milliseconds(65))
        }
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        guard bounds.height > 50 && bounds.height <= 640 && bounds.width == width else {
            print("Unexpected screenshot dimensions", name, bounds, host.fittingSize)
            exit(6)
        }
        let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds)!
        host.cacheDisplay(in: bounds, to: bitmap)
        let png = bitmap.representation(using: .png, properties: [:])!
        try! png.write(to: directory.appendingPathComponent(name + ".png"))
        print("Captured \(name) \(Int(width)) × \(Int(bounds.height)) pt")
    }
}
