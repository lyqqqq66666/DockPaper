import CoreGraphics
import Foundation

struct TheaterAssetCapabilities: Equatable, Sendable {
    var hasPeek: Bool = true
    var hasBlink: Bool = false
    var hasWalk: Bool = false
    var hasSleep: Bool = false
    var hasSnowman: Bool = false
    var hasBird: Bool = false
    var hasPenguin: Bool = false
    var hasSprite: Bool = false

    func availableVisitors() -> [VisitorKind] {
        var list: [VisitorKind] = []
        if hasSnowman { list.append(.snowman) }
        if hasPenguin { list.append(.penguin) }
        if hasBird { list.append(.bird) }
        if hasSprite { list.append(.sprite) }
        return list
    }
}

enum CatTheaterState: Equatable, Sendable {
    case peekIdle
    case walk
    case playSnowman
    case chaseBall
    case sleep
    case curiousFollow
}

enum VisitorKind: String, Equatable, CaseIterable, Sendable {
    case snowman
    case bird
    case penguin
    case sprite
}

enum ActiveEasterEgg: Equatable, Sendable {
    case none
    case rollingSnowball
    case rollingYarn
    case visitor(VisitorKind)
}

struct TheaterContext: Equatable, Sendable {
    var trackMinX: CGFloat
    var trackMaxX: CGFloat
    var snowmanX: CGFloat
    var iconApprox: CGFloat
    var catEnabled: Bool
    var visitorsEnabled: Bool
    var isActiveWindowNearDock: Bool
    var isPointerInDockBand: Bool
    var isMagnificationActive: Bool
    var pointerSceneX: CGFloat?
    var reduceMotion: Bool
    var occludedSceneX: ClosedRange<CGFloat>? = nil

    // AppKit-free inputs for deterministic scheduling and headless tests.
    var activity: Double = 50
    var visitRate: Double = 60
    var respond: Bool = true
    var busy: Bool = false
    var heroScale: CGFloat = 1
    var birdPerch: CGPoint?
    var spritePerch: CGPoint?
    var manualPlay = false
    var hasDuelArt = false
    var interruptDuel = false

    // Reserve space for the full body and returning visitors on the unobstructed side.
    var stage: (range: ClosedRange<CGFloat>, sheltered: Bool) {
        let lo = min(trackMinX, trackMaxX), hi = max(trackMinX, trackMaxX)
        guard isActiveWindowNearDock else { return (lo...hi, false) }
        if let blocked = occludedSceneX {
            let left = min(hi, blocked.lowerBound - iconApprox)
            let right = max(lo, blocked.upperBound + iconApprox)
            if max(left - lo, hi - right) >= iconApprox * 1.8 {
                return left - lo >= hi - right ? (lo...left, false) : (right...hi, false)
            }
        }
        // A covered shelf only permits short, low movements.
        return (lo...min(hi, lo + iconApprox * 6), true)
    }

    static func clearance(icon: CGFloat, magnified: Bool) -> CGFloat {
        magnified ? max(118, icon * 2.6) : max(88, icon * 1.8)
    }

    var clearance: CGFloat {
        Self.clearance(icon: iconApprox, magnified: isMagnificationActive)
    }
}

// The atlas faces right for the kitten and left for the visiting spirit.
enum KittenPose: Int { case watch, surprise, crouch, shield, scoop, aim, throwPaw, grin }
enum SpiritPose: Int { case idle, gather, hold, windup, release, laugh, surprise, snowy }

struct TheaterEvents: Equatable, Sendable {
    var spawnedPawAtX: CGFloat? = nil
    var impact: CGPoint?
    var snowmanHitBurst: Bool = false
    var ballPopBurstAtX: CGFloat? = nil
    var perchDustAt: CGPoint? = nil
    var spawnedZzzAtX: CGFloat? = nil
}

struct TheaterFrameOutput: Equatable, Sendable {
    var catState: CatTheaterState
    var catX: CGFloat
    var catFacingRight: Bool
    var catHopOffsetY: CGFloat
    var catDuckOffsetY: CGFloat
    var catBreathOffsetY: CGFloat
    var catWalkFrameIndex: Int
    var isStriding: Bool = false
    var isBlinking: Bool
    var headTilt: CGFloat
    var activeEgg: ActiveEasterEgg
    var eggX: CGFloat
    var eggHopY: CGFloat
    var eggRotationRad: CGFloat
    var eggVisible: Bool
    var eggOpacity: CGFloat
    var perchY: CGFloat?
    var eggFacingRight: Bool
    var snowballProjectileX: CGFloat?
    var snowballProjectileY: CGFloat
    var wave = false
    var reply: CGFloat = 0
    var kittenPose: KittenPose? = nil
    var spiritPose: SpiritPose? = nil
    var events: TheaterEvents
}

/// Pure, testable idle theater state machine for the top-of-Dock winter scene.
final class DockTheaterController {
    private(set) var capabilities: TheaterAssetCapabilities
    private(set) var catState: CatTheaterState = .peekIdle
    private(set) var catX: CGFloat
    private(set) var catFacingRight: Bool = true
    private(set) var activeEgg: ActiveEasterEgg = .none

    // Sub-timers & motion state (snappy first act so launch immediately feels alive)
    private var stateElapsed: TimeInterval = 0
    private var stateDuration: TimeInterval = 3.2
    private var idleStreakTime: TimeInterval = 0
    private var walkTargetX: CGFloat = 0
    private var pawDistanceAccum: CGFloat = 0
    private var walkAnimPhase: CGFloat = 0
    private var breathPhase: CGFloat = 0
    private var blinkCooldown: TimeInterval = 4.2
    private var blinkRemaining: TimeInterval = 0
    private var catDuckOffsetY: CGFloat = 0
    private var catHopOffsetY: CGFloat = 0

    // Snowman interaction & wobble state
    private var playDidTap = false
    private var snowmanWobbleTime: TimeInterval = -1
    private var dueling = false
    private var dodges = false
    private var duelCooldown: TimeInterval = 0
    private var pairSelected = false
    private var prioritizeSprite = false


    // Low-frequency easter egg mutex timers (first egg arrives early for immediate charm)
    private var nextBallCooldown: TimeInterval = 21
    private var nextVisitorCooldown: TimeInterval = 3
    private var lastVisitor: VisitorKind?
    private var heroWasPresent = false
    private var visitStopX: CGFloat = 0
    private var visitSide: CGFloat = 1
    private var visitPerchY: CGFloat?
    private var eggOpacity: CGFloat = 1
    private var headTilt: CGFloat = 0
    private var eggX: CGFloat = 0
    private var eggVx: CGFloat = 0
    private var eggHopY: CGFloat = 0
    private var eggRotation: CGFloat = 0
    private var eggElapsed: TimeInterval = 0
    private var eggDuration: TimeInterval = 8.0
    private var eggFacingRight: Bool = false
    private var zzzCooldown: TimeInterval = 2.2
    private var avoidTarget: CGFloat?

    // Deterministic RNG hook for unit tests
    var randomUnit: () -> Double = { Double.random(in: 0.0...1.0) }

    init(capabilities: TheaterAssetCapabilities, initialCatX: CGFloat = 0) {
        self.capabilities = capabilities
        self.catX = initialCatX
    }

    func updateCapabilities(_ next: TheaterAssetCapabilities) {
        guard next != capabilities else { return }
        capabilities = next
        if catState == .walk && !next.hasWalk {
            enterState(.peekIdle)
        }
        if catState == .sleep && !next.hasSleep {
            enterState(.peekIdle)
        }
        if catState == .playSnowman && (!next.hasSnowman || !next.hasWalk) {
            enterState(.peekIdle)
        }
        if case .visitor(let kind) = activeEgg, !next.availableVisitors().contains(kind) {
            endAct()
        }
    }

    /// Retire a slot and its projectile together. The next visit always starts cleanly.
    private func endAct() {
        activeEgg = .none
        dueling = false
        visitPerchY = nil
        eggHopY = 0
        eggRotation = 0
        if catState == .playSnowman || catState == .chaseBall { enterState(.peekIdle) }
    }

    // Keep the safe X position and visitor order when a different pet takes over.
    func changeHero() {
        enterState(.peekIdle)
        if activeEgg == .rollingSnowball || activeEgg == .rollingYarn { endAct() }
        if dueling { endAct() }
        idleStreakTime = 0
        catHopOffsetY = 0
        headTilt = 0
        blinkRemaining = 0
        blinkCooldown = 3
        walkAnimPhase = 0
    }

    func finishPreview() {
        pairSelected = true
        prioritizeSprite = false
        endAct()
        enterState(.peekIdle)
        catHopOffsetY = 0
        nextVisitorCooldown = 5
        nextBallCooldown = max(8, nextBallCooldown)
        duelCooldown = 120 + 180 * randomUnit()
    }

    func notifyShake() {
        if dueling { endAct() }
        if catState == .sleep {
            enterState(.peekIdle)
        }
        catHopOffsetY = 5.0
        snowmanWobbleTime = 0
        if activeEgg == .rollingSnowball || activeEgg == .rollingYarn {
            endAct()
        }
    }

    /// Visitors and balls share one slot. Selection filters capabilities, not hero visibility.
    @discardableResult
    func triggerEasterEgg(_ egg: ActiveEasterEgg, context: TheaterContext) -> Bool {
        guard !context.reduceMotion, activeEgg == .none else { return false }
        let stage = context.stage
        let lo = stage.range.lowerBound, hi = stage.range.upperBound
        let icon = context.iconApprox
        switch egg {
        case .none:
            return false
        case .rollingSnowball, .rollingYarn:
            guard !stage.sheltered, context.catEnabled, context.activity > 0 else { return false }
            let fromRight = randomUnit() < 0.72
            eggX = fromRight ? hi : lo
            eggVx = fromRight ? -46 : 46
            eggFacingRight = !fromRight
            eggDuration = 12
            if capabilities.hasWalk { enterState(.chaseBall) }
        case .visitor(let kind):
            guard context.visitorsEnabled, context.visitRate > 0,
                  capabilities.availableVisitors().contains(kind) else { return false }
            let perch = kind == .bird ? context.birdPerch : kind == .sprite ? context.spritePerch : nil
            let separation = context.catEnabled ? icon * (0.5 + context.heroScale * 0.72) : 0
            let room = max(hi - catX, catX - lo)
            if kind == .sprite && context.hasDuelArt && context.catEnabled && catState == .peekIdle &&
                context.activity > 0 && duelCooldown <= 0 && !context.busy && !stage.sheltered &&
                !context.isPointerInDockBand && room >= icon * 2.6 && stage.range.contains(catX) {
                let distance = min(room, icon * 3.6)
                visitStopX = catX + (hi - catX >= distance ? distance : -distance)
                dueling = true
                dodges = randomUnit() < 0.6 && stage.range.contains(catX + (catX < visitStopX ? -icon : icon))
                duelCooldown = 120 + 180 * randomUnit()
            } else if let perch, !context.isActiveWindowNearDock, abs(perch.x - catX) >= separation {
                visitStopX = perch.x
                visitPerchY = perch.y
            } else if !context.catEnabled {
                visitStopX = (lo + hi) / 2
            } else {
                let left = catX - lo
                let right = hi - catX
                let snowmanSpot = kind == .snowman && abs(context.snowmanX - catX) < 2.9 * icon && context.snowmanX >= lo - icon &&
                    context.snowmanX <= hi && catX - context.snowmanX >= separation
                if snowmanSpot {
                    visitStopX = context.snowmanX
                } else {
                    guard max(left, right) >= separation else { return false }
                    let preferRight = context.manualPlay || kind == .penguin || kind == .sprite
                    let pickRight = preferRight ? right >= separation : left < separation
                    let distance = max(separation, icon * (kind == .penguin ? 2.4 : 1.6))
                    visitStopX = pickRight ? min(hi, catX + distance) : max(lo, catX - distance)
                }
            }
            visitSide = visitStopX >= catX ? 1 : -1
            eggX = visitStopX
            eggFacingRight = visitSide < 0
            eggDuration = dueling ? 7.2 : (kind == .snowman ? 7 : 6)
            playDidTap = false
            lastVisitor = kind
            if kind == .snowman && context.activity > 0 && context.catEnabled &&
                catState != .sleep && capabilities.hasWalk &&
                abs(catX - visitStopX) < icon * 3 {
                enterState(.playSnowman)
            }
        }
        activeEgg = egg
        eggOpacity = 1
        eggRotation = 0
        eggElapsed = 0
        return true
    }

    /// Advance in a stable round robin, even when a visitor is unchecked mid-turn.
    private func scheduleAct(dt: Double, context: TheaterContext, sheltered: Bool) {
        guard !context.busy, context.visitRate > 0 else { return }
        let rate = 0.25 + context.visitRate / 80
        let visitors = context.visitorsEnabled ? capabilities.availableVisitors() : []
        if !visitors.isEmpty { nextVisitorCooldown -= dt * rate }
        if context.catEnabled && context.activity > 0 { nextBallCooldown -= dt * rate }
        guard activeEgg == .none, catState != .walk else { return }
        if !sheltered && catState != .sleep && nextBallCooldown <= 0 &&
            context.trackMaxX - context.trackMinX > context.iconApprox * 1.8 &&
            context.catEnabled && context.activity > 0 {
            let ball: ActiveEasterEgg = randomUnit() < 0.65 ? .rollingSnowball : .rollingYarn
            _ = triggerEasterEgg(ball, context: context)
            nextBallCooldown = 35 + randomUnit() * 40
            nextVisitorCooldown = max(6, nextVisitorCooldown)
        } else if !visitors.isEmpty && nextVisitorCooldown <= 0 {
            let firstDuel = prioritizeSprite && duelCooldown <= 0 && catState == .peekIdle &&
                !context.isPointerInDockBand && !sheltered
            let next = lastVisitor.flatMap { visitors.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            let start = firstDuel ? (visitors.firstIndex(of: .sprite) ?? next) : next
            prioritizeSprite = false
            for offset in visitors.indices {
                let kind = visitors[(start + offset) % visitors.count]
                if triggerEasterEgg(.visitor(kind), context: context) { return }
            }
        }
    }

    func step(dt: TimeInterval, context: TheaterContext) -> TheaterFrameOutput {
        let clampedDt = max(0, min(dt, 0.1))
        let fdt = CGFloat(clampedDt)
        var events = TheaterEvents()
        let stage = context.stage
        let minX = stage.range.lowerBound, maxX = stage.range.upperBound
        var context = context
        context.trackMinX = minX
        context.trackMaxX = maxX
        let selected = context.hasDuelArt && context.catEnabled && context.visitorsEnabled &&
            capabilities.hasSprite && context.visitRate > 0 && context.activity > 0 && !context.reduceMotion
        if selected && !pairSelected && !dueling && !context.manualPlay {
            endAct()
            enterState(.peekIdle)
            duelCooldown = 0
            prioritizeSprite = true
            nextVisitorCooldown = 1.2
            nextBallCooldown = max(nextBallCooldown, 9)
        }
        if !selected { prioritizeSprite = false }
        pairSelected = selected
        switch activeEgg {
        case .visitor(let kind):
            let perch = kind == .bird ? context.birdPerch : kind == .sprite ? context.spritePerch : nil
            if !context.visitorsEnabled || context.visitRate <= 0 || context.reduceMotion {
                endAct()
            } else if visitPerchY != nil {
                if let perch, !context.isActiveWindowNearDock {
                    visitStopX = perch.x
                    visitPerchY = perch.y
                } else { endAct() }
            } else if visitStopX < minX - context.iconApprox || visitStopX > maxX ||
                (context.catEnabled && abs(catX - visitStopX) < context.iconApprox * 0.8 && !context.isPointerInDockBand) {
                endAct()
                nextVisitorCooldown = 1
            }
        case .rollingSnowball, .rollingYarn:
            if !context.catEnabled || context.activity <= 0 || context.visitRate <= 0 || context.reduceMotion || stage.sheltered {
                endAct()
            }
        case .none:
            break
        }
        if (!context.catEnabled || context.activity <= 0) && catState != .peekIdle { enterState(.peekIdle) }
        duelCooldown = max(0, duelCooldown - clampedDt)
        if dueling {
            let nearPlay = context.isPointerInDockBand && context.pointerSceneX.map {
                abs($0 - (catX + visitStopX) / 2) < abs(catX - visitStopX) / 2 + context.clearance + context.iconApprox
            } == true
            if nearPlay || stage.sheltered || !stage.range.contains(catX) || !stage.range.contains(visitStopX)
                || !context.hasDuelArt || !context.catEnabled || context.activity <= 0 || context.interruptDuel {
                endAct()
                nextVisitorCooldown = 4
            }
        }
        if context.catEnabled && !heroWasPresent, case .visitor = activeEgg,
           abs(visitStopX - catX) < context.iconApprox * (0.5 + context.heroScale * 0.72) {
            endAct()
            nextVisitorCooldown = 1
        }
        heroWasPresent = context.catEnabled
        if catX == 0 {
            catX = (minX + maxX) / 2
        } else if catX < minX || catX > maxX {
            catX = max(minX, min(maxX, catX))
        }

        // Duck smoothly when an active window approaches the Dock
        let targetDuck: CGFloat = stage.sheltered ? -1.2 : 0
        let duckLerp = CGFloat(1.0 - pow(0.08, clampedDt))
        catDuckOffsetY += (targetDuck - catDuckOffsetY) * duckLerp

        // Decay hop bounce
        if catHopOffsetY > 0.05 {
            catHopOffsetY = max(0, catHopOffsetY - fdt * 24.0)
        } else {
            catHopOffsetY = 0
        }

        // Breathing & blink
        var breathY: CGFloat = 0
        if !context.reduceMotion {
            let period: CGFloat = (catState == .sleep) ? 4.8 : 4.2
            breathPhase = (breathPhase + fdt).truncatingRemainder(dividingBy: period)
            breathY = (catState == .sleep ? 0.55 : 0.8) * sin(breathPhase * 2.0 * .pi / period)
        }
        if capabilities.hasBlink && context.catEnabled && !context.reduceMotion && catState != .sleep {
            if blinkRemaining > 0 {
                blinkRemaining -= clampedDt
                if blinkRemaining <= 0 {
                    blinkCooldown = 3.0 + randomUnit() * 4.0
                }
            } else {
                blinkCooldown -= clampedDt
                if blinkCooldown <= 0 {
                    blinkRemaining = 0.10 + randomUnit() * 0.05
                }
            }
        } else {
            blinkRemaining = 0
        }

        // Snowman damped wobble
        var snowmanRot: CGFloat = 0
        var snowmanBob: CGFloat = 0
        if snowmanWobbleTime >= 0 {
            snowmanWobbleTime += clampedDt
            if snowmanWobbleTime >= 0.52 {
                snowmanWobbleTime = -1
            } else {
                let t = CGFloat(snowmanWobbleTime)
                let decay = exp(-t * 5.6)
                snowmanRot = 0.18 * decay * sin(t * 24.0)
                snowmanBob = 2.6 * decay * abs(sin(t * 12.0))
            }
        }

        if context.reduceMotion {
            avoidTarget = nil
            catDuckOffsetY = 0
            catHopOffsetY = 0
            snowmanWobbleTime = -1
            if catState != .peekIdle {
                enterState(.peekIdle)
            }
            endAct()
            headTilt = 0
            // Reduced motion keeps a selected guest available as a still figure.
            let stillGuest = context.visitorsEnabled && context.visitRate > 0 && !stage.sheltered
                ? capabilities.availableVisitors().first : nil
            let stillSpacing = context.iconApprox * (0.6 + context.heroScale * 0.78)
            let stillX = !context.catEnabled ? (minX + maxX) / 2
                : (catX - minX > maxX - catX ? catX - stillSpacing : catX + stillSpacing)
            let available = stillGuest != nil && stage.range.contains(stillX)
            return TheaterFrameOutput(
                catState: catState,
                catX: catX,
                catFacingRight: catFacingRight,
                catHopOffsetY: catHopOffsetY,
                catDuckOffsetY: catDuckOffsetY,
                catBreathOffsetY: breathY,
                catWalkFrameIndex: 0,
                isBlinking: blinkRemaining > 0,
                headTilt: 0,
                activeEgg: stillGuest.map(ActiveEasterEgg.visitor) ?? .none,
                eggX: stillX,
                eggHopY: 0,
                eggRotationRad: 0,
                eggVisible: available,
                eggOpacity: 1,
                perchY: nil,
                eggFacingRight: false,
                snowballProjectileX: nil,
                snowballProjectileY: 0,
                events: events
            )
        }

        // Yield locally without replacing the interrupted action or resetting its clock.
        let previousX = catX
        var yielding = false
        if context.catEnabled, context.isPointerInDockBand, let px = context.pointerSceneX {
            let radius = context.clearance + context.iconApprox * 0.75 * context.heroScale
            if abs(catX - px) <= radius + 8 {
                yielding = true
                let right = px + radius + 4, left = px - radius - 4
                if avoidTarget.map({ !stage.range.contains($0) || abs($0 - px) < radius }) ?? true {
                    if right <= maxX && (catX >= px || left < minX) {
                        avoidTarget = right
                    } else if left >= minX {
                        avoidTarget = left
                    } else {
                        avoidTarget = nil // A short shelf has no escape route. Let the local mask cover it.
                    }
                }
                if let target = avoidTarget, stage.range.contains(target), capabilities.hasWalk {
                    let delta = target - catX
                    // Only walk calmly away on our chosen side; never dart across the pointer/bubble!
                    let crossesPointer = (catX < px && target > px) || (catX > px && target < px)
                    if !crossesPointer {
                        let speed: CGFloat = 116.0
                        let distance = min(abs(delta), speed * fdt)
                        if distance > 0 {
                            catFacingRight = delta > 0
                            catX += delta > 0 ? distance : -distance
                            walkAnimPhase += distance * 0.09
                        }
                    }
                }
            } else {
                avoidTarget = nil
            }
        } else {
            avoidTarget = nil
        }

        // Interrupt only the nearest actor. Passive icon protection remains independent.
        let px = context.pointerSceneX
        let heroDistance = context.catEnabled ? abs((px ?? .infinity) - catX) : CGFloat.infinity
        let guestDistance: CGFloat
        if case .visitor = activeEgg { guestDistance = abs((px ?? .infinity) - eggX) }
        else { guestDistance = .infinity }
        let nearby = context.respond && !context.isPointerInDockBand
        let lift = nearby && heroDistance <= guestDistance && heroDistance < context.iconApprox * 1.6
        let target: CGFloat = lift ? ((px ?? catX) < catX ? 0.095 : -0.095) : 0
        headTilt += (target - headTilt) * min(1, fdt * 9)

        if !yielding && !context.manualPlay { scheduleAct(dt: clampedDt, context: context, sheltered: stage.sheltered) }
        // Advance active easter egg
        var eggVisible = false
        var reply: CGFloat = 0
        var kittenPose: KittenPose?
        var spiritPose: SpiritPose?
        var ballX: CGFloat?
        var ballHeight: CGFloat = 0
        switch activeEgg {
        case .none:
            break
        case .rollingSnowball, .rollingYarn:
            eggVisible = true
            eggElapsed += clampedDt
            eggX += eggVx * fdt
            eggRotation += (-eggVx * fdt) / 9.0
            eggHopY = 0
            if eggElapsed > eggDuration || eggX < minX - 42 || eggX > maxX + 42 {
                activeEgg = .none
                if catState == .chaseBall { enterState(.peekIdle) }
            }
        case .visitor(let kind):
            eggVisible = true
            let old = eggElapsed
            if !yielding || catState != .playSnowman { eggElapsed += clampedDt }
            // Preserve the end of the snowman interaction while the pet gives way.
            if catState == .playSnowman && !playDidTap { eggElapsed = min(eggElapsed, 3) }
            let t = CGFloat(eggElapsed), remaining = CGFloat(eggDuration - eggElapsed)
            let entrance = max(0, 1 - t / 1.6)
            let exit = max(0, 1 - remaining / 1.4)
            let travel = entrance * entrance + exit * exit
            eggOpacity = max(0, min(1, t / 0.35, remaining / 0.45))
            eggX = visitStopX
            eggRotation = 0
            eggHopY = 0
            eggFacingRight = (visitSide < 0) != (exit > 0)
            let playing = context.catEnabled && context.activity > 0 && !yielding &&
                catState != .sleep && !context.interruptDuel
            func pulse(_ start: CGFloat, _ duration: CGFloat) -> CGFloat {
                let u = max(0, min(1, (t - start) / duration))
                return 4 * u * (1 - u)
            }
            if playing && !dueling && t > 0.45 && remaining > 0.75 {
                catFacingRight = eggX > catX
            }
            switch kind {
            case .snowman:
                // The snowman slides in, leans towards the hero and sends a
                // small ball along the ledge. The hero bats it back.
                let room = visitSide > 0 ? maxX - visitStopX : visitStopX - minX
                let retreat = playDidTap ? min(1, max(0, (t - 2.2) / 0.65)) : 0
                let slide = retreat * retreat * (3 - 2 * retreat) + 0.65 * travel
                eggX += visitSide * min(max(0, room), context.iconApprox * slide)
                eggOpacity = min(1, t / 0.85, remaining / 1.05)
                eggRotation = snowmanRot + visitSide * (0.16 * pulse(1, 0.72) - 0.21 * pulse(2.8, 0.6))
                eggHopY = snowmanBob + 3 * pulse(4.95, 0.5)
                if playing && playDidTap && t >= 2.85 && t < 5.1 {
                    let near = eggX - visitSide * context.iconApprox * 0.31
                    let far = catX + visitSide * context.iconApprox * context.heroScale * 0.42
                    let u = min(1, (t - 2.85) / 1.1, (5.1 - t) / 1.15)
                    ballX = near + (far - near) * u
                    ballHeight = 2 + (stage.sheltered ? 4 : 15) * 4 * u * (1 - u)
                    reply = pulse(3.7, 0.55)
                    if old < 3.95 && t >= 3.95 { events.ballPopBurstAtX = far }
                }
                if playing && playDidTap && old < 5.1 && t >= 5.1 {
                    snowmanWobbleTime = 0
                    events.snowmanHitBurst = true
                }
            case .penguin:
                let room = visitSide > 0 ? maxX - visitStopX : visitStopX - minX
                eggX += visitSide * max(0, min(room, context.iconApprox * 1.7)) * travel
                eggRotation = sin(t * 10) * (0.02 + 0.13 * travel)
                eggHopY = abs(sin(t * 10)) * travel * 3
                // The penguin nudges the ball towards the other actor, then
                // collects it on the way out. A lone penguin plays by itself.
                let icon = context.iconApprox
                let near = eggX - visitSide * 0.38 * icon
                let canReturn = context.catEnabled && context.activity > 0 &&
                    catState != .sleep && !yielding && (visitStopX - catX) * visitSide > icon
                let far = canReturn ? catX + visitSide * icon * context.heroScale * 0.42
                    : visitStopX - visitSide * icon * 0.92
                let pass = max(0, min(1, (t - 1.4) / 1.3, (4.25 - t) / 1.55))
                let ease = pass * pass * (3 - 2 * pass)
                if canReturn { reply = pulse(2.44, 0.56) }
                let ball = near + (far - near) * ease
                if stage.range.contains(ball) {
                    ballX = ball
                    ballHeight = 1.0 + sin(ease * .pi) * 4
                    if canReturn && context.hasDuelArt && (2.3..<3.4).contains(t) {
                        catFacingRight = visitSide > 0
                        kittenPose = t < 2.6 ? .watch : (t < 2.91 ? .throwPaw : .grin)
                    }
                    if canReturn && old < 2.7 && eggElapsed >= 2.7 {
                        catFacingRight = visitSide > 0
                        events.ballPopBurstAtX = ball
                    }
                }
            case .bird:
                eggHopY = travel * 23 + 2.8 * pow(max(0, sin(t * 5)), 3)
                eggRotation = sin(t * 6) * 0.065
                if playing {
                    reply = pulse(1.82, 0.6) + pulse(3.52, 0.55)
                    let flutter = pulse(2.08, 1.12) + pulse(3.8, 0.91)
                    eggHopY += flutter * context.iconApprox * 0.54
                    eggX -= visitSide * flutter * context.iconApprox * 0.48
                }
                if old < 1.6 && eggElapsed >= 1.6, let y = visitPerchY {
                    events.perchDustAt = CGPoint(x: eggX, y: y)
                }
            case .sprite where dueling:
                let icon = context.iconApprox
                catFacingRight = visitSide > 0
                headTilt = 0
                // Feet stay planted during the throws. The painted poses provide
                // the anticipation and follow-through, independent of display FPS.
                eggFacingRight = visitSide < 0
                eggHopY = -travel * 4
                switch t {
                case ..<0.9: spiritPose = .idle
                case ..<1.35: spiritPose = .gather
                case ..<1.75: spiritPose = .hold
                case ..<2: spiritPose = .windup
                case ..<2.38: spiritPose = .release
                case ..<2.8: spiritPose = .idle
                case ..<4: spiritPose = .laugh
                case ..<4.85: spiritPose = .idle
                case ..<5.5: spiritPose = .surprise
                case ..<6.6: spiritPose = .snowy
                default: spiritPose = .idle
                }
                switch t {
                case ..<1.9: kittenPose = .watch
                case ..<2.33: kittenPose = .surprise
                case ..<3.15: kittenPose = dodges ? .crouch : .shield
                case ..<3.72: kittenPose = .watch
                case ..<4.32: kittenPose = .scoop
                case ..<4.8: kittenPose = .aim
                case ..<5.14: kittenPose = .throwPaw
                case ..<5.5: kittenPose = .watch
                case ..<6.62: kittenPose = .grin
                default: kittenPose = .watch
                }
                let catHeight = icon * context.heroScale
                let firstTarget = dodges ? catX - visitSide * icon : catX
                let firstY = dodges ? 5.5 : catHeight * 0.47
                func toss(_ start: CGFloat, _ from: CGPoint, _ to: CGPoint, arc: CGFloat = 1.95) {
                    let u = (t - start) / 0.7
                    if u >= 0 && u < 1 {
                        ballX = from.x + (to.x - from.x) * u
                        ballHeight = from.y + (to.y - from.y) * u + icon * arc * u * (1 - u) - 5.5
                    }
                    if old < start + 0.7 && t >= start + 0.7 { events.impact = to }
                }
                toss(2, CGPoint(x: eggX - visitSide * icon * 0.23, y: icon * 0.32),
                     CGPoint(x: firstTarget, y: firstY), arc: dodges ? 4.25 * context.heroScale : 1.95)
                toss(4.8, CGPoint(x: catX + visitSide * catHeight * 0.48, y: catHeight * 0.3),
                     CGPoint(x: eggX, y: icon * 0.55))
            case .sprite:
                eggHopY = travel * 4 + max(0, sin(t * 4)) * 3.5
                eggRotation = sin(t * 2.6) * 0.06
                if playing {
                    reply = pulse(1.7, 0.6) + pulse(3.44, 0.62)
                    eggHopY += 10 * (pulse(1.18, 0.55) + pulse(2.88, 0.55))
                    if visitPerchY == nil && !stage.sheltered && t >= 1.1 && t < 4.55 {
                        let u = min(1, (t - 1.1) / 0.92, (4.55 - t) / 0.8)
                        let near = eggX - visitSide * context.iconApprox * 0.2
                        let far = catX + visitSide * context.iconApprox * 0.45
                        ballX = near + (far - near) * u
                        ballHeight = 5 + 24 * 4 * u * (1 - u)
                    }
                }
            }
            if !dueling && nearby && guestDistance < heroDistance && guestDistance < context.iconApprox * 1.6 {
                eggFacingRight = (px ?? eggX) > eggX
                eggHopY += 1.8
            }
            if eggElapsed >= eggDuration {
                kittenPose = nil
                spiritPose = nil
                endAct()
                nextVisitorCooldown = 4 + randomUnit() * 5
            }
        }

        // Cat state machine step
        if context.catEnabled && context.activity > 0 && !yielding {
            let idleRate = 0.25 + context.activity * 0.015
            stateElapsed += clampedDt * (catState == .peekIdle ? idleRate : 1)
            idleStreakTime += clampedDt * idleRate

            switch catState {
            case .peekIdle:
                if !context.busy && activeEgg == .none && stateElapsed >= stateDuration {
                    chooseNextIdleState(minX: minX, maxX: maxX)
                }

            case .walk:
                let speed: CGFloat = 18.0
                walkTargetX = max(minX, min(maxX, walkTargetX))
                let dx = walkTargetX - catX
                if abs(dx) <= 2.0 {
                    catX = walkTargetX
                    enterState(.peekIdle)
                } else {
                    let stepDist = min(abs(dx), speed * fdt)
                    let dir: CGFloat = dx >= 0 ? 1 : -1
                    catX += dir * stepDist
                    catFacingRight = dir > 0
                    walkAnimPhase += stepDist * 0.22
                    pawDistanceAccum += stepDist
                    if pawDistanceAccum >= 14.0 {
                        pawDistanceAccum -= 14.0
                        events.spawnedPawAtX = catX
                    }
                }

            case .playSnowman:
                let interactX = max(minX, min(maxX, visitStopX - visitSide * context.iconApprox * (0.46 + context.heroScale * 0.62)))
                if !playDidTap {
                    let dx = interactX - catX
                    if abs(dx) > 3.0 && capabilities.hasWalk {
                        let stepDist = min(abs(dx), 32.0 * fdt)
                        let dir: CGFloat = dx >= 0 ? 1 : -1
                        catX += dir * stepDist
                        catFacingRight = dir > 0
                        walkAnimPhase += stepDist * 0.22
                    } else if stateElapsed >= 0.6 {
                        playDidTap = true
                        catFacingRight = visitSide > 0
                        snowmanWobbleTime = 0
                        events.snowmanHitBurst = true
                        stateElapsed = 0
                        stateDuration = 1.6
                    }
                } else if stateElapsed >= stateDuration {
                    enterState(.peekIdle)
                }

            case .chaseBall:
                if activeEgg == .rollingSnowball || activeEgg == .rollingYarn {
                    let dx = eggX - catX
                    let speed: CGFloat = 36.0
                    let stepDist = min(abs(dx), speed * fdt)
                    let dir: CGFloat = dx >= 0 ? 1 : -1
                    catX = max(minX, min(maxX, catX + dir * stepDist))
                    catFacingRight = dir > 0
                    walkAnimPhase += stepDist * 0.28
                    if abs(catX - eggX) <= 18.0 {
                        events.ballPopBurstAtX = eggX
                        catHopOffsetY = 4.5
                        activeEgg = .none
                        enterState(.peekIdle)
                    }
                } else {
                    enterState(.peekIdle)
                }

            case .sleep:
                zzzCooldown -= clampedDt
                if zzzCooldown <= 0 {
                    events.spawnedZzzAtX = catX + (catFacingRight ? 10 : -10)
                    zzzCooldown = 2.2
                }
                if stateElapsed >= stateDuration {
                    idleStreakTime = 0
                    enterState(.peekIdle)
                }

            case .curiousFollow:
                break
            }
        }

        if !yielding && catState == .playSnowman && playDidTap && stateElapsed < 0.55 {
            reply = sin(.pi * CGFloat(stateElapsed) / 0.55)
        }
        if reply > 0.1 && context.hasDuelArt { kittenPose = .throwPaw }
        if context.hasDuelArt && !yielding && catState == .playSnowman && playDidTap {
            kittenPose = stateElapsed < 0.27 ? .throwPaw : (stateElapsed < 0.85 ? .grin : .watch)
        }
        let striding = capabilities.hasWalk && abs(catX - previousX) > 0.001
        return TheaterFrameOutput(
            catState: yielding && (striding || catState != .sleep) ? .curiousFollow : catState,
            catX: catX,
            catFacingRight: catFacingRight,
            catHopOffsetY: catHopOffsetY,
            catDuckOffsetY: catDuckOffsetY,
            catBreathOffsetY: kittenPose == nil ? breathY + abs(headTilt) * 20 : breathY,
            catWalkFrameIndex: Int(walkAnimPhase) % 4,
            isStriding: striding,
            isBlinking: blinkRemaining > 0,
            headTilt: kittenPose == nil ? headTilt : 0,
            activeEgg: activeEgg,
            eggX: eggX,
            eggHopY: eggHopY,
            eggRotationRad: eggRotation,
            eggVisible: eggVisible && activeEgg != .none,
            eggOpacity: eggOpacity,
            perchY: visitPerchY,
            eggFacingRight: eggFacingRight,
            snowballProjectileX: activeEgg == .none ? nil : ballX,
            snowballProjectileY: ballHeight,
            wave: reply > 0.12, reply: reply,
            kittenPose: kittenPose, spiritPose: spiritPose,
            events: events
        )
    }

    private func chooseNextIdleState(minX: CGFloat, maxX: CGFloat) {
        if capabilities.hasSleep && idleStreakTime >= 75.0 {
            enterState(.sleep)
            return
        }

        let r = randomUnit()
        if r < 0.40 {
            enterState(.peekIdle)
        } else if r < 0.65 && capabilities.hasWalk && maxX - minX > 30 {
            walkTargetX = minX + CGFloat(randomUnit()) * (maxX - minX)
            enterState(.walk)
        } else if capabilities.hasSleep {
            enterState(.sleep)
        } else {
            enterState(.peekIdle)
        }
    }

    private func enterState(_ next: CatTheaterState) {
        catState = next
        stateElapsed = 0
        switch next {
        case .peekIdle:
            stateDuration = 6.0 + randomUnit() * 8.0
        case .walk:
            pawDistanceAccum = 0
            stateDuration = 20.0
        case .playSnowman:
            playDidTap = false
            stateDuration = 6.0
        case .chaseBall:
            stateDuration = 8.0
        case .sleep:
            zzzCooldown = 1.4
            stateDuration = 18.0 + randomUnit() * 17.0
        case .curiousFollow:
            idleStreakTime = 0
            stateDuration = 999.0
        }
    }
}
