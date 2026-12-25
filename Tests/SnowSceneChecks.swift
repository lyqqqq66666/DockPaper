import AppKit
import SpriteKit

/// Simulates pointer paths only inside a detached SpriteKit view. The system
/// Dock and accessibility settings are never modified.
@main
@MainActor
enum SnowSceneChecks {
    static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let config = AppConfig.shared
        config.updateEnvironment { $0.isSystemLowPower = false; $0.isUsingAccessibility = true }
        config.snowEnabled = false
        config.propsEnabled = true
        config.interactEnabled = true
        config.winter = WinterSettings()
        // Isolate sweep particles from the theater’s independent snowball bursts.
        config.winter.hero = .off
        config.winter.companions = []
        let dock = CGRect(x: 120, y: 10, width: 1200, height: 62)
        let size = CGSize(width: 1440, height: 200)
        let scene = DockOverlayScene(size: size)
        let view = SKView(frame: CGRect(origin: .zero, size: size))
        view.presentScene(scene)
        view.isPaused = true
        scene.updateLayout(restingDockInScene: dock, liveDockInScene: dock, layoutTier: .full,
                           isMagnificationActive: true, isPointerInDockBand: true)
        scene.syncConfig()
        var time = 1.0
        func frames(_ count: Int) {
            for _ in 0..<count {
                time += 1 / 60
                scene.update(time)
            }
        }
        func pointer(x: CGFloat, y: CGFloat, velocity: CGFloat = 0) {
            let p = CGPoint(x: x, y: y)
            scene.handlePassivePointer(scenePoint: p, inDockBand: true)
            scene.handlePointerMoved(scenePoint: p, velocityX: velocity)
        }
        guard let ledge = scene.childNode(withName: "//snow.ledge") as? SKShapeNode,
              let rim = scene.childNode(withName: "//snow.rim") as? SKShapeNode else {
            preconditionFailure("Missing snow layers")
        }
        func hasSnow() -> Bool {
            ledge.path?.contains(CGPoint(x: dock.midX - ledge.position.x, y: 0.5)) == true
        }
        func active(_ name: String) -> [SKNode] {
            scene["//" + name].filter { !$0.isHidden }
        }

        // Disabled snowfall must not hide the lower rim, the swept crest or
        // the icon mask. Remaining inside the broad tracking band throughout
        // tests transitions that do not produce a new AX geometry snapshot.
        pointer(x: 720, y: 77)
        frames(120)
        precondition(!ledge.isHidden && !rim.isHidden && hasSnow())
        precondition(active("snow.powder").isEmpty)
        pointer(x: 720, y: 38)
        frames(3)
        precondition(!hasSnow())
        pointer(x: 580, y: 38, velocity: -1200)
        pointer(x: 720, y: 77, velocity: 1200)
        frames(22)
        precondition(hasSnow() && active("snow.powder").isEmpty)

        if config.canShakeNow {
            pointer(x: 758, y: 77, velocity: 1100)
            frames(3)
            let spray = active("snow.powder")
            precondition(!spray.isEmpty && spray.allSatisfy { $0.position.x < 758 })
            precondition(hasSnow())
            frames(75)
            precondition(active("snow.powder").isEmpty)
            pointer(x: 660, y: 77, velocity: -1300)
            frames(3)
            precondition(active("snow.powder").contains { $0.position.x > 660 })
            frames(250)
            precondition(hasSnow() && active("snow.powder").isEmpty)

            config.winter.sweep = false
            pointer(x: 740, y: 77, velocity: 1500)
            precondition(active("snow.powder").isEmpty)
            config.interactEnabled = false
            scene.triggerSpiral()
            frames(20)
            precondition(active("snow.spiral").count > 20)
            scene.triggerShake()
            precondition(active("snow.spiral").isEmpty && !active("snow.powder").isEmpty)
            for _ in 0..<6 { scene.triggerSpiral() }
            frames(15)
            precondition(active("snow.spiral").count <= 64 && active("snow.powder").isEmpty)
            frames(100)
            precondition(active("snow.spiral").isEmpty)
        }
        // Exercise the actual village attached to the scene, including live
        // changes while both the hero and airborne snow are disabled.
        precondition(active("village.sled").count == 1)
        config.winter.decorations.remove(.sled)
        scene.syncConfig()
        precondition(active("village.sled").isEmpty && !active("village.pine").isEmpty)
        if config.canShakeNow {
            scene.triggerShake()
            config.updateEnvironment { $0.isScreenSleeping = true }
            scene.syncConfig()
            precondition(active("snow.powder").isEmpty)
            precondition(ledge.parent?.action(forKey: "shake") == nil)
            config.updateEnvironment { $0.isScreenSleeping = false }
            scene.syncConfig()
        }
        config.winter.frostDepth = 0
        scene.syncConfig()
        precondition(rim.isHidden && hasSnow())
        config.winter.ledgeDepth = 0
        scene.syncConfig()
        let thin = ledge.path!.boundingBoxOfPath.height
        config.winter.ledgeDepth = 100
        scene.syncConfig()
        precondition(ledge.path!.boundingBoxOfPath.height > thin * 2)
        if config.canShakeNow {
            config.updateEnvironment {
                $0.isActiveWindowNearDock = true
                $0.occludedSceneX = dock.minX...dock.maxX
            }
            config.winter.activity = 0
            config.winter.visitRate = 0
            scene.handlePassivePointer(scenePoint: nil, inDockBand: false)
            precondition(!scene.tryInteraction())
            for hero in [Hero.cat, .shiba, .rabbit] {
                config.winter.hero = hero
                config.winter.companions = []
                scene.syncConfig()
                precondition(!scene.tryInteraction())
                for companion in Companion.allCases {
                    config.winter.companions = [companion]
                    scene.syncConfig()
                    let selection = config.winter
                    precondition(scene.tryInteraction() && !scene.canPauseCompletely)
                    frames(60)
                    let name = "visitor." + companion.rawValue
                    precondition(active(name).count == 1, "wrong cast: \(hero), \(companion)")
                    precondition(active("theater.hero").count == 1)
                    let startingPose = (active("theater.hero").first as? SKSpriteNode)?.texture
                    var ball = false
                    var responses = 0
                    for _ in 0..<34 {
                        frames(10)
                        if !active("theater.ball").isEmpty { ball = true }
                        if let node = active("theater.hero").first as? SKSpriteNode,
                           node.texture !== startingPose { responses += 1 }
                    }
                    precondition(responses > 0, "missing hero response: \(hero) + \(companion)")
                    if companion != .bird { precondition(ball, "missing ball: \(hero) + \(companion)") }
                    frames(100)
                    precondition(active(name).isEmpty && active("theater.ball").isEmpty)
                    precondition(config.winter == selection)
                }
            }
            config.winter.companions = [.snowman, .penguin]
            scene.syncConfig()
            for name in ["snowman", "penguin", "snowman"] {
                precondition(scene.tryInteraction())
                frames(15)
                precondition(active("visitor." + name).count == 1)
            }
            config.winter.hero = .off
            scene.syncConfig()
            precondition(active("theater.hero").isEmpty)
            config.winter.frostDepth = 30
            scene.syncConfig()
            let first = rim.path
            frames(25)
            precondition(first != rim.path)
            config.winter.ripple = false
            scene.syncConfig()
            let still = rim.path
            frames(25)
            precondition(still == rim.path)
        }
        print("Snow scene and independent interaction checks passed.")
    }
}
