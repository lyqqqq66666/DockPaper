import AppKit
import SpriteKit

final class DockOverlayScene: SKScene {
    private let config = AppConfig.shared
    private let heightmap = SnowHeightmap(binCount: 64)
    private var preview: DockTheaterController?
    private var previewCompanion: VisitorKind?
    private var lastPreview: VisitorKind?
    private var previewChoices = Set<Companion>()
    private var previewHero: Hero?
    private lazy var theater = DockTheaterController(capabilities: currentCapabilities(), initialCatX: 0)

    // Scene dimensions relative to narrow-band overlay window
    private var restingDockInScene: CGRect = .zero
    private var liveDockInScene: CGRect = .zero
    private var layoutTier: SideLayoutTier = .onLedge
    private var isMagnificationActive = false
    private var isPointerInDockBand = false
    private var passivePointerInScene: CGPoint?

    // Layers
    private let worldNode = SKNode()
    private var ledgePathWidth: CGFloat = 0
    private var ledgeThickness: CGFloat = 12.5
    private let snowLedgeNode = SKShapeNode()
    private let snowFrontLipNode = SKShapeNode()
    private let leftBankNode = SKShapeNode()
    private let rightBankNode = SKShapeNode()
    private let bottomFrostRimNode = SKShapeNode()
    private var groundSnow: GroundSnow?
    private var rimPhase: CGFloat = 0
    private var rimElapsed: TimeInterval = 0
    private var rippleEnabled: Bool {
        config.frostEnabled && config.winter.ripple && (groundSnow?.clearance ?? 0) > 0
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    private let village = WinterVillage()
    private var debugGroup: SKNode?

    // Production PNG texture slots
    private var catPeekTexture: SKTexture?
    private var catBlinkTexture: SKTexture?
    private var catWalkTextures: [SKTexture] = []
    private var catSleepTexture: SKTexture?
    private var loadedHero: Hero?
    private var responseTexture: SKTexture?
    private var yarnTexture: SKTexture?
    private var pawTexture: SKTexture?
    private var visitorTextures: [VisitorKind: SKTexture] = [:]

    // Sprite nodes + contact shadows
    private let catShadowNode = SKSpriteNode(texture: ProceduralTextures.contactShadow)
    private let catNode = SKSpriteNode()
    private let eggShadowNode = SKSpriteNode(texture: ProceduralTextures.contactShadow)
    private let eggNode = SKSpriteNode()
    // One atlas, shared GPU backing. Crop relative to the paw/foot baseline
    // so the crouching pose retains its shorter silhouette.
    private lazy var duelFrames: [SKTexture] = {
        guard let image = SpriteManifest.image(named: "snow-duel") else { return [] }
        let atlas = SKTexture(image: image)
        let rows: [(top: CGFloat, bottom: CGFloat)] = [(20, 289), (325, 594), (633, 922), (947, 1236)]
        return (0..<16).map { i in
            let row = rows[i / 4]
            let rect = CGRect(x: CGFloat(i % 4) / 4, y: 1 - row.bottom / 1254,
                              width: 0.25, height: (row.bottom - row.top) / 1254)
            return SKTexture(rect: rect, in: atlas)
        }
    }()
    private let projectileNode = SKSpriteNode(texture: ProceduralTextures.snowball)

    private var iconApprox: CGFloat = 50
    private var snowBaseY: CGFloat = 0

    // Snowfall particles (~6% twinkling 4-point star flakes)
    private struct Flake {
        let node: SKSpriteNode
        var vy: CGFloat
        var phase: CGFloat
        var freq: CGFloat
        var amp: CGFloat
        var baseAlpha: CGFloat
        var isStar: Bool
    }

    // Pooled dust particles (strictly capped at 64 reusable nodes)
    private struct ActiveDust {
        let node: SKSpriteNode
        var vx: CGFloat
        var vy: CGFloat
        var life: CGFloat
    }

    // Pooled fading paw prints (max 24, 10...14s fade)
    private struct PawPrint {
        let node: SKSpriteNode
        var age: TimeInterval
        let lifetime: TimeInterval
    }

    // Pooled floating sleep "z" glyphs (max 3)
    private struct ZzzParticle {
        let node: SKSpriteNode
        var age: TimeInterval
        let lifetime: TimeInterval
        var baseX: CGFloat
        var baseY: CGFloat
    }

    // A handful of short-lived glints, only on landing
    private struct FrostCrystal {
        let node: SKSpriteNode
        var age: TimeInterval
        let lifetime: TimeInterval
    }

    private let maxDustPoolSize = 64
    private let maxPawPoolSize = 24
    private let maxZzzPoolSize = 3
    private let maxFrostPoolSize = 4

    private var dustPool: [SKSpriteNode] = []
    private var activeDusts: [ActiveDust] = []
    private var pawPool: [SKSpriteNode] = []
    private var activePaws: [PawPrint] = []
    private var zzzPool: [SKSpriteNode] = []
    private var activeZzzs: [ZzzParticle] = []
    private var frostPool: [SKSpriteNode] = []
    private var activeFrosts: [FrostCrystal] = []
    private var flakes: [Flake] = []
    private var spareFlakes: [SKSpriteNode] = []

    // Real-time update tracking
    private(set) var lastUpdateTime: TimeInterval?

    // Live pointer interaction in scene coordinates
    private var pointerInScene: CGPoint?
    private var lastSweepPoint: CGPoint?
    private var pointerVx: CGFloat = 0
    private var windImpulse: CGFloat = 0
    private var dustTravel: CGFloat = 0
    private var spiralNodes: [SKSpriteNode] = []
    private var spiralCenter = CGPoint.zero
    private var spiralAge: TimeInterval = 0
    private var isSpiraling: Bool { !spiralNodes.isEmpty }

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        lastUpdateTime = nil

        clearSpiral()
        worldNode.removeAllChildren()
        debugGroup = nil
        worldNode.removeAction(forKey: "shake")
        worldNode.position = .zero
        if worldNode.parent == nil {
            addChild(worldNode)
        }

        preloadSpriteTextures()
        theater.updateCapabilities(currentCapabilities())

        // The path itself leaves a gap for magnified icons.
        snowLedgeNode.name = "snow.ledge"
        snowLedgeNode.fillColor = NSColor(white: 1, alpha: 0.94)
        snowLedgeNode.fillTexture = ProceduralTextures.driftShading
        snowLedgeNode.strokeColor = .clear
        snowLedgeNode.lineWidth = 0
        snowLedgeNode.zPosition = 20
        worldNode.addChild(snowLedgeNode)

        // Keep the translucent lip above the paws, using the same gap as the ledge.
        snowFrontLipNode.fillColor = NSColor(calibratedRed: 0.97, green: 0.99, blue: 1.0, alpha: 0.80)
        snowFrontLipNode.strokeColor = .clear
        snowFrontLipNode.lineWidth = 0
        snowFrontLipNode.zPosition = 27
        worldNode.addChild(snowFrontLipNode)

        // Minimalist side-gap ground snow banks (only .full / .compact)
        for bank in [leftBankNode, rightBankNode] {
            bank.fillColor = NSColor(calibratedRed: 0.95, green: 0.98, blue: 1.0, alpha: 0.72)
            bank.fillTexture = ProceduralTextures.driftShading
            bank.strokeColor = .clear
            bank.lineWidth = 0
            bank.zPosition = 8
            bank.isHidden = true
            worldNode.addChild(bank)
        }

        // Wind-shaped frost, constrained to the strip below the glass.
        bottomFrostRimNode.name = "snow.rim"
        bottomFrostRimNode.fillColor = NSColor(white: 1, alpha: 0.86)
        bottomFrostRimNode.fillTexture = ProceduralTextures.driftShading
        bottomFrostRimNode.lineWidth = 0
        bottomFrostRimNode.strokeColor = .clear
        bottomFrostRimNode.zPosition = 4
        worldNode.addChild(bottomFrostRimNode)

        worldNode.addChild(village.root)
        configureSpriteSlots()

        dustPool.removeAll()
        activeDusts.removeAll()
        pawPool.removeAll()
        activePaws.removeAll()
        zzzPool.removeAll()
        activeZzzs.removeAll()
        frostPool.removeAll()
        activeFrosts.removeAll()
        flakes.removeAll()
        spareFlakes.removeAll()

        rebuildGeometry()
    }

    // MARK: - Required Public Interface

    private var needsInteractionRate: Bool {
        preview != nil || isPointerInDockBand || !activeDusts.isEmpty || isSpiraling || heightmap.hasActiveMelt ||
            (!catNode.isHidden && theater.catState != .peekIdle && theater.catState != .sleep) ||
            theater.activeEgg != .none || worldNode.action(forKey: "shake") != nil
    }

    var needsSnowRate: Bool {
        preferredFrameRate > 10
    }

    var preferredFrameRate: Int {
        if needsInteractionRate { return config.lowPowerMode ? 30 : 60 }
        if !flakes.isEmpty || !activeFrosts.isEmpty || !activeZzzs.isEmpty || heightmap.isRecovering {
            return config.lowPowerMode ? 15 : 30
        }
        return 10
    }

    var canPauseCompletely: Bool {
        guard config.isEffectivelyActive else { return true }
        let hasGlow = !village.root.isHidden && village.animating
        let awaitingVisit = config.visitorsEnabled && !theater.capabilities.availableVisitors().isEmpty
        return !rippleEnabled && catNode.isHidden && !awaitingVisit && !hasGlow && activePaws.isEmpty && !needsSnowRate
    }

    func updateLayout(
        restingDockInScene: CGRect,
        liveDockInScene: CGRect,
        layoutTier: SideLayoutTier,
        isMagnificationActive: Bool,
        isPointerInDockBand: Bool
    ) {
        // Entering/leaving a stationary Dock changes avoidance, not its geometry.
        self.isMagnificationActive = isMagnificationActive
        self.isPointerInDockBand = isPointerInDockBand
        guard self.restingDockInScene != restingDockInScene ||
                self.liveDockInScene != liveDockInScene || self.layoutTier != layoutTier else { return }
        self.restingDockInScene = restingDockInScene
        self.liveDockInScene = liveDockInScene
        self.layoutTier = layoutTier
        rebuildGeometry()
    }

    func syncConfig() {
        let active = config.isEffectivelyActive
        worldNode.isHidden = !active

        if !active {
            stopPreview()
            lastUpdateTime = nil
            clearAllDust()
            clearSpiral()
            worldNode.removeAction(forKey: "shake")
            worldNode.position = .zero
            adjustFlakeCount(active: false)
            return
        }

        // Airborne flakes, snow deposited on the glass and the floor are
        // independent layers. Disabling snowfall does not erase a swipe.
        let thickness = CGFloat(3 + min(100, max(0, config.winter.ledgeDepth)) * 0.2)
        if thickness != ledgeThickness {
            ledgeThickness = thickness
            ledgePathWidth = 0
            rebuildSnowLedgePath()
        }
        if restingDockInScene.width > 40 {
            rebuildSideBanksAndRim(rest: restingDockInScene)
        }
        if !config.winter.twinkle { clearFrost() }

        renderVillage(dt: 0, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        syncActors()

        let showBanks = config.frostEnabled
        // Slide the existing banks out with the glass, without rebuilding the
        // paths or abruptly hiding them as the first icon grows.
        leftBankNode.isHidden = !showBanks || restingDockInScene.minX < 56
        rightBankNode.isHidden = !showBanks || size.width - restingDockInScene.maxX < 56
        leftBankNode.position.x = min(0, liveDockInScene.minX - restingDockInScene.minX)
        rightBankNode.position.x = max(0, liveDockInScene.maxX - restingDockInScene.maxX)
        bottomFrostRimNode.isHidden = !config.frostEnabled
        if !config.frostEnabled { clearFrost() }

        if config.showDebugFrame {
            rebuildDebugOverlay()
        } else if let group = debugGroup {
            group.removeFromParent()
            debugGroup = nil
        }

        adjustFlakeCount(active: true)
    }

    /// Always-on passive safety pointer feed (decoupled from interactEnabled).
    func handlePassivePointer(scenePoint: CGPoint?, inDockBand: Bool) {
        passivePointerInScene = inDockBand ? scenePoint : nil
        // The snapshot's broad tracking band includes the air and the crest.
        // Only icons need a hole cut in snow or an avoidance path for a pet.
        isPointerInDockBand = passivePointerInScene.map {
            SnowPointerZone.at($0, resting: restingDockInScene, live: liveDockInScene) == .icon
        } ?? false
        if !inDockBand { isMagnificationActive = false }
    }

    private var interactionStrength: CGFloat {
        CGFloat(min(100, max(0, config.winter.strength)) / 100)
    }

    func handlePointerMoved(scenePoint: CGPoint?, velocityX: CGFloat) {
        guard let pt = scenePoint, config.isEffectivelyActive, config.interactEnabled else {
            resetPointerState()
            return
        }
        pointerInScene = pt
        pointerVx = max(-1600, min(1600, velocityX))
        windImpulse = 1
        let live = liveDockInScene
        guard config.winter.sweep, !isSpiraling, worldNode.action(forKey: "shake") == nil,
              SnowPointerZone.at(pt, resting: restingDockInScene, live: live) == .crest else {
            lastSweepPoint = nil
            dustTravel = 0
            return
        }
        // Start fresh on entry so moving from an icon to the crest does not
        // carve the whole path between the two points.
        defer { lastSweepPoint = pt }
        guard let prev = lastSweepPoint, abs(velocityX) > 24,
              abs(pt.x - prev.x) > abs(pt.y - prev.y) else { return }
        let localX = pt.x - live.minX
        let speed = min(1, abs(pointerVx) / 1150)
        let removed = heightmap.sweep(
            fromX: prev.x - live.minX, toX: localX, width: live.width,
            velocityX: velocityX * (0.55 + interactionStrength * 0.75)
        )
        dustTravel += abs(prev.x - pt.x)
        guard removed > 0, dustTravel >= 7,
              heightmap.meltFactor(atLocalX: localX, width: live.width) < 0.75 else { return }
        dustTravel = 0
        let crest = heightmap.surfaceHeight(atLocalX: localX, width: live.width,
                                            maxThickness: ledgeThickness, includeMelt: true)
        // Powder trails the cursor and falls back under gravity.
        let sign: CGFloat = velocityX > 0 ? -1 : 1
        spawnDustBurst(at: CGPoint(x: pt.x, y: snowBaseY + max(3, crest)),
                       count: 2 + Int(6 * speed), biasVx: sign * (1 + speed * 4), lift: 0.5 + speed)
    }

    func resetPointerState() {
        pointerInScene = nil
        lastSweepPoint = nil
        pointerVx = 0
        windImpulse = 0
        dustTravel = 0
    }

    /// A short-lived pair of expanding arms. Particles share the fixed dust
    /// pool and use the same visibility check as ordinary snow near labels.
    func triggerSpiral(at center: CGPoint? = nil) {
        guard config.canSpiralNow, liveDockInScene.width > 40 else { return }
        clearSpiral()
        clearAllDust()
        worldNode.removeAction(forKey: "shake")
        worldNode.position = .zero
        resetPointerState()
        let x = center?.x ?? liveDockInScene.midX
        let y = center?.y ?? (snowBaseY + 55)
        spiralCenter = CGPoint(x: max(48, min(size.width - 48, x)),
                               y: max(snowBaseY + 43, min(size.height - 54, y)))
        spiralAge = 0
        for _ in 0..<(24 + Int(28 * interactionStrength)) {
            guard let node = acquireNode(from: &dustPool, maxSize: maxDustPoolSize,
                                         texture: ProceduralTextures.softFlake, z: 32) else { break }
            node.name = "snow.spiral"
            let radius = CGFloat.random(in: 3...7)
            node.size = CGSize(width: radius, height: radius)
            node.setScale(1)
            node.alpha = 0
            spiralNodes.append(node)
        }
    }

    private func clearSpiral() {
        for node in spiralNodes {
            node.isHidden = true
            node.name = nil
        }
        spiralNodes.removeAll(keepingCapacity: true)
    }

    private func updateSpiral(dt: TimeInterval) {
        spiralAge += dt
        guard spiralAge < 1.55 else { clearSpiral(); return }
        let t = CGFloat(spiralAge / 1.55)
        let release = max(0, (t - 0.68) / 0.32)
        let spin = min(1, t / 0.88)
        let phase = (2 * spin - spin * spin) * 3.5 * .pi
        let scale = (0.72 + 0.44 * interactionStrength) * min(1, 0.28 + t * 3)
        for (i, node) in spiralNodes.enumerated() {
            let fraction = CGFloat(i / 2) * 2 / CGFloat(spiralNodes.count)
            let angle = phase + fraction * 6 + (i.isMultiple(of: 2) ? 0 : .pi)
            let radius = (5 + 33 * fraction + release * 18) * scale
            let x = spiralCenter.x + cos(angle) * radius + release * CGFloat(config.windLevel) * 0.14
            let y = spiralCenter.y + sin(angle) * radius * 0.75 + 14 * t - release * release * 42
            node.position = CGPoint(x: x, y: y)
            node.alpha = y < snowBaseY + 4 ? 0 :
                min(1, t * 8) * (1 - release) * pointerVisibility(x: x, halfWidth: 4)
        }
    }

    func triggerShake() {
        guard config.canShakeNow else { return }
        resetPointerState()
        clearSpiral()
        clearAllDust()

        heightmap.shakeOff()
        theater.notifyShake()
        rebuildSnowLedgePath()

        // Absolute damped oscillation from exact .zero so repeated shakes NEVER drift
        worldNode.removeAction(forKey: "shake")
        worldNode.position = .zero
        let shake = SKAction.sequence([
            .move(to: CGPoint(x: -3.5, y: 0), duration: 0.045),
            .move(to: CGPoint(x: 3.0, y: 0), duration: 0.055),
            .move(to: CGPoint(x: -2.0, y: 0), duration: 0.055),
            .move(to: CGPoint(x: 1.1, y: 0), duration: 0.055),
            .move(to: CGPoint(x: -0.4, y: 0), duration: 0.055),
            .move(to: .zero, duration: 0.055)
        ])
        worldNode.run(shake, withKey: "shake")

        let topY = snowBaseY
        for i in 0..<6 {
            let frac = (CGFloat(i) + 0.5) / 6.0
            let x = liveDockInScene.minX + frac * liveDockInScene.width
            spawnDustBurst(
                at: CGPoint(x: x, y: topY + 6),
                count: 5,
                biasVx: i.isMultiple(of: 2) ? -1.8 : 1.8
            )
        }
        if let tip = village.pineTip {
            spawnDustBurst(at: tip, count: 10, biasVx: 1.2)
        }
    }

    // MARK: - Sprite Loading & Layout

    private func preloadSpriteTextures() {
        reloadHero()
        visitorTextures[.snowman] = loadTexture(named: SpriteManifest.snowman)
        yarnTexture = loadTexture(named: SpriteManifest.yarn)
        pawTexture = loadTexture(named: SpriteManifest.paw) ?? ProceduralTextures.pawPrint
        visitorTextures[.bird] = loadTexture(named: SpriteManifest.visitorBird)
        visitorTextures[.penguin] = loadTexture(named: SpriteManifest.visitorPenguin)
        visitorTextures[.sprite] = loadTexture(named: SpriteManifest.visitorSprite)
    }

    private func reloadHero() {
        let hero = config.winter.hero
        guard loadedHero != hero else { return }
        loadedHero = hero
        func texture(_ pose: String) -> SKTexture? {
            PetArtwork.image(hero, pose: pose).map { SKTexture(image: $0) }
        }
        catPeekTexture = texture("peek")
        catBlinkTexture = texture("blink")
        catSleepTexture = texture("sleep")
        catWalkTextures = (1...4).compactMap { texture("walk" + String($0)) }
        responseTexture = texture("wave")
        catNode.texture = catPeekTexture
        catNode.zRotation = 0
        for paw in activePaws { paw.node.isHidden = true }
        for glyph in activeZzzs { glyph.node.isHidden = true }
        activePaws.removeAll(keepingCapacity: true)
        activeZzzs.removeAll(keepingCapacity: true)
        projectileNode.isHidden = true
        theater.changeHero()
    }

    private func currentCapabilities() -> TheaterAssetCapabilities {
        let guests = config.winter.companions
        return TheaterAssetCapabilities(
            hasPeek: catPeekTexture != nil,
            hasBlink: catBlinkTexture != nil,
            hasWalk: catWalkTextures.count >= 2,
            hasSleep: catSleepTexture != nil,
            hasSnowman: guests.contains(.snowman) && visitorTextures[.snowman] != nil,
            hasBird: guests.contains(.bird) && visitorTextures[.bird] != nil,
            hasPenguin: guests.contains(.penguin) && visitorTextures[.penguin] != nil,
            hasSprite: guests.contains(.sprite) && visitorTextures[.sprite] != nil
        )
    }

    // Preview uses a separate cast and clock, never writing temporary choices to preferences.
    @discardableResult
    func tryInteraction() -> Bool {
        let settings = config.winter
        guard config.canShakeNow, restingDockInScene.width > 40, settings.hero != .off else { return false }
        reloadHero()
        let caps = currentCapabilities()
        let choices = Companion.allCases.compactMap { VisitorKind(rawValue: $0.rawValue) }
            .filter { caps.availableVisitors().contains($0) }
        guard caps.hasPeek, !choices.isEmpty else { return false }
        let sameCast = previewHero == settings.hero && previewChoices == settings.companions
        let next = sameCast ? lastPreview.flatMap { choices.firstIndex(of: $0) }.map { $0 + 1 } ?? 0 : 0
        let kind = choices[next % choices.count]
        previewHero = settings.hero
        previewChoices = settings.companions
        lastPreview = kind
        previewCompanion = kind
        clearSpiral()
        clearAllDust()
        worldNode.removeAction(forKey: "shake")
        worldNode.position = .zero
        let unit = min(iconApprox, restingDockInScene.width / 6)
        let offset: CGFloat = kind == .sprite ? 1.8 : (kind == .penguin ? 1.2 : 0.95)
        preview = DockTheaterController(capabilities: caps, initialCatX: restingDockInScene.midX - unit * offset)
        catNode.isHidden = false
        catShadowNode.isHidden = false
        return true
    }

    func stopPreview() {
        guard preview != nil else { return }
        preview = nil
        previewCompanion = nil
        theater.finishPreview()
        syncActors()
    }

    private func syncActors() {
        if preview != nil {
            if previewHero == config.winter.hero && previewChoices == config.winter.companions { return }
            stopPreview()
            return
        }
        reloadHero()
        theater.updateCapabilities(currentCapabilities())
        catNode.isHidden = catPeekTexture == nil
        catShadowNode.isHidden = catNode.isHidden
        let showsGuest: Bool
        switch theater.activeEgg {
        case .visitor: showsGuest = config.visitorsEnabled
        case .none: showsGuest = false
        case .rollingSnowball, .rollingYarn: showsGuest = !catNode.isHidden
        }
        if !showsGuest {
            eggNode.isHidden = true
            eggShadowNode.isHidden = true
            projectileNode.isHidden = true
        }
    }

    private func loadTexture(named name: String) -> SKTexture? {
        guard let image = SpriteManifest.image(named: name) else { return nil }
        return SKTexture(image: image)
    }

    private func configureSpriteSlots() {
        for shadow in [catShadowNode, eggShadowNode] {
            shadow.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            shadow.zPosition = 23
            shadow.alpha = 0.65
            shadow.isHidden = true
            worldNode.addChild(shadow)
        }

        // Resting paws land at row 174 of 192. Walking and sleep use a lower baseline.
        catNode.anchorPoint = CGPoint(x: 0.5, y: 0.09)
        catNode.name = "theater.hero"
        catNode.zPosition = 25
        catNode.texture = catPeekTexture
        catNode.isHidden = true
        worldNode.addChild(catNode)

        eggNode.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        eggNode.zPosition = 25
        eggNode.isHidden = true
        worldNode.addChild(eggNode)

        projectileNode.name = "theater.ball"
        projectileNode.size = CGSize(width: 11, height: 11)
        projectileNode.zPosition = 26
        projectileNode.isHidden = true
        worldNode.addChild(projectileNode)
    }

    private func applyAspectSize(to node: SKSpriteNode, texture: SKTexture?, targetHeight: CGFloat) {
        guard let texture else { return }
        let texSize = texture.size()
        guard texSize.height > 0 else {
            node.size = CGSize(width: targetHeight, height: targetHeight)
            return
        }
        let ratio = texSize.width / texSize.height
        node.size = CGSize(width: targetHeight * ratio, height: targetHeight)
    }

    private func renderVillage(dt: TimeInterval, reduceMotion: Bool) {
        village.render(dt: dt, rest: restingDockInScene, live: liveDockInScene,
                       width: size.width, ground: groundSnow, config: config,
                       reduceMotion: reduceMotion,
                       ledgeY: { self.groundedLedgeY(atSceneX: $0, sinkPts: 1.5) },
                       visibility: pointerVisibility)
    }

    private func rebuildGeometry() {
        let rest = restingDockInScene
        guard rest.width > 40 else { return }

        // Anchor snow ledge VERTICALLY to resting unmagnified glass rim; stretch HORIZONTALLY to live width
        iconApprox = max(40, min(58, rest.height - 14))
        snowBaseY = rest.maxY - 2.0
        // The fallback includes outer padding on both sides of a crowded Dock.
        // Let actual empty space progressively replace this extra allowance.
        let sideGap = min(config.env.leftGap, config.env.rightGap)
        heightmap.estimatedShoulderPadding = !config.isUsingAccessibility && layoutTier == .onLedge
            ? min(26, max(0, 34 - sideGap)) : 0

        rebuildSnowLedgePath()
        syncConfig()
    }

    private func rebuildSideBanksAndRim(rest: CGRect) {
        // Calibration is a visual correction, never extra clearance for snow.
        let widthMargin = max(0, -CGFloat(config.manualWidthOffset) / 2)
        var safeBounds = rest.insetBy(dx: -widthMargin, dy: 0)
        safeBounds.origin.y -= max(0, CGFloat(config.manualYOffset))
        if config.env.isDockUncertain {
            safeBounds.origin.y = 0
        }
        let ground = GroundSnow(
            width: size.width, dock: safeBounds, precise: config.isUsingAccessibility,
            leftGap: config.env.leftGap, rightGap: config.env.rightGap,
            depth: CGFloat(config.winter.frostDepth)
        )
        guard ground != groundSnow else { return }
        groundSnow = ground
        clearFrost()
        bottomFrostRimNode.path = ground.path(from: 0, to: ground.width)
        leftBankNode.path = ground.path(from: max(0, ground.left - ground.bankSpan), to: ground.left, bank: true)
        rightBankNode.path = ground.path(from: ground.right, to: min(ground.width, ground.right + ground.bankSpan), bank: true)
    }

    private func rebuildSnowLedgePath() {
        let live = liveDockInScene.width > 40 ? liveDockInScene : restingDockInScene
        guard live.width > 40 else { return }

        snowLedgeNode.position = CGPoint(x: live.minX, y: snowBaseY)
        snowFrontLipNode.position = CGPoint(x: live.minX, y: snowBaseY)
        guard heightmap.isDirty || live.width != ledgePathWidth else { return }

        ledgePathWidth = live.width
        let path = heightmap.buildPath(width: live.width, baseY: 0, maxThickness: ledgeThickness)
        snowLedgeNode.path = path
        snowFrontLipNode.path = heightmap.buildFrontLipPath(width: live.width, baseY: 0, maxThickness: ledgeThickness, lipHeight: 2.5)
    }

    private func rebuildDebugOverlay() {
        let group: SKNode
        if let existing = debugGroup {
            existing.removeAllChildren()
            group = existing
        } else {
            let created = SKNode()
            created.zPosition = 40
            worldNode.addChild(created)
            debugGroup = created
            group = created
        }

        let rest = restingDockInScene
        let live = liveDockInScene.width > 40 ? liveDockInScene : rest
        guard rest.width > 0 else { return }

        let dockBorder = SKShapeNode(rect: rest, cornerRadius: 16)
        dockBorder.fillColor = .clear
        dockBorder.strokeColor = NSColor(calibratedRed: 0.42, green: 0.85, blue: 1.0, alpha: 0.72)
        dockBorder.lineWidth = 1.2
        group.addChild(dockBorder)

        if abs(live.width - rest.width) > 2 {
            let liveBorder = SKShapeNode(rect: live, cornerRadius: 16)
            liveBorder.fillColor = .clear
            liveBorder.strokeColor = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.36, alpha: 0.75)
            liveBorder.lineWidth = 1.0
            group.addChild(liveBorder)
        }

        let tierLabel = SKLabelNode(text: "档位: \(layoutTier.rawValue)")
        tierLabel.fontName = "PingFangSC-Medium"
        tierLabel.fontSize = 10
        tierLabel.fontColor = NSColor(white: 1.0, alpha: 0.92)
        tierLabel.position = CGPoint(x: rest.midX, y: snowBaseY + 22)
        group.addChild(tierLabel)
    }

    // MARK: - Grounding & Melt Helper

    private func smoothstep(_ edge0: CGFloat, _ edge1: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = max(0, min(1, (x - edge0) / max(0.001, edge1 - edge0)))
        return t * t * (3.0 - 2.0 * t)
    }

    private func groundedLedgeY(atSceneX sceneX: CGFloat, sinkPts: CGFloat) -> CGFloat {
        let live = liveDockInScene.width > 40 ? liveDockInScene : restingDockInScene
        let localX = sceneX - live.minX
        let crest = heightmap.surfaceHeight(atLocalX: localX, width: live.width, maxThickness: ledgeThickness, includeMelt: false)
        return snowBaseY + crest - sinkPts
    }

    // MARK: - Snowfall & Safe-Area Spawning

    private func adjustFlakeCount(active: Bool) {
        let level = active && config.snowEnabled ? max(0, min(100, config.snowLevel)) : 0
        let target = Int(level / 100 * 72)
        // Retain at most the high-water mark (72 nodes), detached when unused.
        while flakes.count > target {
            let node = flakes.removeLast().node
            node.removeFromParent()
            spareFlakes.append(node)
        }
        while flakes.count < target {
            flakes.append(makeFlake())
        }
        for flake in flakes { flake.node.setScale(CGFloat(config.winter.flakeSize / 100)) }
    }

    private func safeSpawnX() -> CGFloat {
        let dock = restingDockInScene
        guard dock.width > 40 else {
            return CGFloat.random(in: 0...max(100, size.width))
        }
        if config.env.isDockUncertain {
            return CGFloat.random(in: dock.minX...dock.maxX)
        }
        return CGFloat.random(in: 0...max(100, size.width))
    }

    private func makeFlake() -> Flake {
        let depth = CGFloat.random(in: 0.0...1.0)
        let isStar = CGFloat.random(in: 0.0...1.0) < 0.06
        let isFar = !isStar && depth < 0.5
        let texture = isStar ? ProceduralTextures.starFlake : (isFar ? ProceduralTextures.farFlake : ProceduralTextures.softFlake)
        let node = spareFlakes.popLast() ?? SKSpriteNode()
        node.texture = texture

        // A common z per texture lets SpriteKit batch distant and near flakes.
        let sz: CGFloat
        let vy: CGFloat
        let alpha: CGFloat
        if isStar {
            sz = 7.0
            vy = 18.0
            alpha = 0.65
            node.zPosition = 28
        } else if isFar {
            let t = depth / 0.5
            sz = 3.0 + t * 2.0
            vy = 14.0 + t * 8.0
            alpha = 0.22 + t * 0.22
            node.zPosition = 22.5
        } else {
            let t = (depth - 0.5) / 0.5
            sz = 5.0 + t * 3.5
            vy = 26.0 + t * 16.0
            alpha = 0.42 + t * 0.40
            node.zPosition = 26.5
        }

        node.size = CGSize(width: sz, height: sz)
        node.alpha = alpha

        let spawnX = safeSpawnX()
        let topLimit = max(snowBaseY + 10, size.height)
        let margin = 7 + max(0, -CGFloat(config.manualWidthOffset) / 2)
        let inDockBand = spawnX >= restingDockInScene.minX - margin && spawnX <= restingDockInScene.maxX + margin
        let minY = (inDockBand || !config.isUsingAccessibility) ? (snowBaseY + 4) : 6
        let spawnY = CGFloat.random(in: min(minY, topLimit)...topLimit)
        node.position = CGPoint(x: spawnX, y: spawnY)
        worldNode.addChild(node)

        return Flake(
            node: node,
            vy: vy,
            phase: .random(in: 0...(2 * .pi)),
            freq: .random(in: 1.0...2.0),
            amp: isFar ? .random(in: 8...14) : .random(in: 12...20),
            baseAlpha: alpha,
            isStar: isStar
        )
    }

    // MARK: - Pools (Dust, Paw Prints, zZz, Frost Crystals)

    private func acquireNode(from pool: inout [SKSpriteNode], maxSize: Int, texture: SKTexture, z: CGFloat) -> SKSpriteNode? {
        if let reusable = pool.first(where: { $0.isHidden }) {
            reusable.isHidden = false
            return reusable
        }
        if pool.count < maxSize {
            let node = SKSpriteNode(texture: texture)
            node.zPosition = z
            worldNode.addChild(node)
            pool.append(node)
            return node
        }
        return nil
    }

    private func clearAllDust() {
        for dust in activeDusts { dust.node.isHidden = true }
        activeDusts.removeAll(keepingCapacity: true)
    }

    private func spawnDustBurst(at point: CGPoint, count: Int, biasVx: CGFloat, lift: CGFloat = 1) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !isSpiraling else { return }
        let power = 0.45 + 0.9 * interactionStrength
        for _ in 0..<max(1, Int(CGFloat(count) * power)) {
            guard let node = acquireNode(from: &dustPool, maxSize: maxDustPoolSize, texture: ProceduralTextures.softFlake, z: 32) else { return }
            node.name = "snow.powder"
            let sz = CGFloat.random(in: 3.0...6.5)
            node.size = CGSize(width: sz, height: sz)
            node.alpha = 0.9
            node.setScale(1.0)
            node.position = point
            activeDusts.append(ActiveDust(
                node: node,
                vx: .random(in: -40...40) + biasVx * 26 * power,
                vy: .random(in: 35...100) * lift * sqrt(power),
                life: .random(in: 0.55...0.95)
            ))
        }
    }

    private func spawnPaw(atX x: CGFloat) {
        guard config.catEnabled, let tex = pawTexture else { return }
        guard let node = acquireNode(from: &pawPool, maxSize: maxPawPoolSize, texture: tex, z: 22) else { return }
        node.size = CGSize(width: 11, height: 9)
        node.position = CGPoint(x: x, y: groundedLedgeY(atSceneX: x, sinkPts: 0.5))
        node.alpha = 0.72
        activePaws.append(PawPrint(node: node, age: 0, lifetime: Double.random(in: 10.0...14.0)))
    }

    private func spawnZzz(atX x: CGFloat, y: CGFloat) {
        guard config.catEnabled else { return }
        guard let node = acquireNode(from: &zzzPool, maxSize: maxZzzPoolSize, texture: ProceduralTextures.zzzGlyph, z: 30) else { return }
        node.size = CGSize(width: 11, height: 11)
        node.position = CGPoint(x: x, y: y)
        node.alpha = 0.0
        activeZzzs.append(ZzzParticle(node: node, age: 0, lifetime: 1.9, baseX: x, baseY: y))
    }

    private func clearFrost() {
        for glint in activeFrosts { glint.node.isHidden = true }
        activeFrosts.removeAll(keepingCapacity: true)
    }

    private func spawnFrostCrystal(atX x: CGFloat, onRim: Bool) {
        guard config.frostEnabled, config.winter.twinkle, let ground = groundSnow,
              x >= 3, x < ground.width - 3,
              !onRim || ground.clearance >= 2,
              let node = acquireNode(from: &frostPool, maxSize: maxFrostPoolSize,
                                     texture: ProceduralTextures.starFlake, z: 10) else { return }
        if onRim {
            node.size = CGSize(width: 9, height: ground.clearance)
            node.position = CGPoint(x: x, y: ground.clearance / 2)
        } else {
            let size = CGFloat.random(in: 3.5...5.5)
            node.size = CGSize(width: size, height: size)
            let bank = x < ground.left ? leftBankNode : rightBankNode
            let bankHeight = bank.isHidden ? 0 : ground.bankHeight(at: x - bank.position.x)
            node.position = CGPoint(x: x, y: max(ground.rimHeight(at: x), bankHeight))
        }
        node.alpha = 0
        activeFrosts.append(FrostCrystal(node: node, age: 0, lifetime: Double.random(in: 1.0...1.5)))
    }

    // MARK: - Real-Time Update Loop (Substepped, Frame-Rate Independent)

    override func update(_ currentTime: TimeInterval) {
        guard config.isEffectivelyActive else {
            lastUpdateTime = nil
            return
        }

        guard let last = lastUpdateTime else {
            lastUpdateTime = currentTime
            return
        }
        lastUpdateTime = currentTime

        let rawDt = currentTime - last
        let totalDt = min(max(0, rawDt), 0.1)
        guard totalDt > 0 else { return }

        // Slow effects use elapsed time directly. Substep fast movement only,
        // without doing a second full update for tiny display timestamp jitter.
        let maxStep = 1.0 / 30.0
        let steps = totalDt > maxStep + 0.002 && needsInteractionRate
            ? Int(ceil(totalDt / maxStep)) : 1
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for _ in 0..<steps {
            stepSimulation(dt: totalDt / Double(steps), reduceMotion: reduceMotion)
        }
        // Combine all sweeps, melt and accumulation into a single path update.
        if heightmap.isDirty { rebuildSnowLedgePath() }
    }

    private func stepSimulation(dt: TimeInterval, reduceMotion: Bool) {
        let fdt = CGFloat(dt)
        let windBase = CGFloat(config.windLevel / 100.0) * 34.0
        let live = liveDockInScene.width > 40 ? liveDockInScene : restingDockInScene
        let hasDock = live.width > 40

        // 1. Update visual-only local melt envelope (NEVER mutates underlying accumulated snow)
        // Safety avoidance stays active even when Reduce Motion is enabled.
        let localPointerX: CGFloat? = passivePointerInScene.map { $0.x - live.minX }
        let meltDt: TimeInterval = reduceMotion ? 1.0 : dt
        heightmap.updateMelt(
            dt: meltDt,
            pointerLocalX: localPointerX,
            width: live.width,
            radiusCore: max(108, iconApprox * 2.45),
            radiusOuter: max(148, iconApprox * 3.35),
            active: isPointerInDockBand && isMagnificationActive
        )
        heightmap.settle(dt: dt)
        if reduceMotion {
            if isSpiraling { clearSpiral() }
            if !activeDusts.isEmpty { clearAllDust() }
            if worldNode.action(forKey: "shake") != nil {
                worldNode.removeAction(forKey: "shake")
                worldNode.position = .zero
            }
        } else if isSpiraling {
            updateSpiral(dt: dt)
        }

        // Refresh only this shallow strip at 8 Hz (5 Hz in power saving mode).
        if rippleEnabled, let ground = groundSnow {
            rimElapsed += dt
            if rimElapsed >= (config.lowPowerMode ? 0.2 : 0.125) {
                rimPhase = (rimPhase + rimElapsed * 0.86).truncatingRemainder(dividingBy: 2 * .pi)
                rimElapsed = 0
                bottomFrostRimNode.path = ground.path(from: 0, to: ground.width, phase: rimPhase)
            }
        }
        renderVillage(dt: dt, reduceMotion: reduceMotion)
        // 3. Idle theater state machine (grounded on live snow crest + contact shadow + melt avoidance)
        if hasDock {
            let settings = config.winter
            let rest = restingDockInScene
            let scale = min(1.25, max(0.75, settings.heroSize / 100))
            let padding = layoutTier == .onLedge ? iconApprox * 2.75 : iconApprox * 0.95
            let halfTrack = max(0, rest.width / 2 - padding)
            let pointer = isPointerInDockBand ? passivePointerInScene : pointerInScene
            let ctx = TheaterContext(
                trackMinX: rest.midX - halfTrack,
                trackMaxX: rest.midX + halfTrack,
                snowmanX: rest.midX - iconApprox * 2.1,
                iconApprox: iconApprox,
                catEnabled: catPeekTexture != nil,
                visitorsEnabled: config.visitorsEnabled,
                isActiveWindowNearDock: config.env.isActiveWindowNearDock,
                isPointerInDockBand: isPointerInDockBand,
                isMagnificationActive: isMagnificationActive,
                pointerSceneX: pointer?.x,
                reduceMotion: reduceMotion,
                occludedSceneX: config.env.occludedSceneX,
                activity: settings.activity,
                visitRate: settings.visitRate,
                respond: config.interactEnabled && settings.respond &&
                    abs((pointer?.y ?? .infinity) - snowBaseY) < iconApprox * 1.8,
                busy: isSpiraling || !activeDusts.isEmpty || worldNode.action(forKey: "shake") != nil,
                heroScale: scale,
                birdPerch: village.birdPerch, spritePerch: village.spritePerch,
                hasDuelArt: settings.hero == .cat && duelFrames.count == 16,
                interruptDuel: isSpiraling || worldNode.action(forKey: "shake") != nil
            )
            if let preview, let kind = previewCompanion {
                // Explicit playback may use the center even when a window touches the Dock.
                // Keep icon avoidance, reduced motion and gesture interruption active.
                let unit = min(iconApprox, rest.width / 6)
                var demo = ctx
                demo.trackMinX = rest.midX - unit * 2.3
                demo.trackMaxX = rest.midX + unit * 2.3
                demo.iconApprox = unit
                demo.catEnabled = true
                demo.visitorsEnabled = true
                demo.isActiveWindowNearDock = false
                demo.occludedSceneX = nil
                demo.activity = 50
                demo.visitRate = 60
                demo.busy = false

                demo.birdPerch = nil
                demo.spritePerch = nil
                demo.snowmanX = rest.midX + unit
                demo.manualPlay = true
                if preview.activeEgg == .none {
                    preview.triggerEasterEgg(.visitor(kind), context: demo)
                }
                let frame = preview.step(dt: dt, context: demo)
                if frame.eggVisible && !demo.reduceMotion && !demo.interruptDuel {
                    applyTheaterOutput(frame, live: live)
                } else {
                    stopPreview()
                }
            }
            if preview == nil {
                let out = theater.step(dt: dt, context: ctx)
                applyTheaterOutput(out, live: live)
            }
        }

        // 4. Falling snow with safe-area clipping & ~6% twinkling star flakes
        let sideMargin = 7 + max(0, -CGFloat(config.manualWidthOffset) / 2)
        let safeLeft = min(restingDockInScene.minX, live.minX) - sideMargin
        let safeRight = max(restingDockInScene.maxX, live.maxX) + sideMargin
        if config.snowEnabled {
            let measuredDock = config.isUsingAccessibility
            let swirlVx = max(-24, min(24, pointerVx * 0.025))
            let windPoint = !reduceMotion && config.interactEnabled && config.winter.scatter && windImpulse > 0.01
                ? pointerInScene : nil
            let fallRate = 0.3 + 1.4 * CGFloat(config.winter.fallSpeed) / 100
            let pulse = config.winter.twinkle && !reduceMotion
            let sceneSize = size
            for i in 0..<flakes.count {
                flakes[i].phase += flakes[i].freq * fdt
                var pos = flakes[i].node.position
                pos.x += (windBase + sin(flakes[i].phase) * flakes[i].amp) * fdt
                pos.y -= flakes[i].vy * fdt * fallRate

                let twinkle = flakes[i].isStar && pulse ? 0.55 + 0.45 * sin(flakes[i].phase * 2.4) : 1
                let alpha = flakes[i].baseAlpha * twinkle * pointerVisibility(x: pos.x, halfWidth: 4)
                if flakes[i].node.alpha != alpha { flakes[i].node.alpha = alpha }

                if let pt = windPoint {
                    let dx = pos.x - pt.x
                    let dy = pos.y - pt.y
                    let d2 = dx * dx + dy * dy
                    if d2 < 4600 && d2 > 4 {
                        let d = sqrt(d2)
                        let push = (1.0 - d2 / 4600.0) * 130.0 * fdt * windImpulse * interactionStrength
                        pos.x += (dx / d) * push + swirlVx * push * 0.08
                        pos.y += push * 0.25
                    }
                }

                // Only let snow fall to the floor through verified exterior gaps.
                // On a crowded Dock an occasional glint echoes a landing below the
                // corresponding end of the glass, never traversing the icon row.
                let overDockX = hasDock && (!measuredDock || (pos.x >= safeLeft && pos.x <= safeRight))
                let hitLedge = overDockX && pos.y <= snowBaseY + 2
                let outBottom = pos.y < 3
                let outSide = pos.x < -12 || pos.x > sceneSize.width + 12

                if !reduceMotion && hasDock {
                    if outBottom && !overDockX {
                        spawnFrostCrystal(atX: pos.x, onRim: false)
                    } else if hitLedge && layoutTier == .onLedge && !isMagnificationActive &&
                                min(pos.x - live.minX, live.maxX - pos.x) < 116 && Int.random(in: 0..<4) == 0 {
                        spawnFrostCrystal(atX: pos.x, onRim: true)
                    }
                }

                if hitLedge || outBottom {
                    pos.y = sceneSize.height + 8
                    pos.x = safeSpawnX()
                } else if outSide {
                    pos.x = safeSpawnX()
                    pos.y = max(pos.y, snowBaseY + 6)
                }

                flakes[i].node.position = pos
            }

            heightmap.accumulate(dt: dt, snowLevel: config.snowLevel)
        }

        // 5. Pooled dust particles
        let dragFactor = pow(0.96, 60.0 * fdt)
        for i in stride(from: activeDusts.count - 1, through: 0, by: -1) {
            activeDusts[i].life -= fdt * 1.15
            if activeDusts[i].life <= 0 {
                activeDusts[i].node.isHidden = true
                activeDusts.swapAt(i, activeDusts.count - 1)
                activeDusts.removeLast()
                continue
            }

            var p = activeDusts[i].node.position
            let prevVy = activeDusts[i].vy
            activeDusts[i].vy -= 180.0 * fdt
            activeDusts[i].vx *= dragFactor
            p.x += activeDusts[i].vx * fdt
            p.y += 0.5 * (prevVy + activeDusts[i].vy) * fdt

            let overDockX = hasDock && p.x >= live.minX - 4 && p.x <= live.maxX + 4
            if (overDockX && p.y <= snowBaseY + 2) || p.y < -8 {
                activeDusts[i].node.isHidden = true
                activeDusts.swapAt(i, activeDusts.count - 1)
                activeDusts.removeLast()
                continue
            }

            activeDusts[i].node.position = p
            activeDusts[i].node.alpha = activeDusts[i].life * pointerVisibility(x: p.x, halfWidth: 4)
            activeDusts[i].node.setScale(0.5 + activeDusts[i].life * 0.5)
        }

        // 6. Pooled paw prints, sleep zZz, bottom frost crystals
        for i in stride(from: activePaws.count - 1, through: 0, by: -1) {
            activePaws[i].age += dt
            if activePaws[i].age >= activePaws[i].lifetime {
                activePaws[i].node.isHidden = true
                activePaws.remove(at: i)
                continue
            }
            let frac = CGFloat(activePaws[i].age / activePaws[i].lifetime)
            let localMelt = heightmap.meltFactor(atLocalX: activePaws[i].node.position.x - live.minX, width: live.width)
            activePaws[i].node.alpha = 0.72 * (1.0 - frac) * (1.0 - localMelt) * pointerVisibility(x: activePaws[i].node.position.x, halfWidth: 6)
        }

        for i in stride(from: activeZzzs.count - 1, through: 0, by: -1) {
            activeZzzs[i].age += dt
            if activeZzzs[i].age >= activeZzzs[i].lifetime {
                activeZzzs[i].node.isHidden = true
                activeZzzs.remove(at: i)
                continue
            }
            let frac = CGFloat(activeZzzs[i].age / activeZzzs[i].lifetime)
            activeZzzs[i].node.position = CGPoint(
                x: activeZzzs[i].baseX + sin(frac * 3.14) * 6.0,
                y: activeZzzs[i].baseY + frac * 22.0
            )
            let alpha = frac < 0.25 ? (frac / 0.25) : (1.0 - (frac - 0.25) / 0.75)
            activeZzzs[i].node.alpha = 0.85 * alpha * pointerVisibility(x: activeZzzs[i].node.position.x, halfWidth: 12)
            activeZzzs[i].node.setScale(0.75 + frac * 0.45)
        }

        for i in stride(from: activeFrosts.count - 1, through: 0, by: -1) {
            activeFrosts[i].age += dt
            let glint = activeFrosts[i].node
            let unsafe = glint.position.x >= safeLeft && glint.position.x <= safeRight &&
                         glint.position.y + glint.size.height * 0.5 > (groundSnow?.clearance ?? 0)
            if unsafe || reduceMotion || activeFrosts[i].age >= activeFrosts[i].lifetime {
                activeFrosts[i].node.isHidden = true
                activeFrosts.remove(at: i)
                continue
            }
            let frac = CGFloat(activeFrosts[i].age / activeFrosts[i].lifetime)
            glint.alpha = 0.78 * min(1, frac / 0.12) * (1 - frac) * (1 - frac)
        }

        pointerVx *= pow(0.85, 60.0 * fdt)
        windImpulse *= exp(-18 * fdt)
    }

    // Never wait for the snow to melt before protecting a name bubble or badge.
    // This also covers no-snow, reduced motion and passive-only pointer tracking.
    private func pointerVisibility(x: CGFloat, halfWidth: CGFloat) -> CGFloat {
        guard isPointerInDockBand, let px = passivePointerInScene?.x else { return 1 }
        let radius = TheaterContext.clearance(icon: iconApprox, magnified: isMagnificationActive)
        return smoothstep(radius - 18, radius, abs(x - px) - halfWidth)
    }

    private func positionHero(_ out: TheaterFrameOutput, live: CGRect) {
        let hero = config.winter.hero
        let scale = min(1.25, max(0.75, config.winter.heroSize / 100))
        let walking = out.isStriding && !catWalkTextures.isEmpty
        let pose: SKTexture?
        let height: CGFloat
        if let frame = out.kittenPose, !walking, hero == .cat {
            pose = duelFrames[frame.rawValue]
            height = 0.91
        } else if walking {
            pose = catWalkTextures[out.catWalkFrameIndex % catWalkTextures.count]
            height = 0.86
        } else if out.catState == .sleep, let sleep = catSleepTexture {
            pose = sleep
            height = 0.72
        } else {
            let waving = out.wave || abs(out.headTilt) > 0.06 || out.catHopOffsetY > 1.5
            pose = (waving ? responseTexture : (out.isBlinking ? catBlinkTexture : nil)) ?? catPeekTexture
            height = 0.96
        }
        if catNode.texture !== pose { catNode.texture = pose }
        let baseline: CGFloat = out.kittenPose != nil ? 0.04 : (walking || out.catState == .sleep ? 0.05 : 0.09)
        catNode.anchorPoint.y = baseline
        let target = min(iconApprox * scale, live.width * 0.56)
        applyAspectSize(to: catNode, texture: pose, targetHeight: target * height)
        catShadowNode.size = CGSize(width: target * 0.92, height: 10)
        let melt = heightmap.meltFactor(atLocalX: out.catX - live.minX, width: live.width)
        let fade = (1 - smoothstep(0.15, 0.75, melt)) * pointerVisibility(x: out.catX, halfWidth: catNode.size.width / 2)
        let groundY = groundedLedgeY(atSceneX: out.catX, sinkPts: 2.2) - melt * 8
        let hop = hero == .rabbit && walking && (out.catWalkFrameIndex % 2 == 0) ? target * 0.08 : 0
        let reply = out.reply
        let bounce = hero == .rabbit ? target * 0.18 * reply : 0
        let lift = out.catHopOffsetY + hop + bounce
        catNode.position = CGPoint(x: out.catX + (out.catFacingRight ? 1 : -1) * reply * target * 0.07, y: groundY + out.catDuckOffsetY + out.catBreathOffsetY + lift)
        catNode.xScale = out.catFacingRight ? 1 : -1
        catNode.zRotation = out.headTilt * (hero == .shiba ? 1.55 : 1)
        if hero == .shiba { catNode.zRotation += (out.catFacingRight ? -1 : 1) * reply * 0.12 }
        catNode.alpha = fade
        catShadowNode.position = CGPoint(x: out.catX, y: groundY + 1.2)
        catShadowNode.setScale(max(0.55, 1 - lift * 0.04))
        catShadowNode.alpha = 0.65 * fade
    }

    private func applyTheaterOutput(_ out: TheaterFrameOutput, live: CGRect) {
        // Events
        if let pawX = out.events.spawnedPawAtX {
            spawnPaw(atX: pawX)
        }
        if let perch = out.events.perchDustAt {
            spawnDustBurst(at: perch, count: 4, biasVx: 0.4)
        }
        if let hit = out.events.impact {
            let y = groundedLedgeY(atSceneX: hit.x, sinkPts: 0) + hit.y
            spawnDustBurst(at: CGPoint(x: hit.x, y: y), count: 6, biasVx: 0, lift: 0.45)
        }
        if out.events.snowmanHitBurst {
            let burstY = groundedLedgeY(atSceneX: out.eggX, sinkPts: 0) + iconApprox * 0.35
            spawnDustBurst(at: CGPoint(x: out.eggX, y: burstY), count: 7, biasVx: 0.6)
        }
        if let popX = out.events.ballPopBurstAtX {
            let burstY = groundedLedgeY(atSceneX: popX, sinkPts: 0) + 6
            spawnDustBurst(at: CGPoint(x: popX, y: burstY), count: 10, biasVx: 0)
        }
        if let zzzX = out.events.spawnedZzzAtX {
            let zzzY = groundedLedgeY(atSceneX: zzzX, sinkPts: 0) + iconApprox * 0.65
            spawnZzz(atX: zzzX, y: zzzY)
        }

        if !catNode.isHidden { positionHero(out, live: live) }

        // Active easter egg (rolling snowball / yarn / optional visitor)
        eggNode.name = nil
        if out.eggVisible {
            eggNode.isHidden = false
            let visibility = out.eggOpacity * pointerVisibility(x: out.eggX, halfWidth: iconApprox * 0.48)
            eggNode.alpha = visibility
            eggShadowNode.alpha = 0.65 * visibility
            let groundY = out.perchY ?? groundedLedgeY(atSceneX: out.eggX, sinkPts: 0.5)
            switch out.activeEgg {
            case .rollingSnowball:
                eggNode.texture = ProceduralTextures.snowball
                eggNode.size = CGSize(width: 15, height: 15)
                eggNode.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                eggNode.position = CGPoint(x: out.eggX, y: groundY + 7.5 + out.eggHopY)
                eggNode.zRotation = out.eggRotationRad
                eggNode.xScale = 1.0
                eggShadowNode.isHidden = false
                eggShadowNode.size = CGSize(width: 16, height: 6)
                eggShadowNode.position = CGPoint(x: out.eggX, y: groundY + 1.0)
            case .rollingYarn:
                eggNode.texture = yarnTexture ?? ProceduralTextures.snowball
                eggNode.size = CGSize(width: 18, height: 18)
                eggNode.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                eggNode.position = CGPoint(x: out.eggX, y: groundY + 8.5 + out.eggHopY)
                eggNode.zRotation = out.eggRotationRad
                eggNode.xScale = 1.0
                eggShadowNode.isHidden = false
                eggShadowNode.size = CGSize(width: 18, height: 6)
                eggShadowNode.position = CGPoint(x: out.eggX, y: groundY + 1.0)
            case .visitor(let kind):
                eggNode.name = "visitor." + kind.rawValue
                if let tex = out.spiritPose.map({ duelFrames[8 + $0.rawValue] }) ?? visitorTextures[kind] {
                    eggNode.texture = tex
                    let scale: CGFloat = kind == .snowman ? 0.8 : (kind == .bird ? 0.52 : 0.66)
                    applyAspectSize(to: eggNode, texture: tex, targetHeight: iconApprox * scale)
                    eggNode.anchorPoint = CGPoint(x: 0.5, y: 0.06)
                    eggNode.position = CGPoint(x: out.eggX, y: groundY + out.eggHopY)
                    eggNode.zRotation = out.eggRotationRad
                    eggNode.xScale = (out.eggFacingRight ? 1.0 : -1.0) * (out.spiritPose == nil ? 1 : -1)
                    eggShadowNode.isHidden = out.perchY != nil
                    eggShadowNode.size = CGSize(width: iconApprox * 0.45, height: 7)
                    eggShadowNode.position = CGPoint(x: out.eggX, y: groundY + 1.0)
                } else {
                    eggNode.isHidden = true
                    eggShadowNode.isHidden = true
                }
            case .none:
                eggNode.isHidden = true
                eggShadowNode.isHidden = true
            }
        } else {
            eggNode.isHidden = true
            eggShadowNode.isHidden = true
        }

        // Shared between the penguin’s rolling ball and the two throws.
        if let projX = out.snowballProjectileX {
            let diameter: CGFloat = out.spiritPose == nil ? 11 : iconApprox * 0.17
            projectileNode.size = CGSize(width: diameter, height: diameter)
            projectileNode.isHidden = false
            projectileNode.alpha = out.eggOpacity * pointerVisibility(x: projX, halfWidth: 6)
            let groundY = groundedLedgeY(atSceneX: projX, sinkPts: 0)
            projectileNode.position = CGPoint(x: projX, y: groundY + out.snowballProjectileY + 5.5)
        } else {
            projectileNode.isHidden = true
        }
    }

}
