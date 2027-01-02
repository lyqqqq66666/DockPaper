import SpriteKit

/// Side scenery follows the resting glass. Magnification can temporarily cover a prop,
/// but must never be interpreted as a change to the user's preferred layout.
enum VillageTier: Int {
    case ledge, compact, standard, wide

    init(gap: CGFloat) {
        switch gap {
        case 220...: self = .wide
        case 112...: self = .standard
        case 56...: self = .compact
        default: self = .ledge
        }
    }
}

struct VillageSide {
    private(set) var tier: VillageTier?
    private var pending: VillageTier?
    private var elapsed: TimeInterval = 0
    var settling: Bool { pending != nil }

    mutating func advance(gap: CGFloat, dt: TimeInterval) -> VillageTier {
        let next = VillageTier(gap: gap)
        if let old = tier, next.rawValue > old.rawValue {
            if pending != next { elapsed = 0; pending = next }
            elapsed += dt
            if elapsed < 0.3 { return old }
        }
        pending = nil
        tier = next
        return next
    }
}

@MainActor
final class WinterVillage {
    let root = SKNode()
    private var left = VillageSide()
    private var right = VillageSide()
    private var phase: CGFloat = 0
    private var clock: CGFloat = 0
    private var layout: Layout?
    private var opacity: CGFloat = 1

    private struct Layout: Equatable {
        var dock: CGRect
        var width: CGFloat
        var left: VillageTier
        var right: VillageTier
        var selected: Set<Decoration>
        var scale: CGFloat
        var snow: GroundSnow?
        var obstruction: ClosedRange<CGFloat>?
    }
    private enum Item: String {
        case pine, fir, sapling, parcel, lights, lamp, gift, house, fence, sled, yarn
    }
    private struct Prop {
        let node: SKSpriteNode
        let light: SKSpriteNode?
        var ledge = false
        var offset: CGFloat = 0
    }

    private var props: [Item: Prop] = [:]
    private var visible: [Item] = []
    private var smoke: [SKSpriteNode] = []

    private(set) var animating = false
    var birdPerch: CGPoint? { anchor(.pine, 0.29, 0.51) }
    var spritePerch: CGPoint? { anchor(.sled, -0.26, 0.65) ?? anchor(.gift, 0, 0.94) }
    var pineTip: CGPoint? { anchor(.pine, 0, 0.8) }

    private func anchor(_ item: Item, _ dx: CGFloat, _ dy: CGFloat) -> CGPoint? {
        guard !root.isHidden, let prop = props[item], !prop.node.isHidden, !prop.ledge, prop.node.alpha > 0.7 else { return nil }
        let node = prop.node
        return CGPoint(x: node.position.x + dx * node.size.width, y: node.position.y + dy * node.size.height)
    }

    init() {
        func add(_ item: Item, _ name: String, z: CGFloat, lightY: CGFloat? = nil) {
            guard let image = SpriteManifest.image(named: name) else { return }
            let node = SKSpriteNode(texture: SKTexture(image: image))
            node.name = "village." + item.rawValue
            node.zPosition = z
            node.anchorPoint = CGPoint(x: 0.5, y: 0.035)
            node.isHidden = true
            node.color = NSColor(red: 0.10, green: 0.16, blue: 0.28, alpha: 1)
            root.addChild(node)
            let halo = lightY.map { _ in SKSpriteNode(texture: ProceduralTextures.warmGlow) }
            if let halo {
                halo.blendMode = .add
                halo.zPosition = 0.1
                node.addChild(halo)
                node.userData = ["lightY": lightY ?? 0]
            }
            props[item] = Prop(node: node, light: halo)
        }
        add(.pine, Decoration.pine.imageName, z: 21, lightY: 0.64)
        add(.fir, SpriteManifest.pine, z: 11)
        add(.sapling, SpriteManifest.pine, z: 12)
        add(.lights, Decoration.lights.imageName, z: 22, lightY: 0.39)
        add(.gift, Decoration.gift.imageName, z: 23)
        add(.parcel, SpriteManifest.gift, z: 22)
        add(.yarn, SpriteManifest.yarn, z: 22)
        add(.house, Decoration.house.imageName, z: 13, lightY: 0.38)
        add(.lamp, Decoration.lamp.imageName, z: 16, lightY: 0.72)
        add(.fence, Decoration.fence.imageName, z: 17)
        add(.sled, Decoration.sled.imageName, z: 18)
        for _ in 0..<4 {
            let puff = SKSpriteNode(texture: ProceduralTextures.farFlake)
            puff.zPosition = 12
            puff.isHidden = true
            root.addChild(puff)
            smoke.append(puff)
        }
    }

    private func arrange(_ l: Layout) {
        for item in visible { props[item]?.node.isHidden = true }
        visible.removeAll(keepingCapacity: true)
        let rest = l.dock
        let icon = max(30, min(58, rest.height - 14))
        func place(_ item: Item, _ enabled: Decoration, x: CGFloat, height: CGFloat,
                   maxWidth: CGFloat, ledge: Bool = false, lift: CGFloat = 0) {
            guard l.selected.contains(enabled), var prop = props[item], let tex = prop.node.texture else { return }
            let ratio = tex.size().width / max(1, tex.size().height)
            var h = min(125, height * l.scale, maxWidth / ratio)
            if !ledge, let covered = l.obstruction, covered.overlaps((x - maxWidth/2)...(x + maxWidth/2)) {
                h = min(h, max(20, rest.maxY - 12 - lift))
            }
            guard h > 5 else { return }
            let node = prop.node
            node.size = CGSize(width: h * ratio, height: h)
            prop.offset = lift
            prop.ledge = ledge
            node.position = CGPoint(x: x, y: (ledge ? rest.maxY : max(1, l.snow?.bankHeight(at: x) ?? 0)) + lift)
            node.isHidden = false
            if let halo = prop.light {
                halo.position.y = h * (node.userData?["lightY"] as? CGFloat ?? 0.5)
                halo.size = CGSize(width: h * 1.1, height: h * 0.94)
            }
            props[item] = prop
            visible.append(item)
        }

        let leftSpan = min(260, rest.minX)
        let rightSpan = min(260, l.width - rest.maxX)
        let hasTree = l.selected.contains(.pine)
        let hasGift = l.selected.contains(.gift)
        switch l.left {
        case .ledge:
            if rest.width > 220 {
                let x = rest.minX + min(rest.width * 0.19, icon * 1.4)
                place(.pine, .pine, x: x, height: icon * 0.96, maxWidth: icon, ledge: true)
                // Only sit the standalone string lights directly on the snow ledge if no pine tree is shown;
                // when the pine is visible, lights illuminate the pine's warm bulbs so nothing floats in mid-air.
                if !hasTree && rest.width > 480 {
                    place(.lights, .lights, x: x, height: icon * 0.42, maxWidth: icon * 0.92,
                          ledge: true, lift: 0)
                }
            }
        case .compact:
            place(.pine, .pine, x: rest.minX - leftSpan * 0.54, height: icon * 1.15, maxWidth: leftSpan - 22)
            if !hasTree {
                place(.lights, .lights, x: rest.minX - leftSpan * 0.54, height: 26, maxWidth: leftSpan - 22)
            }
        case .standard, .wide:
            let wide = l.left == .wide
            let treeX = rest.minX - leftSpan * (wide ? 0.60 : 0.63)
            let saplingX = rest.minX - leftSpan * 0.37
            if wide {
                place(.fir, .pine, x: rest.minX - leftSpan * 0.85, height: 67, maxWidth: 55)
                place(.sapling, .pine, x: saplingX, height: 56, maxWidth: 52)
                place(.parcel, .gift, x: treeX, height: 29, maxWidth: 43)
            }
            place(.pine, .pine, x: treeX, height: wide ? 105 : icon * 1.6, maxWidth: leftSpan * 0.55)
            // Anchor string lights between pine and sapling in wide mode, or standalone only when pine is off.
            if wide && hasTree {
                place(.lights, .lights, x: (treeX + saplingX) * 0.5, height: 26,
                      maxWidth: max(32, abs(saplingX - treeX) * 1.05), lift: 32)
            } else if !hasTree {
                place(.lights, .lights, x: treeX, height: 26,
                      maxWidth: leftSpan * 0.48, lift: 0)
            }
        }
        switch l.right {
        case .ledge:
            if rest.width > 220 {
                let x = rest.maxX - min(icon * 1.85, rest.width * 0.19)
                place(.gift, .gift, x: x, height: icon * 0.63, maxWidth: icon * 0.85, ledge: true)
                place(.yarn, .gift, x: x + icon * 0.61, height: icon * 0.4, maxWidth: icon * 0.45, ledge: true)
            }
        case .compact:
            place(.gift, .gift, x: rest.maxX + rightSpan * 0.50, height: icon * 0.63, maxWidth: rightSpan - 25)
            if rightSpan > 78 {
                place(.yarn, .gift, x: rest.maxX + rightSpan * 0.80, height: 19, maxWidth: 19)
            }
        case .standard, .wide:
            let wide = l.right == .wide
            let sledX = rest.maxX + rightSpan * (wide ? 0.21 : 0.46)
            if wide {
                place(.house, .house, x: rest.maxX + rightSpan * 0.68, height: 98, maxWidth: rightSpan * 0.53)
                place(.lamp, .lamp, x: rest.maxX + rightSpan * 0.39, height: 65, maxWidth: 30)
                place(.fence, .fence, x: rest.maxX + rightSpan * 0.86, height: 30, maxWidth: 47)
            } else if rightSpan > 140 {
                place(.lamp, .lamp, x: rest.maxX + rightSpan * 0.82, height: 49, maxWidth: 26)
            }
            let sledWidth = min(72, rightSpan * (wide ? 0.29 : 0.58))
            place(.sled, .sled, x: sledX, height: 36, maxWidth: sledWidth)
            let lift = l.selected.contains(.sled) ? min(36 * l.scale, sledWidth / 1.46) * 0.52 : 0
            if hasGift {
                place(.gift, .gift, x: sledX + 7, height: 25, maxWidth: 31, lift: lift)
            }
        }
    }

    func render(dt: TimeInterval, rest: CGRect, live: CGRect, width: CGFloat, ground: GroundSnow?,
                config: AppConfig, reduceMotion: Bool,
                ledgeY: (CGFloat) -> CGFloat, visibility: (CGFloat, CGFloat) -> CGFloat) {
        let enabled = config.propsEnabled && rest.width > 40
        animating = false
        root.isHidden = !enabled
        guard enabled else { return }
        let settings = config.winter
        let safe = !config.env.isDockUncertain
        let next = Layout(dock: rest, width: width,
                          left: left.advance(gap: safe ? rest.minX : 0, dt: dt),
                          right: right.advance(gap: safe ? width - rest.maxX : 0, dt: dt),
                          selected: settings.decorations, scale: settings.decorationSize / 100,
                          snow: config.frostEnabled ? ground : nil, obstruction: config.env.occludedSceneX)
        if layout != next {
            if let old = layout, old.left != next.left || old.right != next.right { opacity = 0.18 }
            arrange(next)
            layout = next
        }
        opacity = reduceMotion ? 1 : min(1, opacity + dt * 2.8)
        root.alpha = opacity
        animating = left.settling || right.settling || opacity < 1
        if !reduceMotion {
            clock = (clock + dt).truncatingRemainder(dividingBy: 30)
            phase = (phase + dt * (0.38 + settings.lightRhythm * 0.023)).truncatingRemainder(dividingBy: 2 * .pi)
        }
        let pulse = reduceMotion || settings.lightRhythm == 0 ? 1 : 0.89 + 0.11 * sin(phase)
        let brightness = min(1, max(0, config.lightLevel / 100)) * pulse
        for item in visible {
            guard let prop = props[item] else { continue }
            let n = prop.node
            let half = n.size.width * 0.5
            let x = n.position.x
            if prop.ledge {
                n.position.y = ledgeY(x) + prop.offset
            }
            let covered = !prop.ledge && x + half > live.minX - 7 && x - half < live.maxX + 7
            n.alpha = covered ? 0 : visibility(x, half)
            if let light = prop.light {
                let intensity = item == .pine && !settings.decorations.contains(.lights) ? 0 : brightness
                light.alpha = intensity
                if !reduceMotion && settings.lightRhythm > 0 && intensity > 0 && n.alpha > 0 {
                    animating = true
                }
                if item == .lights { n.alpha *= intensity == 0 ? 0 : 0.52 + 0.48 * intensity }
                if item == .house || item == .lamp {
                    n.colorBlendFactor = max(0, 0.55 - intensity)
                }
            }
        }
        let chimney = anchor(.house, 0.26, 0.95)
        for (i, puff) in smoke.enumerated() {
            puff.isHidden = reduceMotion || chimney == nil || config.env.isActiveWindowNearDock
            guard let start = chimney, !puff.isHidden else { continue }
            animating = true
            let t = (clock / 5 + CGFloat(i) / 4).truncatingRemainder(dividingBy: 1)
            let diameter = 6 + 14 * t
            puff.size = CGSize(width: diameter, height: diameter)
            puff.position = CGPoint(x: start.x + sin(t * 7) * 3 + t * 8, y: start.y + 31 * t)
            puff.alpha = 0.31 * sin(.pi * t)
        }
    }
}
