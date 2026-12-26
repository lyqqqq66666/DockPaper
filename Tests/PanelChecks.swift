import AppKit
import SwiftUI

/// Mount the production view offscreen. No menu bar item, active window or settings writes.
@MainActor
@main
enum PanelChecks {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let delegate = AppDelegate()
        let menu = delegate.quickMenu()
        let items = menu.items.filter { !$0.title.isEmpty }.map(\.title)
        precondition(items == ["关闭程序坞装饰", "打开管理窗口…", "摇一摇抖雪", "暂停 1 小时",
                               "暂停所有动态效果", "锁屏与屏保…", "恢复系统外观…", "退出 DockPaper"])
        precondition(menu.items.last?.keyEquivalent == "q")
        let config = AppConfig.shared
        let deadline = Date().addingTimeInterval(3600)
        config.pausedUntil = deadline
        let pause = menu.indexOfItem(withTitle: "暂停所有动态效果")
        menu.performActionForItem(at: pause)
        precondition(config.runtimeState == .allPaused && !config.canShakeNow && config.enabled)
        let pausedMenu = delegate.quickMenu()
        precondition(pausedMenu.item(withTitle: "摇一摇抖雪")?.isEnabled == false)
        pausedMenu.performActionForItem(at: pausedMenu.indexOfItem(withTitle: "恢复所有动态效果"))
        precondition(config.pausedUntil == deadline && config.runtimeState == .paused(until: deadline))
        config.pausedUntil = nil
        config.refreshRuntimeState()
        let native = delegate.setupControlPanel()
        precondition(!native.hasShadow && !native.isOpaque && native.backgroundColor == .clear)
        for height: CGFloat in [340, 525, 400] {
            native.setContentSize(NSSize(width: ControlCardMetrics.panelWidth, height: height))
            settle(native.contentView!)
            let layer = native.contentView!.layer!
            precondition(layer.masksToBounds && layer.cornerRadius == ControlCardMetrics.cornerRadius)
            precondition(layer.borderWidth == 0 && layer.cornerCurve == .continuous)
        }
        for pane in SystemPane.allCases {
            let handler = NSWorkspace.shared.urlForApplication(toOpen: pane.url)
            precondition(handler.flatMap { Bundle(url: $0)?.bundleIdentifier } == "com.apple.systempreferences")
        }
        let layout = PanelLayoutState()
        let width = ControlCardMetrics.panelWidth
        let host = NSHostingView(rootView: ControlPanelView(layoutState: layout))
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: width, height: 450),
                             styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        host.sizingOptions = []
        window.contentView = host
        precondition(PanelPage.library.parent == .companions)
        precondition(PanelPage.companions.parent == .home)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: appearance)
            for page in PanelPage.allCases {
                layout.page = page
                layout.maxMiddleHeight = nil
                settle(host)
                let natural = ceil(layout.naturalTotalHeight)
                precondition((300...640).contains(natural), "Unexpected height for \(page): \(natural)")
                window.setContentSize(NSSize(width: width, height: natural))
                settle(host)
                precondition(host.frame.width == 324 && abs(layout.naturalTotalHeight - natural) < 1)
            }
            // On a short display the content remains measurable while header and viewport stay pinned.
            layout.page = .home
            layout.maxMiddleHeight = 200
            window.setContentSize(NSSize(width: width, height: 280))
            settle(host)
            precondition(layout.middleContentHeight > 200 && host.frame.height == 280)
        }
        print("Light, dark and constrained panel layout checks passed")
    }

    private static func settle(_ host: NSView) {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
    }
}
