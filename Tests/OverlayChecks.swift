import AppKit
import SpriteKit

/// Headless checks exercise SpriteKit with no real pointer events or system preference changes.
@main
@MainActor
enum OverlayChecks {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        var progress = RenderProgress()
        precondition(!progress.needsRecovery(frame: nil, visibleAndAnimating: false, now: 0))
        precondition(!progress.needsRecovery(frame: nil, visibleAndAnimating: true, now: 100))
        precondition(progress.needsRecovery(frame: nil, visibleAndAnimating: true, now: 102))
        precondition(!progress.needsRecovery(frame: nil, visibleAndAnimating: true, now: 103))
        precondition(!progress.needsRecovery(frame: 1, visibleAndAnimating: true, now: 104))
        precondition(!progress.needsRecovery(frame: 1, visibleAndAnimating: true, now: 105))
        precondition(progress.needsRecovery(frame: 1, visibleAndAnimating: true, now: 107))
        precondition(!progress.needsRecovery(frame: 1, visibleAndAnimating: false, now: 150))
        let config = AppConfig.shared
        var state = EnvironmentSnapshot()
        state.isDockHidden = true
        precondition(!state.updatesSuspended)
        state.isScreenSleeping = true
        precondition(state.updatesSuspended)
        state.isScreenSleeping = false
        state.thermalState = .critical
        precondition(state.updatesSuspended)
        state.thermalState = .fair
        precondition(!state.updatesSuspended)
        config.updateEnvironment {
            $0.isSystemLowPower = true
        }
        precondition(!config.isEffectivelyActive)
        config.updateEnvironment { $0.isSystemLowPower = false; $0.isDockHidden = true }
        precondition(!config.isEffectivelyActive)
        config.updateEnvironment { $0.isDockHidden = false; $0.isFullscreen = true }
        precondition(!config.isEffectivelyActive)
        config.updateEnvironment { $0.isFullscreen = false; $0.isSessionInactive = true }
        precondition(!config.isEffectivelyActive)
        config.updateEnvironment { $0.isSessionInactive = false; $0.orientation = .left }
        precondition(!config.isEffectivelyActive)
        config.updateEnvironment { $0.orientation = .bottom }
        precondition(config.isEffectivelyActive)
        let rest = CGRect(x: 34, y: 10, width: 1444, height: 62)
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        var snap = DockSnapshot(dockRect: rest, restingDockRect: rest, liveDockRect: rest,
            screenFrame: screen, orientation: .bottom, isHidden: false, isUsingAccessibility: true,
            occludedScreenX: nil, isFullscreen: false, isUncertain: false, isNarrowGap: true,
            layoutTier: .onLedge, isMagnificationActive: false, isPointerInDockBand: false,
            leftGap: 34, rightGap: 34)
        let parked = CGPoint(x: 780, y: 37)
        snap.updateHover(at: CGPoint(x: 780, y: -1), magnificationEnabled: true)
        precondition(!snap.isPointerInDockBand)
        snap.updateHover(at: parked, magnificationEnabled: false)
        precondition(snap.isPointerInDockBand && !snap.isMagnificationActive)
        snap.liveDockRect = rest.insetBy(dx: -14, dy: 0)
        snap.updateHover(at: parked, magnificationEnabled: false)
        precondition(snap.isMagnificationActive)
        snap.liveDockRect = rest
        snap.isHidden = true
        snap.updateHover(at: parked, magnificationEnabled: true)
        precondition(!snap.isPointerInDockBand)
        snap.isHidden = false
        func window(_ pid: Int, _ x: CGFloat, _ bottom: CGFloat) -> [String: Any] {
            let bounds = CGRect(x: x, y: 982 - bottom - 600, width: 1300, height: 600)
            return [kCGWindowOwnerPID as String: NSNumber(value: pid), kCGWindowLayer as String: 0,
                    kCGWindowBounds as String: bounds.dictionaryRepresentation]
        }
        func covered(_ list: [[String: Any]]) -> ClosedRange<CGFloat>? {
            DockLocator.occlusion(frontPID: 12, windowList: list, dockRect: rest,
                                  screenFrame: screen, primaryHeight: 982)
        }
        precondition(covered([window(13, 100, 72)]) == nil)
        precondition(covered([window(12, 20, 135), window(12, 600, 72)]) == nil)
        precondition(covered([window(12, 1750, 72), window(12, 600, 72)]) == 600...1478)

        let size = CGSize(width: 1512, height: 218)
        let view = SKView(frame: CGRect(origin: .zero, size: size))
        view.allowsTransparency = true
        let scene = DockOverlayScene(size: size)
        view.presentScene(scene)
        let panel = DockOverlayPanel(contentRect: CGRect(x: -32000, y: -32000, width: size.width, height: size.height),
                                     styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.contentView = view
        for _ in 0..<2 {
            panel.revealOverlay()
            precondition(panel.isVisible && view.scene === scene)
            view.isPaused = false
            panel.suspendOverlay()
            panel.suspendOverlay()
            precondition(!panel.isVisible && view.isPaused && view.scene === scene)
        }
        panel.contentView = nil
        var time = 1.0
        func advance(_ seconds: Double) {
            let frames = max(1, Int(ceil(seconds * 60)))
            for _ in 0..<frames {
                time += seconds / Double(frames)
                scene.update(time)
            }
        }
        func point(_ p: CGPoint) {
            snap.updateHover(at: p, magnificationEnabled: true)
            scene.updateLayout(restingDockInScene: rest, liveDockInScene: rest, layoutTier: .onLedge,
                isMagnificationActive: snap.isMagnificationActive, isPointerInDockBand: snap.isPointerInDockBand)
            scene.handlePassivePointer(scenePoint: snap.isPointerInDockBand ? p : nil, inDockBand: snap.isPointerInDockBand)
        }
        let away = CGPoint(x: 780, y: 207)
        point(away)
        scene.syncConfig()
        advance(0.6)
        precondition(scene.preferredFrameRate == 15)
        advance(1.4)
        if config.canShakeNow { precondition(scene.preferredFrameRate == 30) }
        for delay in [0.22, 0.70] {
            point(CGPoint(x: 68, y: 37))
            advance(1.1)
            point(away)
            advance(delay)
            point(parked)
            advance(1.0 / 60)
            checkGap(view, scene, size)
            advance(1.05)
            checkGap(view, scene, size)
            point(away)
            advance(1.2)
        }
        // Simulate replacing a stalled view while retaining the same scene.
        view.presentScene(nil)
        let replacement = SKView(frame: CGRect(origin: .zero, size: size))
        replacement.allowsTransparency = true
        replacement.presentScene(scene)
        replacement.isPaused = true
        scene.syncConfig()
        point(parked)
        advance(0.3)
        checkGap(replacement, scene, size)
        config.interactEnabled = false
        config.snowEnabled = false
        scene.syncConfig()
        point(parked)
        advance(0.2)
        checkGap(replacement, scene, size)
        point(away)
        config.catEnabled = false
        config.visitorsEnabled = false
        config.winter.decorations = [.pine]
        scene.syncConfig()
        advance(5)
        precondition(scene.canPauseCompletely)
        config.winter.decorations = [.pine, .lights]
        scene.syncConfig()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            precondition(!scene.canPauseCompletely)
        }
        config.lightLevel = 0
        scene.syncConfig()
        precondition(scene.canPauseCompletely)
        print("Overlay and lifecycle checks passed")
    }

    // Read back real rendered alpha in the badge and label area. Distant props
    // must still have opaque pixels, so a blank or hidden scene cannot pass.
    private static func checkGap(_ view: SKView, _ scene: SKScene, _ size: CGSize) {
        let image = view.texture(from: scene, crop: CGRect(origin: .zero, size: size))!.cgImage()
        let w = image.width, h = image.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let scale = CGFloat(w) / size.width
        var near = 0, far = 0
        for y in Int(43 * scale)..<Int(164 * scale) {
            for x in 0..<w where pixels[((h - y - 1) * w + x) * 4 + 3] > 24 {
                if abs(CGFloat(x) / scale - 780) < 85 { near += 1 }
                if CGFloat(x) / scale > 1290 { far += 1 }
            }
        }
        precondition(near == 0 && far > 100, "unexpected pixels in protected area or missing gift")
    }
}
