import AppKit
import Combine
import SwiftUI

/// Non-activating borderless panel that can still become key so `Esc`, Tab focus,
/// and arrow keys work cleanly without stealing active-app focus.
private final class GlassControlPanel: NSPanel {
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let config = AppConfig.shared
    private let overlayController = DockOverlayController()
    private let layoutState = PanelLayoutState()

    private var statusItem: NSStatusItem?
    private var controlPanel: GlassControlPanel?
    private var hostingView: NSHostingView<ControlPanelView>?

    private var localClickMonitor: Any?
    private var globalClickMonitor: Any?
    private var keyMonitor: Any?

    private var notificationObservers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var cancellables: Set<AnyCancellable> = []

    private var isResizeScheduled = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        config.applyAppearance()
        setupStatusItem()
        setupObservers()

        layoutState.onMeasuredHeightChanged = { [weak self] in
            self?.schedulePanelResize(animated: true)
        }

        config.onIntentOrStateChange = { [weak self] in
            self?.overlayController.evaluateLifecycle(forceLayout: false)
            self?.updateStatusIconAppearance()
            self?.schedulePanelResize(animated: true)
        }
        config.onSceneParamChange = { [weak self] in
            self?.overlayController.syncSceneParameters()
        }
        config.onGeometryOffsetChange = { [weak self] in
            self?.overlayController.refreshGeometryOnly()
        }
        config.onShakeRequested = { [weak self] in
            self?.overlayController.triggerShake()
        }
        config.onTryInteraction = { [weak self] in
            guard let self, self.overlayController.tryInteraction() else { return false }
            self.hideControlPanel()
            return true
        }
        config.onSpiralRequested = { [weak self] in
            self?.overlayController.triggerSpiral()
        }
        config.onQuitRequested = { [weak self] in
            self?.config.flushDefaultsNow()
            NSApp.terminate(nil)
        }
        config.$statusMessage
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.schedulePanelResize(animated: true)
            }
            .store(in: &cancellables)

        config.$loginItemStatus
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.schedulePanelResize(animated: true)
            }
            .store(in: &cancellables)

        overlayController.start()
        PaperModel.shared.start()
        ScreenSaverManager.shared.startWatching()
        if CommandLine.arguments.contains("--preview-duel") {
            _ = config.onTryInteraction?()
        }
        updateStatusIconAppearance()
    }

    func applicationWillTerminate(_ notification: Notification) {
        config.flushDefaultsNow()
        ScreenSaverManager.shared.stopWatching()
        overlayController.stop()
        removeDismissMonitors()
        removeObservers()
        cancellables.removeAll()
    }

    // MARK: - Status Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let symbol = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "DockPaper")
            symbol?.isTemplate = true
            button.image = symbol
            button.toolTip = "DockPaper（左键控制卡 · 右键快捷菜单）"
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    private func updateStatusIconAppearance() {
        statusItem?.button?.appearsDisabled = !config.isEffectivelyActive
    }

    private func statusItemButtonScreenFrame() -> NSRect? {
        guard let button = statusItem?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    // MARK: - Single-Layer Native Liquid Glass Control Panel

    @discardableResult
    func setupControlPanel() -> NSPanel {
        let hosting = NSHostingView(rootView: ControlPanelView(layoutState: layoutState))
        // Pre-measure exact intrinsic height once BEFORE clearing sizingOptions so the very first open has 0pt jump!
        hosting.frame = NSRect(x: 0, y: 0, width: ControlCardMetrics.panelWidth, height: 420)
        hosting.layoutSubtreeIfNeeded()
        let measuredFirstHeight = max(360, ceil(hosting.fittingSize.height))
        let initialSize = NSSize(width: ControlCardMetrics.panelWidth, height: measuredFirstHeight)

        let panel = GlassControlPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The native glass already supplies its own edge. A window shadow
        // follows the rectangular backing surface during animated resizes.
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.onCancel = { [weak self] in
            // Never animate keyboard-initiated Esc dismiss (instant 0ms response)
            self?.hideControlPanel()
        }

        // Now clear sizingOptions so SwiftUI never fights NSGlassEffectView's compositor bounds
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: initialSize)
        hosting.autoresizingMask = [.width, .height]

        let container = NSView(frame: NSRect(origin: .zero, size: initialSize))
        container.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: container.bounds)
            glass.autoresizingMask = [.width, .height]
            glass.cornerRadius = ControlCardMetrics.cornerRadius
            glass.contentView = container
            panel.contentView = glass
        } else {
            let effect = NSVisualEffectView(frame: container.bounds)
            effect.material = .popover
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = ControlCardMetrics.cornerRadius
            effect.layer?.masksToBounds = true
            effect.autoresizingMask = [.width, .height]
            effect.addSubview(container)
            panel.contentView = effect
        }

        if let surface = panel.contentView {
            surface.wantsLayer = true
            surface.layer?.cornerRadius = ControlCardMetrics.cornerRadius
            surface.layer?.cornerCurve = .continuous
            surface.layer?.masksToBounds = true
            surface.layer?.borderWidth = 0
        }
        self.hostingView = hosting
        self.controlPanel = panel
        return panel
    }

    private func measureIntrinsicPanelHeight() -> CGFloat {
        if layoutState.middleContentHeight > 1 {
            return ceil(layoutState.naturalTotalHeight)
        }
        guard let hosting = hostingView else { return 416 }
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.layoutSubtreeIfNeeded()
        let h = ceil(hosting.fittingSize.height)
        hosting.sizingOptions = []
        return max(360, h)
    }

    private func schedulePanelResize(animated: Bool) {
        guard controlPanel?.isVisible == true, !isResizeScheduled else { return }
        isResizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isResizeScheduled = false
            self.resizePanelKeepingTopPinned(animated: animated)
        }
    }

    private func targetScreenForPanel() -> NSScreen {
        if let btnWindow = statusItem?.button?.window, let screen = btnWindow.screen {
            return screen
        }
        if let screen = controlPanel?.screen {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    private func computeTargetPanelFrame(anchoredTo buttonFrame: NSRect?) -> NSRect {
        let screen = targetScreenForPanel()
        let visible = screen.visibleFrame
        let maxPanelHeight = max(240, visible.height - 40)
        let width = ControlCardMetrics.panelWidth
        let naturalHeight = measureIntrinsicPanelHeight()

        let desiredHeight: CGFloat
        if naturalHeight > maxPanelHeight {
            let chromeOverhead = max(0, naturalHeight - layoutState.middleContentHeight)
            let clampedMiddle = max(120, floor(maxPanelHeight - chromeOverhead))
            if layoutState.maxMiddleHeight != clampedMiddle {
                layoutState.maxMiddleHeight = clampedMiddle
            }
            desiredHeight = maxPanelHeight
        } else {
            if layoutState.maxMiddleHeight != nil {
                layoutState.maxMiddleHeight = nil
            }
            desiredHeight = max(160, naturalHeight)
        }

        let originX: CGFloat
        let topEdge: CGFloat
        if let buttonFrame {
            let centeredX = buttonFrame.midX - width * 0.5
            originX = max(visible.minX + 8, min(centeredX, visible.maxX - width - 8))
            topEdge = buttonFrame.minY - 8
        } else if let current = controlPanel?.frame {
            originX = max(visible.minX + 8, min(current.minX, visible.maxX - width - 8))
            topEdge = current.maxY
        } else {
            originX = visible.midX - width * 0.5
            topEdge = visible.maxY - 8
        }

        let originY = max(visible.minY + 8, topEdge - desiredHeight)
        return NSRect(x: round(originX), y: round(originY), width: width, height: round(desiredHeight))
    }

    private func resizePanelKeepingTopPinned(animated: Bool) {
        guard let panel = controlPanel, panel.isVisible else { return }
        let targetFrame = computeTargetPanelFrame(anchoredTo: nil)
        guard abs(panel.frame.height - targetFrame.height) > 0.5
                || abs(panel.frame.minY - targetFrame.minY) > 0.5
                || abs(panel.frame.minX - targetFrame.minX) > 0.5 else {
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animated && !reduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    // MARK: - Actions & Origin-Aware Presentation

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp {
            showQuickMenu(from: sender)
        } else {
            toggleControlPanel(from: sender)
        }
    }

    private func toggleControlPanel(from button: NSStatusBarButton) {
        // Keep the SwiftUI hierarchy and glass compositor out of menu-only sessions.
        if controlPanel == nil { setupControlPanel() }
        guard let panel = controlPanel else { return }
        if panel.isVisible {
            hideControlPanel()
            return
        }

        config.refreshLoginItemStatus()
        layoutState.usesKeyboard = false

        let btnFrame = statusItemButtonScreenFrame()
        let targetFrame = computeTargetPanelFrame(anchoredTo: btnFrame)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel.setFrame(targetFrame, display: false)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
            panel.makeKey()
        } else {
            // Subtle 3pt top-anchored downward glide + crisp 150ms custom ease-out
            let startFrame = targetFrame.offsetBy(dx: 0, dy: 3)
            panel.setFrame(startFrame, display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            panel.makeKey()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1.0, 0.32, 1.0)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(targetFrame, display: true)
            }
        }

        schedulePanelResize(animated: false)
        installDismissMonitors()
    }

    private func hideControlPanel() {
        guard let panel = controlPanel else { return }
        layoutState.usesKeyboard = false
        if config.showDebugFrame {
            config.showDebugFrame = false
        }
        panel.orderOut(nil)
        if layoutState.page != .home {
            layoutState.page = .home
            layoutState.maxMiddleHeight = nil
            layoutState.middleContentHeight = 0
        }
        removeDismissMonitors()
    }

    private func showQuickMenu(from button: NSStatusBarButton) {
        hideControlPanel()
        let menu = NSMenu()

        let toggleTitle = config.enabled ? "关闭程序坞装饰" : "启用程序坞装饰"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(toggleEnabled), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let studioItem = NSMenuItem(title: "打开管理窗口…", action: #selector(openStudio), keyEquivalent: ",")
        studioItem.target = self
        menu.addItem(studioItem)

        let shakeItem = NSMenuItem(title: "摇一摇抖雪", action: #selector(shakeAction), keyEquivalent: "")
        shakeItem.target = self
        shakeItem.isEnabled = config.canShakeNow
        menu.addItem(shakeItem)

        let pauseTitle = config.pausedUntil != nil ? "立即恢复" : "暂停 1 小时"
        let pauseItem = NSMenuItem(title: pauseTitle, action: #selector(togglePauseOneHour), keyEquivalent: "")
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 DockPaper", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        if let event = NSApp.currentEvent {
            NSMenu.popUpContextMenu(menu, with: event, for: button)
        }
    }

    @objc private func toggleEnabled() {
        config.enabled.toggle()
    }

    @objc private func openStudio() {
        StudioWindowController.shared.show()
    }

    @objc private func shakeAction() {
        overlayController.triggerShake()
    }

    @objc private func togglePauseOneHour() {
        if config.pausedUntil != nil {
            config.pausedUntil = nil
        } else {
            config.pausedUntil = Date().addingTimeInterval(3600)
        }
    }

    @objc private func quitApp() {
        config.flushDefaultsNow()
        NSApp.terminate(nil)
    }

    // MARK: - Event Monitors (Stored & Removed Cleanly)

    private func installDismissMonitors() {
        removeDismissMonitors()

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let mouseLocation = NSEvent.mouseLocation
                if let btnFrame = self.statusItemButtonScreenFrame(), btnFrame.contains(mouseLocation) {
                    return
                }
                if let panelFrame = self.controlPanel?.frame, panelFrame.contains(mouseLocation) {
                    return
                }
                self.hideControlPanel()
            }
        }

        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let panel = self.controlPanel, panel.isVisible else { return event }
            self.layoutState.usesKeyboard = false
            let screenPoint: NSPoint
            if let window = event.window {
                screenPoint = window.convertPoint(toScreen: event.locationInWindow)
            } else {
                screenPoint = NSEvent.mouseLocation
            }
            if let btnFrame = self.statusItemButtonScreenFrame(), btnFrame.contains(screenPoint) {
                return event
            }
            if panel.frame.contains(screenPoint) {
                return event
            }
            self.hideControlPanel()
            return event
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 48 { self?.layoutState.usesKeyboard = true }
            if event.keyCode == 53, self?.controlPanel?.isVisible == true {
                self?.hideControlPanel()
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let monitor = localClickMonitor {
            NSEvent.removeMonitor(monitor)
            localClickMonitor = nil
        }
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    // MARK: - Observers (Stored & Removed Cleanly)

    private func setupObservers() {
        removeObservers()

        let nc = NotificationCenter.default
        notificationObservers.append(
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.config.refreshLoginItemStatus()
                    ScreenSaverManager.shared.refreshStatus()
                }
            }
        )
        notificationObservers.append(
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.hideControlPanel()
                }
            }
        )

        let wsnc = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(
            wsnc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.hideControlPanel()
                }
            }
        )
        workspaceObservers.append(
            wsnc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.hideControlPanel()
                }
            }
        )
    }

    private func removeObservers() {
        let nc = NotificationCenter.default
        for token in notificationObservers {
            nc.removeObserver(token)
        }
        notificationObservers.removeAll()

        let wsnc = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            wsnc.removeObserver(token)
        }
        workspaceObservers.removeAll()
    }
}
