import AppKit
import SpriteKit
import IOKit.ps

/// Compare callbacks on existing environment probes. SpriteKit's time is not
/// necessarily on the same clock as the environment timer.
struct RenderProgress {
    private var previous: TimeInterval?
    private var stalledSince: TimeInterval?
    private var nextRetry: TimeInterval = 0

    mutating func needsRecovery(frame: TimeInterval?, visibleAndAnimating: Bool, now: TimeInterval) -> Bool {
        defer { previous = frame }
        guard visibleAndAnimating, previous == frame else {
            stalledSince = nil
            nextRetry = 0
            return false
        }
        guard let since = stalledSince else {
            stalledSince = now
            return false
        }
        guard now - since >= 2, now >= nextRetry else { return false }
        nextRetry = now + 30
        return true
    }
}

/// Occlusion only pauses the renderer. A suspended overlay leaves the window
/// list entirely, retaining its view and scene for the next activation.
final class DockOverlayPanel: NSPanel {
    func suspendOverlay() {
        if let view = contentView as? SKView, !view.isPaused { view.isPaused = true }
        if isVisible { orderOut(nil) }
    }

    func revealOverlay() {
        if !isVisible { orderFrontRegardless() }
    }
}

@MainActor
final class DockOverlayController {
    private let config = AppConfig.shared
    private let locator = DockLocator()
    private var panel: DockOverlayPanel?
    private var skView: SKView?
    private var scene: DockOverlayScene?
    private var progress = RenderProgress()

    private var sourceObserver: CFRunLoopSource?
    private var envTimer: Timer?
    private var hoverBurstTimer: Timer?
    private var pauseExpiryTimer: Timer?
    private var globalMouseMonitor: Any?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var notificationObservers: [NSObjectProtocol] = []

    // Motion-only pointer gestures. Passive icon protection is always independent.
    private var lastMousePoint: CGPoint?
    private var lastMouseTime: CFTimeInterval = 0
    private var gestures = SnowGestures()

    private var lastSnapshot: DockSnapshot?
    private var dockHoverBoostUntil: CFTimeInterval = 0
    private let topPadding: CGFloat = 128

    func start() {
        registerEnvironmentObservers()
        evaluateLifecycle(forceLayout: true)
    }

    func stop() {
        stopEnvTimer()
        cancelPauseTimer()
        removeObservers()
        destroyWindow()
    }

    /// Re-evaluates full 3-layer state machine (intent + environment -> runtime output)
    func evaluateLifecycle(forceLayout: Bool = false) {
        config.refreshRuntimeState()
        schedulePauseTimerIfNeeded()

        if config.allEffectsPaused || !config.enabled || (config.pausedUntil ?? .distantPast) > Date() {
            destroyWindow()
            // The wallpaper is independent of the Dock decoration switch.
            if !config.allEffectsPaused && PaperModel.shared.hasDesktop && !config.env.systemSuspended {
                refreshDesktopVisibility()
                ensureEnvTimer()
            } else {
                stopEnvTimer()
            }
            return
        }
        if config.pausedUntil != nil {
            config.pausedUntil = nil
        }

        // System suspension stops rendering & high-freq polling
        if config.env.systemSuspended {
            stopEnvTimer()
            suspendRendering()
            return
        }

        refreshProbeAndRender(forceLayout: forceLayout)
        ensureEnvTimer()
    }

    /// Lightweight parameter update ONLY (never triggers Dock repositioning or layout rebuild)
    func syncSceneParameters() {
        guard config.isEffectivelyActive else {
            scene?.syncConfig()
            return
        }
        if !config.interactEnabled, lastMousePoint != nil { resetGesture() }
        scene?.syncConfig()
        applyAdaptiveFrameRate()
        installMouseMonitorIfNeeded()
    }

    private func applyAdaptiveFrameRate() {
        guard let skView, let scene, config.isEffectivelyActive else { return }
        if scene.canPauseCompletely || panel?.occlusionState.contains(.visible) != true {
            if !skView.isPaused { skView.isPaused = true }
            return
        }
        if skView.isPaused { skView.isPaused = false }
        let desiredFPS = min(scene.preferredFrameRate, config.env.power.dockCap)
        if skView.preferredFramesPerSecond != desiredFPS {
            skView.preferredFramesPerSecond = desiredFPS
        }
    }

    /// Re-applies geometry when user moves manual calibration sliders
    func refreshGeometryOnly() {
        guard config.isEffectivelyActive else { return }
        refreshProbeAndRender(forceLayout: true)
    }

    func triggerShake() {
        guard config.canShakeNow else { return }
        scene?.triggerShake()
        applyAdaptiveFrameRate()
    }

    func tryInteraction() -> Bool {
        guard config.canShakeNow else { return false }
        evaluateLifecycle(forceLayout: true)
        guard scene?.tryInteraction() == true else { return false }
        applyAdaptiveFrameRate()
        return true
    }

    func triggerSpiral() {
        guard config.canSpiralNow else { return }
        scene?.triggerSpiral()
        applyAdaptiveFrameRate()
    }

    // MARK: - Window Lifecycle

    private func ensureWindow() {
        if panel != nil { return }

        let initialRect = NSRect(x: 200, y: 0, width: 640, height: 220)
        let panel = DockOverlayPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenNone, .stationary, .ignoresCycle]
        panel.animationBehavior = .none

        self.panel = panel
        let scene = DockOverlayScene(size: initialRect.size)
        self.scene = scene
        attachRenderer(to: panel, scene: scene)
    }

    private func attachRenderer(to panel: NSPanel, scene: DockOverlayScene) {
        skView?.presentScene(nil)
        let view = SKView(frame: NSRect(origin: .zero, size: panel.frame.size))
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.autoresizingMask = [.width, .height]
        view.preferredFramesPerSecond = config.lowPowerMode ? 30 : 60
        panel.contentView = view
        skView = view
        view.presentScene(scene)
    }

    // When launched behind the lock screen the window can become visible
    // without SpriteKit ever starting its display link. Preserve the theater
    // and its snow, replacing only the stalled view.
    private func checkRenderProgress() {
        guard let panel, let scene, let skView else { return }
        let running = config.isEffectivelyActive && panel.isVisible && panel.alphaValue > 0 &&
            panel.occlusionState.contains(.visible) && !skView.isPaused && !scene.canPauseCompletely
        if progress.needsRecovery(frame: scene.lastUpdateTime, visibleAndAnimating: running,
                                  now: CACurrentMediaTime()) {
            attachRenderer(to: panel, scene: scene)
            scene.syncConfig()
            applyAdaptiveFrameRate()
        }
    }

    private func suspendRendering() {
        scene?.stopPreview()
        progress = RenderProgress()
        removeMouseMonitor()
        panel?.suspendOverlay()
    }

    private func destroyWindow() {
        suspendRendering()
        skView?.presentScene(nil)
        panel?.close()
        panel = nil
        skView = nil
        scene = nil
    }

    // MARK: - Environment Probing & Adaptive 60 Hz Hover Burst

    private func ensureEnvTimer() {
        let desiredInterval: TimeInterval
        switch config.runtimeState {
        case .unsupportedOrientation:
            desiredInterval = 1.5
        case .occluded:
            desiredInterval = 0.85
        default:
            // Calm 1.0s background cadence; hover burst timer handles display-rate tracking on demand
            desiredInterval = 1.0
        }

        if let timer = envTimer, abs(timer.timeInterval - desiredInterval) < 0.05 {
            return
        }
        stopEnvTimer()
        envTimer = Timer.scheduledTimer(withTimeInterval: desiredInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.config.enabled || self.config.pausedUntil != nil {
                    self.refreshDesktopVisibility()
                    return
                }
                self.refreshProbeAndRender(forceLayout: false)
                self.checkRenderProgress()
                self.ensureEnvTimer()
            }
        }
        envTimer?.tolerance = desiredInterval * 0.1
    }

    private func refreshDesktopVisibility() {
        guard let snap = locator.currentSnapshot(manualWidthOffset: 0, manualYOffset: 0) else { return }
        config.updateEnvironment {
            $0.orientation = snap.orientation
            $0.isDockHidden = snap.isHidden
            $0.isFullscreen = snap.isFullscreen
        }
    }

    private func stopEnvTimer() {
        envTimer?.invalidate()
        envTimer = nil
    }

    /// The settling interval is for geometry only. Enter/leave events are delivered
    /// immediately, even if the pointer returns before the Dock finishes shrinking.
    private func trackHover(at point: CGPoint, sampleBounds: Bool) {
        guard let previous = lastSnapshot, config.isEffectivelyActive else { return }
        if !sampleBounds && !previous.isPointerInDockBand && !previous.containsPointer(point) { return }
        let snap = locator.trackingSnapshot(
            from: previous, pointer: point, sampleBounds: sampleBounds,
            manualWidthOffset: CGFloat(config.manualWidthOffset),
            manualYOffset: CGFloat(config.manualYOffset)
        )
        if snap.isUsingAccessibility &&
            (snap.isPointerInDockBand != previous.isPointerInDockBand ||
             (!sampleBounds && snap.isPointerInDockBand)) {
            dockHoverBoostUntil = CACurrentMediaTime() + 0.35
            startHoverBurstTimerIfNeeded()
        }
        if snap != previous {
            applySnapshot(snap, forceLayout: false, pointer: point)
        } else if snap.isPointerInDockBand && !sampleBounds {
            updatePassivePointer(point, inDockBand: true)
            // A stationary, flakes-off scene can be paused on the crest.
            // Entering the icons below it does not change the broad AX band.
            if skView?.isPaused == true { applyAdaptiveFrameRate() }
        }
    }

    private func updatePassivePointer(_ point: CGPoint, inDockBand: Bool) {
        guard let panel else { return }
        let local = CGPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)
        scene?.handlePassivePointer(scenePoint: inDockBand ? local : nil, inDockBand: inDockBand)
    }

    private func startHoverBurstTimerIfNeeded() {
        guard hoverBurstTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.trackHover(at: NSEvent.mouseLocation, sampleBounds: true)
                if CACurrentMediaTime() >= self.dockHoverBoostUntil || !self.config.isEffectivelyActive {
                    self.stopHoverBurstTimer()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverBurstTimer = timer
    }

    private func stopHoverBurstTimer() {
        hoverBurstTimer?.invalidate()
        hoverBurstTimer = nil
    }

    private func schedulePauseTimerIfNeeded() {
        cancelPauseTimer()
        guard config.enabled, let until = config.pausedUntil else { return }
        let remaining = until.timeIntervalSinceNow
        guard remaining > 0 else {
            config.pausedUntil = nil
            return
        }
        let nextFire = min(remaining, 30.0)
        pauseExpiryTimer = Timer.scheduledTimer(withTimeInterval: nextFire, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let until = self.config.pausedUntil, until <= Date() {
                    self.config.pausedUntil = nil
                } else {
                    self.config.refreshRuntimeState()
                    self.schedulePauseTimerIfNeeded()
                }
            }
        }
    }

    private func cancelPauseTimer() {
        pauseExpiryTimer?.invalidate()
        pauseExpiryTimer = nil
    }

    private func refreshProbeAndRender(forceLayout: Bool) {
        let point = NSEvent.mouseLocation
        guard let raw = locator.currentSnapshot(
            manualWidthOffset: CGFloat(config.manualWidthOffset),
            manualYOffset: CGFloat(config.manualYOffset),
            pointerInDockBand: lastSnapshot?.containsPointer(point) == true,
            preserveRestingBounds: CACurrentMediaTime() < dockHoverBoostUntil
        ) else {
            suspendRendering()
            return
        }
        let snap = locator.trackingSnapshot(
            from: raw, pointer: point, sampleBounds: false,
            manualWidthOffset: CGFloat(config.manualWidthOffset),
            manualYOffset: CGFloat(config.manualYOffset)
        )
        applySnapshot(snap, forceLayout: forceLayout, pointer: point)
    }

    private func applySnapshot(_ snap: DockSnapshot, forceLayout: Bool, pointer: CGPoint) {
        config.updateEnvironment { env in
            env.orientation = snap.orientation
            env.isDockHidden = snap.isHidden
            env.isUsingAccessibility = snap.isUsingAccessibility
            env.isFullscreen = snap.isFullscreen
            env.isNarrowGap = snap.isNarrowGap
            env.layoutTier = snap.layoutTier
            env.isDockUncertain = snap.isUncertain
            env.isMagnificationActive = snap.isMagnificationActive
            env.leftGap = snap.leftGap
            env.rightGap = snap.rightGap
        }

        guard config.isEffectivelyActive else {
            suspendRendering()
            return
        }

        let justActivated = lastSnapshot == nil
        if justActivated {
            ensureWindow()
            installMouseMonitorIfNeeded()
        }
        lastSnapshot = snap

        guard let panel, let scene else { return }

        // Keep the entire lower edge covered. Magnification only changes the
        // local gap in the snow, so it never reallocates the backing surface.
        let height = topPadding + max(0, snap.restingDockRect.maxY - snap.screenFrame.minY)
        let windowFrame = CGRect(origin: snap.screenFrame.origin,
            size: CGSize(width: snap.screenFrame.width, height: min(snap.screenFrame.height, height)))
        if panel.frame != windowFrame {
            panel.setFrame(windowFrame, display: true)
            scene.size = windowFrame.size
        }

        let currentFrame = panel.frame
        let occludedSceneX = snap.occludedScreenX.map {
            ($0.lowerBound - currentFrame.minX) ... ($0.upperBound - currentFrame.minX)
        }
        let obstructionChanged = occludedSceneX != config.env.occludedSceneX
        if obstructionChanged {
            config.updateEnvironment { env in
                env.occludedSceneX = occludedSceneX
                env.isActiveWindowNearDock = snap.isActiveWindowNearDock
            }
        }
        let restingInScene = CGRect(
            x: snap.restingDockRect.minX - currentFrame.minX,
            y: snap.restingDockRect.minY - currentFrame.minY,
            width: snap.restingDockRect.width,
            height: snap.restingDockRect.height
        )
        let liveInScene = CGRect(
            x: snap.liveDockRect.minX - currentFrame.minX,
            y: snap.liveDockRect.minY - currentFrame.minY,
            width: snap.liveDockRect.width,
            height: snap.liveDockRect.height
        )
        scene.updateLayout(
            restingDockInScene: restingInScene,
            liveDockInScene: liveInScene,
            layoutTier: snap.layoutTier,
            isMagnificationActive: snap.isMagnificationActive,
            isPointerInDockBand: snap.isPointerInDockBand
        )
        updatePassivePointer(pointer, inDockBand: snap.isPointerInDockBand)
        // A hidden chimney may have been the last animation. Re-evaluate it
        // when uncovered even if the paused scene isn't receiving update().
        if justActivated || forceLayout || (obstructionChanged && skView?.isPaused == true) {
            scene.syncConfig()
        }
        if justActivated { panel.revealOverlay() }
        applyAdaptiveFrameRate()
    }

    // MARK: - Decoupled Passive Safety & Active Gesture Tracking

    private func installMouseMonitorIfNeeded() {
        guard config.isEffectivelyActive else {
            removeMouseMonitor()
            return
        }
        if globalMouseMonitor != nil { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                       .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated {
                self?.handleGlobalMouseMove(dragging: event.type != .mouseMoved)
            }
        }
    }

    private func removeMouseMonitor() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
        stopHoverBurstTimer()
        if lastSnapshot != nil {
            lastSnapshot = nil
            dockHoverBoostUntil = 0
            locator.invalidateTracking()
            config.updateEnvironment {
                $0.isMagnificationActive = false
                $0.isActiveWindowNearDock = false
                $0.occludedSceneX = nil
            }
            scene?.handlePassivePointer(scenePoint: nil, inDockBand: false)
            resetGesture()
        }
    }

    private func resetGesture() {
        lastMousePoint = nil
        lastMouseTime = 0
        gestures.reset()
        scene?.resetPointerState()
    }

    private func handleGlobalMouseMove(dragging: Bool) {
        guard let panel, let scene, config.isEffectivelyActive else { return }
        let now = CACurrentMediaTime()
        let mouseScreen = NSEvent.mouseLocation
        // Passive protection stays active during drags and with interaction disabled.
        trackHover(at: mouseScreen, sampleBounds: false)
        let frame = panel.frame
        guard config.interactEnabled, !dragging, NSEvent.pressedMouseButtons == 0,
              let snap = lastSnapshot, frame.contains(mouseScreen),
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            if lastMousePoint != nil {
                resetGesture()
                applyAdaptiveFrameRate()
            }
            return
        }

        if now - lastMouseTime > 0.2 { resetGesture() }
        let local = CGPoint(x: mouseScreen.x - frame.minX, y: mouseScreen.y - frame.minY)
        let dt = max(0.004, now - lastMouseTime)
        let vx = (local.x - (lastMousePoint?.x ?? local.x)) / CGFloat(dt)
        lastMousePoint = local
        lastMouseTime = now

        let zone = SnowPointerZone.at(mouseScreen, resting: snap.restingDockRect, live: snap.liveDockRect)
        let result = gestures.move(local, zone: zone, velocity: vx, time: now,
                                   sensitivity: config.winter.sensitivity,
                                   shake: config.winter.shake, spiral: config.winter.spiral)
        switch result {
        case .shake: scene.triggerShake()
        case .spiral(let center): scene.triggerSpiral(at: center)
        case nil: scene.handlePointerMoved(scenePoint: local, velocityX: vx)
        }
        applyAdaptiveFrameRate()
    }

    // MARK: - System Environment Observers (Properly Stored & Removed)

    private func registerEnvironmentObservers() {
        removeObservers()
        let wsnc = NSWorkspace.shared.notificationCenter

        let wsEvents: [(NSNotification.Name, @Sendable (inout EnvironmentSnapshot) -> Void)] = [
            (NSWorkspace.willSleepNotification, { $0.isSystemSleeping = true }),
            (NSWorkspace.didWakeNotification, { $0.isSystemSleeping = false }),
            (NSWorkspace.screensDidSleepNotification, { $0.isScreenSleeping = true }),
            (NSWorkspace.screensDidWakeNotification, { $0.isScreenSleeping = false }),
            (NSWorkspace.sessionDidResignActiveNotification, { $0.isSessionInactive = true }),
            (NSWorkspace.sessionDidBecomeActiveNotification, { $0.isSessionInactive = false })
        ]
        for (name, mutator) in wsEvents {
            let token = wsnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.config.updateEnvironment(mutator)
                    self.evaluateLifecycle(forceLayout: true)
                }
            }
            workspaceObservers.append(token)
        }

        let wakeTriggers = [
            NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        for name in wakeTriggers {
            let token = wsnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if name == NSWorkspace.didLaunchApplicationNotification ||
                        name == NSWorkspace.didTerminateApplicationNotification {
                        self.locator.invalidateRunningApplications()
                    } else {
                        self.resetGesture()
                    }
                    self.evaluateLifecycle(forceLayout: name == NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
                }
            }
            workspaceObservers.append(token)
        }

        let nc = NotificationCenter.default
        notificationObservers.append(
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
                guard let window = note.object as? NSWindow else { return }
                MainActor.assumeIsolated {
                    guard let self, window === self.panel else { return }
                    self.applyAdaptiveFrameRate()
                }
            }
        )
        // AC changes can occur without a Low Power Mode transition.
        sourceObserver = IOPSNotificationCreateRunLoopSource({ _ in
            Task { @MainActor in
                AppConfig.shared.updateEnvironment { $0.isOnBattery = PowerMonitor.readIsOnBattery() }
            }
        }, nil)?.takeRetainedValue()
        if let sourceObserver { CFRunLoopAddSource(CFRunLoopGetMain(), sourceObserver, .commonModes) }
        notificationObservers.append(
            nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.config.updateEnvironment {
                        $0.isSystemLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                        $0.isOnBattery = PowerMonitor.readIsOnBattery()
                    }
                    self.evaluateLifecycle(forceLayout: false)
                }
            }
        )
        notificationObservers.append(
            nc.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.config.updateEnvironment {
                        $0.thermalState = ProcessInfo.processInfo.thermalState
                    }
                    self.applyAdaptiveFrameRate()
                }
            }
        )
        notificationObservers.append(
            nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.evaluateLifecycle(forceLayout: true)
                }
            }
        )
    }

    private func removeObservers() {
        if let sourceObserver { CFRunLoopSourceInvalidate(sourceObserver) }
        sourceObserver = nil
        let wsnc = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers { wsnc.removeObserver(token) }
        workspaceObservers.removeAll()

        let nc = NotificationCenter.default
        for token in notificationObservers { nc.removeObserver(token) }
        notificationObservers.removeAll()
    }
}
