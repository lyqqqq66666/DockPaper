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
            #if PANEL_TEST
            layout.page = .home
            for state in [UpdateCoordinator.Phase.idle, .downloading(68), .verifying, .ready, .installing] {
                config.updates.preview(state, intro: state == .idle)
                settle(host)
                let h = layout.naturalTotalHeight
                precondition((300...640).contains(h) && host.frame.width == 324, "Update strip \(state) height \(h)")
            }
            config.updates.preview(.idle)
            #endif
            // On a short display the content remains measurable while header and viewport stay pinned.
            layout.page = .home
            layout.maxMiddleHeight = 200
            window.setContentSize(NSSize(width: width, height: 280))
            settle(host)
            precondition(layout.middleContentHeight > 200 && host.frame.height == 280)
        }
        let paper = PaperModel.shared
        layout.page = .wallpaper
        layout.maxMiddleHeight = nil
        for enabled in [false, true] {
            for visible in [false, true] {
                paper.enabled = enabled
                paper.playerEnabled = visible
                precondition(paper.hasDesktop == (enabled || (visible && paper.standaloneSupported)))
                for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                    window.appearance = NSAppearance(named: appearance)
                    settle(host)
                    precondition((300...640).contains(layout.naturalTotalHeight))
                    precondition(host.frame.width == 324)
                }
            }
        }
        checkEditor()
        print("Light, dark, player editing and constrained panel layout checks passed")
    }

    private static func checkEditor() {
        let screen = CGRect(x: -1440, y: 32, width: 1440, height: 900)
        let geometry = PlayerGeometry(screen: screen, visible: screen.insetBy(dx: 0, dy: 45))
        let rect = geometry.rect(.standard)
        var results: [PlayerPlacement?] = []
        for save in [false, true] {
            var preview = CGRect.zero
            let editor = PlayerEditor(geometry: geometry, frame: rect, preview: { preview = $0 },
                                      finish: { results.append($0) })
            func mouse(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                   windowNumber: editor.windowNumber, context: nil, eventNumber: 1,
                                   clickCount: 1, pressure: 0.5)!
            }
            editor.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 100, y: 100)))
            editor.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 155, y: 123)))
            precondition(abs(preview.minX - rect.minX - 55) < 0.01)
            editor.reset()
            precondition(preview == rect && results.count == (save ? 1 : 0))
            editor.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 9, y: 9)))
            editor.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 90, y: 80)))
            precondition(preview.width < rect.width && abs(preview.maxX - rect.maxX) < 0.01)
            editor.end(save: save)
            editor.end(save: !save)
            precondition(results.last! == (save ? geometry.placement(preview) : nil))
        }
        precondition(results.count == 2)
    }

    private static func settle(_ host: NSView) {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
    }
}
