import Foundation

@main
enum TheaterChecks {
    static func main() {
        let assets = TheaterAssetCapabilities(hasBlink: true, hasWalk: true, hasSleep: true,
            hasSnowman: true, hasBird: true, hasPenguin: true, hasSprite: true)
        let scene = DockTheaterController(capabilities: assets, initialCatX: 305)
        scene.randomUnit = { 0.5 }
        var ctx = TheaterContext(trackMinX: 240, trackMaxX: 1020, snowmanX: 200, iconApprox: 50,
            catEnabled: true, visitorsEnabled: true, isActiveWindowNearDock: false,
            isPointerInDockBand: true, isMagnificationActive: true, pointerSceneX: 970, reduceMotion: false)
        func tick() -> TheaterFrameOutput { scene.step(dt: 1.0 / 30, context: ctx) }
        var steps = Set<Int>()
        for _ in 0..<110 {
            let frame = tick()
            if frame.isStriding { steps.insert(frame.catWalkFrameIndex) }
        }
        precondition(scene.catState == .playSnowman && steps.count > 1)
        let atEntry = scene.catX
        ctx.pointerSceneX = atEntry - 8
        for _ in 0..<40 { _ = tick() }
        precondition(scene.catX - atEntry > ctx.clearance && scene.catState == .playSnowman)
        ctx.isPointerInDockBand = false
        var tapped = false, blinked = false
        for _ in 0..<360 {
            let output = tick()
            tapped = tapped || output.events.snowmanHitBurst
            blinked = blinked || output.isBlinking
        }
        precondition(tapped && blinked, "the interrupted act must finish")
        precondition(scene.triggerEasterEgg(.visitor(.penguin), context: ctx))
        ctx.isPointerInDockBand = true
        precondition(tick().eggVisible)
        ctx.visitorsEnabled = false
        precondition(!tick().eggVisible)
        ctx.isPointerInDockBand = false
        ctx.isActiveWindowNearDock = true
        ctx.occludedSceneX = 0...542
        precondition(ctx.stage.range.lowerBound == 592 && !ctx.stage.sheltered)
        precondition(tick().catX >= 592)
        ctx.occludedSceneX = 610...1200
        precondition(ctx.stage.range.upperBound == 560)
        ctx.occludedSceneX = 0...1500
        precondition(ctx.stage.sheltered)
        var moved = false
        for _ in 0..<600 {
            let out = tick()
            precondition(!out.eggVisible && out.snowballProjectileX == nil && ctx.stage.range.contains(out.catX))
            moved = moved || out.isStriding
        }
        precondition(moved)
        ctx.isActiveWindowNearDock = false
        ctx.reduceMotion = true
        for _ in 0..<120 {
            let out = tick()
            precondition(!out.isStriding && !out.eggVisible && !out.isBlinking && out.catState == .peekIdle)
        }
        ctx.reduceMotion = false
        precondition(scene.triggerEasterEgg(.rollingSnowball, context: ctx))
        ctx.catEnabled = false
        precondition(!tick().eggVisible)
        // When trapped behind a central bubble, stay calm on the current side (local melt protects the icon)
        // instead of darting across the pointer/tooltip.
        ctx.catEnabled = true
        ctx.isActiveWindowNearDock = true
        ctx.isPointerInDockBand = true
        ctx.pointerSceneX = 330
        let sheltered = DockTheaterController(capabilities: assets, initialCatX: 290)
        for _ in 0..<30 { _ = sheltered.step(dt: 1.0 / 30, context: ctx) }
        precondition(sheltered.catX < 330)

        let idle = DockTheaterController(capabilities: assets)
        idle.randomUnit = { 0.9 }
        ctx.isPointerInDockBand = false
        ctx.isActiveWindowNearDock = false
        ctx.visitorsEnabled = true
        var slept = false, visited = false, rolled = false
        for _ in 0..<3600 {
            let frame = idle.step(dt: 1.0 / 30, context: ctx)
            if frame.catState == .sleep { slept = true }
            if case .visitor = frame.activeEgg { visited = true }
            if frame.activeEgg == .rollingYarn { rolled = true }
        }
        precondition(slept && visited && rolled)
        checkDuel(assets)
        checkVisitorRotation(assets)
        checkPetChanges(assets)
        print("Theater checks passed")
    }

    static func checkDuel(_ assets: TheaterAssetCapabilities) {
        var ctx = TheaterContext(trackMinX: 200, trackMaxX: 900, snowmanX: 360, iconApprox: 50,
            catEnabled: true, visitorsEnabled: true, isActiveWindowNearDock: false,
            isPointerInDockBand: false, isMagnificationActive: false, pointerSceneX: nil,
            reduceMotion: false, hasDuelArt: true)
        let automatic = DockTheaterController(capabilities: assets, initialCatX: 450)
        for _ in 0..<30 { _ = automatic.step(dt: 0.05, context: ctx) }
        precondition(automatic.activeEgg == .visitor(.sprite))
        ctx.spritePerch = CGPoint(x: 955, y: 16)
        for fps in [10, 15, 30, 60] {
            for x: CGFloat in [450, 820] {
                let scene = DockTheaterController(capabilities: assets, initialCatX: x)
                scene.randomUnit = { x < 500 ? 0.2 : 0.9 }
                precondition(scene.triggerEasterEgg(.visitor(.sprite), context: ctx))
                var hits = 0, flights = 0, flying = false
                var poses = Set<KittenPose>()
                for _ in 0..<(8 * fps) {
                    let frame = scene.step(dt: 1 / Double(fps), context: ctx)
                    if let pose = frame.kittenPose {
                        poses.insert(pose)
                        precondition(frame.catFacingRight == (x < 500) && frame.catHopOffsetY == 0)
                        precondition(frame.spiritPose != nil && frame.perchY == nil)
                    }
                    if frame.events.impact != nil { hits += 1 }
                    if let ball = frame.snowballProjectileX {
                        if !flying { flights += 1 }
                        precondition(ctx.stage.range.contains(ball) && frame.snowballProjectileY > 0)
                    }
                    flying = frame.snowballProjectileX != nil
                }
                precondition(hits == 2 && flights == 2 && poses.contains(.throwPaw))
                precondition(poses.contains(x < 500 ? .crouch : .shield))
                precondition(scene.triggerEasterEgg(.visitor(.sprite), context: ctx))
                precondition(scene.step(dt: 0.05, context: ctx).spiritPose == nil)
            }
        }
        for mode in 0...4 {
            let scene = DockTheaterController(capabilities: assets, initialCatX: 450)
            precondition(scene.triggerEasterEgg(.visitor(.sprite), context: ctx))
            for _ in 0..<45 { _ = scene.step(dt: 0.05, context: ctx) }
            var changed = ctx
            switch mode {
            case 0: changed.reduceMotion = true
            case 1: changed.isPointerInDockBand = true; changed.pointerSceneX = 510
            case 2: changed.interruptDuel = true
            case 3: changed.visitorsEnabled = false
            default: scene.changeHero(); changed.hasDuelArt = false
            }
            let frame = scene.step(dt: 0.05, context: changed)
            precondition(frame.snowballProjectileX == nil && frame.kittenPose == nil && frame.spiritPose == nil)
        }
    }

    static func checkVisitorRotation(_ assets: TheaterAssetCapabilities) {
        var ctx = TheaterContext(trackMinX: 200, trackMaxX: 900, snowmanX: 360, iconApprox: 50,
            catEnabled: false, visitorsEnabled: true, isActiveWindowNearDock: false,
            isPointerInDockBand: false, isMagnificationActive: false, pointerSceneX: nil, reduceMotion: false)
        let scene = DockTheaterController(capabilities: assets)
        scene.randomUnit = { 0.5 }
        func tick() -> TheaterFrameOutput { scene.step(dt: 0.05, context: ctx) }
        var observed: [VisitorKind] = []
        var rolledBall = false
        ctx.birdPerch = CGPoint(x: 54, y: 60)
        ctx.spritePerch = CGPoint(x: 955, y: 16)
        for _ in 0..<1200 {
            let frame = tick()
            precondition(!frame.isStriding && frame.catState == .peekIdle)
            if case .visitor(let kind) = frame.activeEgg {
                if observed.last != kind { observed.append(kind) }
                if frame.snowballProjectileX != nil {
                    rolledBall = true
                    precondition(kind == .penguin)
                }
                if kind == .bird { precondition(frame.eggX == 54 && frame.perchY == 60) }
                if kind == .sprite { precondition(frame.eggX == 955 && frame.perchY == 16) }
            } else {
                precondition(frame.snowballProjectileX == nil && !frame.eggVisible)
            }
        }
        precondition(rolledBall && observed.prefix(5) == [.snowman, .penguin, .bird, .sprite, .snowman])

        scene.updateCapabilities(TheaterAssetCapabilities(hasPenguin: true))
        var appearances = 0, lastVisible = false
        for _ in 0..<750 {
            let frame = tick()
            if frame.eggVisible {
                precondition(frame.activeEgg == .visitor(.penguin))
                if !lastVisible { appearances += 1 }
            }
            lastVisible = frame.eggVisible
        }
        precondition(appearances > 1)
        for _ in 0..<300 { if tick().eggVisible { break } }
        precondition(scene.activeEgg == .visitor(.penguin))
        scene.updateCapabilities(TheaterAssetCapabilities())
        let retired = tick()
        precondition(!retired.eggVisible && retired.snowballProjectileX == nil)

        scene.updateCapabilities(assets)
        ctx.visitRate = 0
        for _ in 0..<120 { precondition(!tick().eggVisible) }
        ctx.visitRate = 100
        ctx.busy = true
        for _ in 0..<120 { precondition(!tick().eggVisible) }
        ctx.busy = false
        ctx.reduceMotion = true
        let first = tick()
        precondition(first.eggVisible && first.activeEgg == .visitor(.snowman))
        for _ in 0..<120 { precondition(tick() == first) }
        ctx.visitorsEnabled = false
        precondition(!tick().eggVisible)
        ctx.reduceMotion = false
        for _ in 0..<300 { precondition(!tick().eggVisible) }
    }

    static func checkPetChanges(_ assets: TheaterAssetCapabilities) {
        var ctx = TheaterContext(trackMinX: 240, trackMaxX: 1020, snowmanX: 300, iconApprox: 50,
            catEnabled: true, visitorsEnabled: true, isActiveWindowNearDock: false,
            isPointerInDockBand: false, isMagnificationActive: false, pointerSceneX: nil, reduceMotion: false)
        let scene = DockTheaterController(capabilities: assets, initialCatX: 460)
        scene.randomUnit = { 0.5 }
        func tick() -> TheaterFrameOutput { scene.step(dt: 0.05, context: ctx) }
        precondition(scene.triggerEasterEgg(.visitor(.penguin), context: ctx))
        var returnedBall = false
        for _ in 0..<65 {
            let frame = tick()
            returnedBall = returnedBall || frame.events.ballPopBurstAtX != nil
        }
        precondition(returnedBall)
        let location = scene.catX
        scene.changeHero()
        precondition(scene.catX == location && tick().activeEgg == .visitor(.penguin))
        ctx.visitorsEnabled = false
        let withoutGuests = tick()
        precondition(!withoutGuests.eggVisible && withoutGuests.snowballProjectileX == nil)
        ctx.activity = 0
        for _ in 0..<900 {
            let out = tick()
            precondition(!out.eggVisible && out.catState == .peekIdle && out.catX == location)
        }
        ctx.pointerSceneX = location + 30
        for _ in 0..<20 { _ = tick() }
        precondition(tick().headTilt < -0.08)
        ctx.respond = false
        for _ in 0..<20 { _ = tick() }
        precondition(abs(tick().headTilt) < 0.001)
        ctx.trackMinX = 440
        ctx.trackMaxX = 465
        ctx.visitorsEnabled = true
        for _ in 0..<150 { precondition(!tick().eggVisible) }
        ctx.birdPerch = CGPoint(x: 100, y: 62)
        precondition(tick().activeEgg == .visitor(.bird))
        ctx.birdPerch = nil
        precondition(!tick().eggVisible)
        ctx.trackMaxX = 900
        ctx.activity = 50
        precondition(scene.triggerEasterEgg(.rollingYarn, context: ctx))
        scene.changeHero()
        precondition(scene.activeEgg == .none && scene.catState == .peekIdle)
        scene.updateCapabilities(TheaterAssetCapabilities(hasWalk: false, hasSleep: false))
        for _ in 0..<200 {
            let frame = tick()
            precondition(!frame.isStriding && frame.catState != .sleep)
        }
    }
}
