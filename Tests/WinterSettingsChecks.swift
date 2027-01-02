import AppKit
import SpriteKit

@MainActor @main
enum WinterSettingsChecks {
    static func main() {
        let domain = "dev.dockpaper.tests." + UUID().uuidString
        let prefs = UserDefaults(suiteName: domain)!
        defer { prefs.removePersistentDomain(forName: domain) }
        precondition(WinterSettings.load(from: prefs) == WinterSettings())
        prefs.set(false, forKey: "dp.catEnabled")
        let visitorsOnly = WinterSettings.load(from: prefs)
        precondition(visitorsOnly.hero == .off && visitorsOnly.companions == [.bird, .penguin, .sprite])
        prefs.set(false, forKey: "dp.visitorsEnabled")
        precondition(WinterSettings.load(from: prefs).companions.isEmpty)
        prefs.set(true, forKey: "dp.catEnabled")
        precondition(WinterSettings.load(from: prefs).companions == [.snowman])
        var custom = visitorsOnly
        custom.companions = [.sprite]
        custom.decorations = [.lamp, .sled]
        custom.visitRate = 44
        for hero in Hero.allCases {
            custom.hero = hero
            custom.save(to: prefs)
            precondition(WinterSettings.load(from: prefs) == custom)
            if hero != .off {
                for frame in ["peek", "blink", "sleep", "walk1", "walk2", "walk3", "walk4"] {
                    precondition(PetArtwork.image(hero, pose: frame) != nil)
                }
            }
        }
        for asset in Decoration.allCases.map(\.imageName) + Companion.allCases.map(\.imageName) {
            precondition(SpriteManifest.image(named: asset) != nil)
        }
        var side = VillageSide()
        precondition(side.advance(gap: 55, dt: 0) == .ledge)
        precondition(side.advance(gap: 56, dt: 0.2) == .ledge)
        precondition(side.advance(gap: 56, dt: 0.11) == .compact)
        precondition(side.advance(gap: 112, dt: 0.31) == .standard)
        precondition(side.advance(gap: 220, dt: 0.29) == .standard)
        precondition(side.advance(gap: 220, dt: 0.02) == .wide)
        precondition(side.advance(gap: 219, dt: 0) == .standard)
        precondition(side.advance(gap: 40, dt: 0) == .ledge)
        precondition(WinterSettings.load(from: prefs).ripple)
        custom.ripple = false
        custom.save(to: prefs)
        precondition(WinterSettings.load(from: prefs) == custom)
        let model = AppConfig.shared
        model.winter.ripple = false
        model.resetDecorations()
        precondition(model.winter.ripple)
        model.updateEnvironment { $0.isUsingAccessibility = false }
        model.manualWidthOffset = 17
        model.updateEnvironment { $0.isUsingAccessibility = true }
        model.manualWidthOffset = -11
        precondition(model.autoWidthOffset == -11 && model.estimateWidthOffset == 17)
        model.resetOffsets()
        precondition(model.autoWidthOffset == 0 && model.estimateWidthOffset == 17)
        model.pausedUntil = Date().addingTimeInterval(1800)
        model.refreshRuntimeState()
        precondition(!model.isEffectivelyActive)
        model.pausedUntil = nil
        model.refreshRuntimeState()
        model.resetEffects()
        precondition(model.estimateWidthOffset == 17 && model.winter == WinterSettings())
        let village = WinterVillage()
        func layout(_ gap: CGFloat, expansion: CGFloat = 0, right: CGFloat? = nil) {
            let rest = CGRect(x: gap, y: 9, width: 1512-gap-(right ?? gap), height: 64)
            let live = rest.insetBy(dx: -expansion, dy: 0)
            village.render(dt: 0.4, rest: rest, live: live, width: 1512, ground: nil, config: model,
                           reduceMotion: false, ledgeY: { _ in 76 }, visibility: { _,_ in 1 })
            for node in village.root.children where !node.isHidden && node.alpha > 0 {
                guard node.name != nil else { continue }
                precondition(node.frame.minX >= 0 && node.frame.maxX <= 1512, "prop outside screen")
                precondition(!node.frame.intersects(live), "prop crosses the glass")
            }
        }
        func present(_ name: String) -> Bool {
            village.root.childNode(withName: "village." + name)?.isHidden == false
        }
        for scale in [75.0,100.0,125.0] {
            model.winter.decorationSize = scale
            for gap: CGFloat in [34,56,70,96,112,145,180,220,255,336,480] {
                layout(gap)
                precondition(present("pine") && present("gift"))
                precondition(present("house") == (gap >= 220))
                precondition(present("sled") == (gap >= 112))
                layout(gap, expansion: 38)
                precondition(present("house") == (gap >= 220))
            }
        }
        layout(42, right: 250)
        precondition(present("house") && !present("fir"))
        model.winter.decorations = [.pine]
        layout(340)
        precondition(!present("house") && !present("lights") && present("pine"))
        // No other animation should be required for a settled, unlit village.
        layout(340)
        precondition(!village.animating)
        model.winter.decorations = [.pine, .lights]
        layout(340)
        precondition(village.animating)
        model.lightLevel = 0
        layout(340)
        precondition(!village.animating)
        model.lightLevel = 60
        model.winter.lightRhythm = 0
        layout(340)
        precondition(!village.animating)
        model.winter.decorations = [.house]
        layout(340)
        precondition(village.animating) // smoke remains independent
        model.updateEnvironment { $0.isActiveWindowNearDock = true }
        layout(340)
        precondition(!village.animating)
        model.winter.decorations = [.gift, .sled, .fence]
        layout(340)
        precondition(!village.animating)
        model.propsEnabled = false
        layout(340)
        precondition(village.root.isHidden && village.birdPerch == nil)
        print("Settings migration, bundled art and four independent village tiers passed")
    }
}
