import AppKit
import CoreGraphics
import SpriteKit

/// Procedural textures cached once at startup (zero per-frame allocations)
@MainActor
enum ProceduralTextures {
    /// A tiny gradient stretched across the shelf, shaded on the glass side only.
    static let driftShading: SKTexture = {
        let bytes: [UInt8] = [
            183, 204, 232, 255, 207, 226, 244, 255,
            224, 238, 253, 255, 234, 244, 255, 255,
            242, 248, 255, 255, 247, 251, 255, 255,
            252, 254, 255, 255, 255, 255, 255, 255
        ]
        let texture = SKTexture(data: Data(bytes), size: CGSize(width: 1, height: 8))
        texture.filteringMode = .linear
        return texture
    }()

    /// Crisp near-layer bokeh snowflake
    static let softFlake: SKTexture = makeRadialTexture(
        pixelSize: 32,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.96),
            CGColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 0.52),
            CGColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 0.0)
        ],
        locations: [0.0, 0.42, 1.0]
    )

    /// Softer distant defocused snowflake
    static let farFlake: SKTexture = makeRadialTexture(
        pixelSize: 24,
        colors: [
            CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.68),
            CGColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 0.24),
            CGColor(red: 0.90, green: 0.95, blue: 1.0, alpha: 0.0)
        ],
        locations: [0.0, 0.5, 1.0]
    )

    /// Golden warm pine light halo
    static let warmGlow: SKTexture = makeRadialTexture(
        pixelSize: 192,
        colors: [
            CGColor(red: 1.0, green: 0.85, blue: 0.48, alpha: 0.62),
            CGColor(red: 1.0, green: 0.76, blue: 0.35, alpha: 0.16),
            CGColor(red: 1.0, green: 0.72, blue: 0.30, alpha: 0.0)
        ],
        locations: [0.0, 0.48, 1.0]
    )

    /// Subtle pale blue-gray fading cat paw print (~24x20 aspect at @2x)
    static let pawPrint: SKTexture = {
        let width = 48
        let height = 40
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return softFlake
        }

        ctx.setFillColor(CGColor(red: 0.78, green: 0.84, blue: 0.92, alpha: 0.68))

        // Main soft oval palm pad
        ctx.fillEllipse(in: CGRect(x: 14, y: 6, width: 20, height: 15))
        // Four gentle toe beans
        ctx.fillEllipse(in: CGRect(x: 7, y: 19, width: 8, height: 9.5))
        ctx.fillEllipse(in: CGRect(x: 16, y: 25, width: 7.5, height: 10))
        ctx.fillEllipse(in: CGRect(x: 24.5, y: 25, width: 7.5, height: 10))
        ctx.fillEllipse(in: CGRect(x: 33, y: 19, width: 8, height: 9.5))

        guard let cgImage = ctx.makeImage() else {
            return softFlake
        }
        return SKTexture(cgImage: cgImage)
    }()

    /// Soft 2.5D-shaded miniature snowball for theater rolling/recoil
    static let snowball: SKTexture = makeRadialTexture(
        pixelSize: 48,
        colors: [
            CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
            CGColor(red: 0.93, green: 0.96, blue: 1.0, alpha: 0.96),
            CGColor(red: 0.78, green: 0.86, blue: 0.96, alpha: 0.85),
            CGColor(red: 0.78, green: 0.86, blue: 0.96, alpha: 0.0)
        ],
        locations: [0.0, 0.55, 0.86, 1.0]
    )

    /// Delicate 4-point twinkling star flake (~6% of ambient snowfall)
    static let starFlake: SKTexture = {
        let size = 32
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return softFlake
        }
        let c = CGFloat(size) * 0.5
        let path = CGMutablePath()
        let outer: CGFloat = 13.5
        let inner: CGFloat = 3.0
        path.move(to: CGPoint(x: c, y: c + outer))
        path.addQuadCurve(to: CGPoint(x: c + outer, y: c), control: CGPoint(x: c + inner, y: c + inner))
        path.addQuadCurve(to: CGPoint(x: c, y: c - outer), control: CGPoint(x: c + inner, y: c - inner))
        path.addQuadCurve(to: CGPoint(x: c - outer, y: c), control: CGPoint(x: c - inner, y: c - inner))
        path.addQuadCurve(to: CGPoint(x: c, y: c + outer), control: CGPoint(x: c - inner, y: c + inner))
        path.closeSubpath()

        ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.95))
        ctx.addPath(path)
        ctx.fillPath()

        guard let cgImage = ctx.makeImage() else { return softFlake }
        return SKTexture(cgImage: cgImage)
    }()

    /// Soft cold blue-gray contact shadow ellipse for grounding characters on snow
    static let contactShadow: SKTexture = {
        let width = 96
        let height = 28
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        let gradient = CGGradient(
            colorsSpace: space,
            colors: [
                CGColor(red: 0.36, green: 0.46, blue: 0.62, alpha: 0.42),
                CGColor(red: 0.42, green: 0.52, blue: 0.68, alpha: 0.16),
                CGColor(red: 0.42, green: 0.52, blue: 0.68, alpha: 0.0)
            ] as CFArray,
            locations: [0.0, 0.55, 1.0]
        ) else {
            return softFlake
        }
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(width) * 0.5, y: CGFloat(height) * 0.5)
        ctx.scaleBy(x: 1.0, y: CGFloat(height) / CGFloat(width))
        ctx.drawRadialGradient(
            gradient,
            startCenter: .zero,
            startRadius: 0,
            endCenter: .zero,
            endRadius: CGFloat(width) * 0.5,
            options: []
        )
        ctx.restoreGState()
        guard let cgImage = ctx.makeImage() else { return softFlake }
        return SKTexture(cgImage: cgImage)
    }()

    /// Crisp tiny floating "z" glyph for cat sleep state
    static let zzzGlyph: SKTexture = {
        let width = 36
        let height = 36
        let img = NSImage(size: NSSize(width: width, height: height))
        img.lockFocus()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: NSColor(calibratedRed: 0.88, green: 0.93, blue: 1.0, alpha: 0.95)
        ]
        let str = NSAttributedString(string: "z", attributes: attrs)
        let sz = str.size()
        str.draw(at: NSPoint(x: (CGFloat(width) - sz.width) * 0.5, y: (CGFloat(height) - sz.height) * 0.5))
        img.unlockFocus()
        return SKTexture(image: img)
    }()

    private static func makeRadialTexture(
        pixelSize: Int,
        colors: [CGColor],
        locations: [CGFloat]
    ) -> SKTexture {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelSize,
            height: pixelSize,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        let gradient = CGGradient(
            colorsSpace: space,
            colors: colors as CFArray,
            locations: locations
        ) else {
            return SKTexture()
        }

        let center = CGPoint(x: CGFloat(pixelSize) * 0.5, y: CGFloat(pixelSize) * 0.5)
        ctx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: CGFloat(pixelSize) * 0.5,
            options: []
        )

        guard let cgImage = ctx.makeImage() else {
            return SKTexture()
        }
        return SKTexture(cgImage: cgImage)
    }
}

/// 1D heightmap simulating thin, soft snow accumulating on top of the Dock,
/// supporting frame-rate-independent accumulation, segment sweeping, and non-raising shake shedding.
final class SnowHeightmap {
    let binCount: Int
    private(set) var bins: [CGFloat]
    private(set) var meltFactors: [CGFloat]
    private var recoverTo: [CGFloat]
    private(set) var isRecovering = false
    private(set) var isDirty = true

    // The estimator deliberately overstates a crowded Dock's width. Keep the snow
    // inside its probable glass corners and use that same span for physics.
    var estimatedShoulderPadding: CGFloat = 0
    private let cutThreshold: CGFloat = 0.85
    private lazy var settledHeights = (0..<binCount).map { settledHeight(at: CGFloat($0) / CGFloat(binCount - 1)) }
    private var accumulateElapsed: TimeInterval = 0
    private let accumulateInterval: TimeInterval = 0.75

    init(binCount: Int = 64) {
        self.binCount = max(8, binCount)
        self.bins = Array(repeating: 0, count: self.binCount)
        self.meltFactors = Array(repeating: 0, count: self.binCount)
        self.recoverTo = Array(repeating: 0, count: self.binCount)
        refill(level: 0.76)
    }

    private(set) var hasActiveMelt = false

    /// Updates visual-only local melt factors (`0...1`) without ever modifying accumulated `bins`.
    func updateMelt(
        dt: TimeInterval,
        pointerLocalX: CGFloat?,
        width: CGFloat,
        radiusCore: CGFloat,
        radiusOuter: CGFloat,
        active: Bool
    ) {
        guard dt > 0, width > 1, active || hasActiveMelt else { return }
        // Clear the icon core on the first frame. Soften only the shoulders and the return.
        let fadeInAlpha = CGFloat(1.0 - exp(-dt / 0.016))
        let fadeOutAlpha = CGFloat(1.0 - exp(-dt / 0.055))
        let rCore = max(8, radiusCore)
        let rOuter = max(rCore + 12, radiusOuter)
        let inset = cornerInset(forWidth: width)
        let step = (width - 2 * inset) / CGFloat(binCount - 1)
        var changed = false
        hasActiveMelt = false
        for i in 0..<binCount {
            let x = inset + CGFloat(i) * step
            let target: CGFloat
            if active, let px = pointerLocalX {
                let d = abs(x - px)
                if d <= rCore {
                    target = 1.0
                } else if d < rOuter {
                    let frac = (d - rCore) / (rOuter - rCore)
                    target = 0.5 * (1.0 + cos(.pi * frac))
                } else {
                    target = 0.0
                }
            } else {
                target = 0.0
            }

            let current = meltFactors[i]
            if target > current {
                let next = target == 1 ? 1 : min(1.0, current + (target - current) * fadeInAlpha)
                let snapped = next > 0.996 ? 1.0 : next
                if abs(snapped - current) > 0.001 {
                    meltFactors[i] = snapped
                    changed = true
                }
            } else if target < current {
                let next = max(target, current + (target - current) * fadeOutAlpha)
                let snapped = next - target < 0.004 ? target : next
                if snapped != current {
                    meltFactors[i] = snapped
                    changed = true
                }
            }
            if meltFactors[i] > 0 { hasActiveMelt = true }
        }

        if changed {
            isDirty = true
        }
    }

    func resetMelt() {
        hasActiveMelt = false
        for i in 0..<binCount {
            meltFactors[i] = 0
        }
        isDirty = true
    }

    func meltFactor(atLocalX localX: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 1, binCount >= 2 else { return 0 }
        let inset = cornerInset(forWidth: width)
        let t = max(0, min(1, (localX - inset) / (width - 2 * inset)))
        let scaled = t * CGFloat(binCount - 1)
        let lo = Int(floor(scaled))
        let hi = min(binCount - 1, lo + 1)
        let frac = scaled - CGFloat(lo)
        return meltFactors[lo] * (1.0 - frac) + meltFactors[hi] * frac
    }

    func cornerInset(forWidth width: CGFloat) -> CGFloat {
        // Tuck ends snugly inside the rounded Dock glass shoulders (never poke past Finder / Trash corners)
        min(width * 0.22, min(20, max(12, width * 0.022)) + estimatedShoulderPadding)
    }

    private func shoulderDroop(_ t: CGFloat) -> CGFloat {
        let edgeDist = min(t, 1.0 - t)
        if edgeDist < 0.035 {
            let k = 1.0 - edgeDist / 0.035
            return -1.15 * k * k
        }
        return 0
    }

    /// Returns the actual snow crest height above `baseY` at `localX` (Dock-local coordinates).
    func surfaceHeight(
        atLocalX localX: CGFloat,
        width: CGFloat,
        maxThickness: CGFloat = 12.5,
        includeMelt: Bool = false
    ) -> CGFloat {
        guard width > 1, binCount >= 2 else { return 0 }
        let inset = cornerInset(forWidth: width)
        let usableWidth = width - inset * 2
        let t = max(0, min(1, (localX - inset) / usableWidth))
        let scaled = t * CGFloat(binCount - 1)
        let lo = Int(floor(scaled))
        let hi = min(binCount - 1, lo + 1)
        let frac = scaled - CGFloat(lo)
        let binVal = bins[lo] * (1.0 - frac) + bins[hi] * frac
        let meltMult = includeMelt ? max(0, 1 - meltFactor(atLocalX: localX, width: width) / cutThreshold) : 1
        return shoulderDroop(t) + binVal * maxThickness * meltMult
    }

    // Preserve a few small drifts after the shelf reaches equilibrium. Capping
    // every bin to one arc turns the entire edge into a ruler over time.
    private func settledHeight(at t: CGFloat) -> CGFloat {
        let broad = 0.68 + 0.10 * sin(t * 19.0) + 0.06 * cos(t * 36.0)
        let ripple = 0.08 * sin(t * 63.0 + 0.7) + 0.05 * cos(t * 112.0) + 0.04 * sin(t * 153.0)
        return min(0.85, broad + ripple) * edgeFadeFactor(at: t)
    }

    func refill(level: CGFloat = 0.76) {
        isRecovering = false
        for i in 0..<binCount {
            recoverTo[i] = 0
            bins[i] = max(0, min(1, level)) * settledHeights[i]
        }
        isDirty = true
    }

    /// Real-time accumulation independent of 30 vs 60 fps (0.75s equivalent cadence)
    func accumulate(dt: TimeInterval, snowLevel: Double) {
        guard snowLevel > 5, dt > 0 else {
            if snowLevel <= 5 { accumulateElapsed = 0 }
            return
        }

        accumulateElapsed += dt
        let growth = CGFloat(snowLevel / 100.0) * 0.012
        var changed = false
        var steps = 0

        while accumulateElapsed + 1e-9 >= accumulateInterval && steps < 4 {
            accumulateElapsed = max(0, accumulateElapsed - accumulateInterval)
            steps += 1
            for i in 0..<binCount {
                let cap = settledHeights[i]
                if bins[i] < cap {
                    bins[i] = min(cap, bins[i] + growth)
                    changed = true
                }
            }
        }
        if steps == 4 {
            accumulateElapsed = min(accumulateElapsed, accumulateInterval)
        }
        if changed { isDirty = true }
    }

    /// Sweeps snow along the horizontal segment `[fromX, toX]` in Dock-local points (`0...width`).
    /// Radius adapts between `32...48 pt` so fast swipes never skip bins. Returns amount dislodged.
    func sweep(fromX: CGFloat, toX: CGFloat, width: CGFloat, velocityX: CGFloat) -> CGFloat {
        guard width > 1, binCount >= 2 else { return 0 }

        let segMinX = max(0, min(width, min(fromX, toX)))
        let segMaxX = max(0, min(width, max(fromX, toX)))

        let absVx = abs(velocityX)
        let speedFactor = min(1.0, absVx / 1000.0)
        let radiusPts: CGFloat = 32.0 + speedFactor * 16.0
        let power = min(0.32, max(0.008, (absVx / 1800.0) * 0.32))

        let inset = cornerInset(forWidth: width)
        let binStepX = (width - inset * 2) / CGFloat(binCount - 1)
        let minBin = max(0, Int(floor((segMinX - inset - radiusPts) / binStepX)))
        let maxBin = min(binCount - 1, Int(ceil((segMaxX - inset + radiusPts) / binStepX)))

        guard minBin <= maxBin else { return 0 }
        var removedTotal: CGFloat = 0
        for idx in minBin...maxBin {
            let binX = inset + CGFloat(idx) * binStepX
            let distToSegment: CGFloat
            if binX < segMinX {
                distToSegment = segMinX - binX
            } else if binX > segMaxX {
                distToSegment = binX - segMaxX
            } else {
                distToSegment = 0
            }

            guard distToSegment < radiusPts else { continue }
            let falloff = 1.0 - (distToSegment / radiusPts)
            // Keep a continuous, softly uneven white underlayer, even after
            // many overlapping trackpad events. Slow swipes cut less deeply.
            let baseFloor = settledHeights[idx] * (0.58 - 0.30 * speedFactor)
            let take = min(max(0, bins[idx] - baseFloor), power * falloff)
            if take > 0 {
                recoverTo[idx] = max(recoverTo[idx], bins[idx])
                isRecovering = true
                bins[idx] -= take
                removedTotal += take
            }
        }

        if removedTotal > 0 { isDirty = true }
        return removedTotal
    }

    /// Shakes snow down cleanly without ever raising any bin above its pre-shake height
    func shakeOff() {
        for i in 0..<binCount {
            let t = CGFloat(i) / CGFloat(max(1, binCount - 1))
            let edgeCap = edgeFadeFactor(at: t) * 0.16
            let reduced = min(bins[i], max(edgeCap, bins[i] * 0.56))
            if reduced < bins[i] {
                recoverTo[i] = max(recoverTo[i], bins[i])
                isRecovering = true
                bins[i] = reduced
            }
        }
        isDirty = true
    }

    /// Settle displaced powder independently of falling flakes. A deep swipe
    /// fills in within 2–4 seconds even when airborne snow is switched off.
    func settle(dt: TimeInterval) {
        guard dt > 0, isRecovering else { return }
        isRecovering = false
        for i in 0..<binCount where recoverTo[i] > 0 {
            if bins[i] < recoverTo[i] {
                bins[i] = min(recoverTo[i], bins[i] + CGFloat(dt) * 0.17)
                isDirty = true
            }
            if bins[i] >= recoverTo[i] { recoverTo[i] = 0 }
            else { isRecovering = true }
        }
    }

    func buildPath(width: CGFloat, baseY: CGFloat, maxThickness: CGFloat = 12.5) -> CGPath {
        isDirty = false
        return shelfPath(width: width, baseY: baseY, maxThickness: maxThickness, lip: nil)
    }

    func buildFrontLipPath(width: CGFloat, baseY: CGFloat, maxThickness: CGFloat = 12.5, lipHeight: CGFloat = 2.6) -> CGPath {
        shelfPath(width: width, baseY: baseY, maxThickness: maxThickness, lip: lipHeight)
    }

    // Both layers share the same quadratic crest, with softened ends that
    // pinch closed on each side of the magnified icons. No horizontal stroke.
    private func shelfPath(width: CGFloat, baseY: CGFloat, maxThickness: CGFloat, lip: CGFloat?) -> CGPath {
        let path = CGMutablePath()
        guard width > 1 else { return path }
        let inset = cornerInset(forWidth: width)
        let step = (width - 2 * inset) / CGFloat(binCount - 1)
        var i = 0
        while i < binCount {
            while i < binCount && meltFactors[i] >= cutThreshold { i += 1 }
            let first = i
            while i < binCount && meltFactors[i] < cutThreshold { i += 1 }
            let last = i - 1
            guard last - first >= 2 else { continue }

            func point(_ j: Int, underside: Bool) -> CGPoint {
                let t = CGFloat(j) / CGFloat(binCount - 1)
                let x = inset + CGFloat(j) * step
                let base = baseY + shoulderDroop(t)
                if j == first || j == last { return CGPoint(x: x, y: base) }
                let fade = max(0, 1 - meltFactors[j] / cutThreshold)
                let thickness = bins[j] * maxThickness
                let crest = base + thickness * fade
                if !underside { return CGPoint(x: x, y: crest) }
                if let lip {
                    return CGPoint(x: x, y: crest - min(lip, thickness * 0.65) * fade)
                }
                return CGPoint(x: x, y: base - (0.65 + 0.3 * sin(t * 45)) * fade)
            }

            path.move(to: point(first, underside: false))
            for direction in [1, -1] {
                let lower = direction < 0
                let start = lower ? last : first
                let end = lower ? first : last
                for j in stride(from: start + direction, to: end, by: direction) {
                    let a = point(j, underside: lower)
                    let b = point(j + direction, underside: lower)
                    let target = j + direction == end ? b : CGPoint(x: (a.x+b.x)/2, y: (a.y+b.y)/2)
                    path.addQuadCurve(to: target, control: a)
                }
            }
            path.closeSubpath()
        }
        return path
    }

    private func edgeFadeFactor(at t: CGFloat) -> CGFloat {
        let distance = max(0, min(t, 1 - t))
        return sqrt(min(1, distance / 0.07))
    }
}

/// The pointer monitor follows a wider band than the visible Dock. Only enter
/// icon avoidance below the crest, or over an actual lift in the live frame.
/// Enabling the system magnification preference alone is not a lift.
enum SnowPointerZone {
    case outside, icon, crest, air

    static func at(_ p: CGPoint, resting: CGRect, live: CGRect) -> Self {
        guard resting.width > 40, live.width > 40, (live.minX...live.maxX).contains(p.x),
              p.y >= resting.minY - 4 else { return .outside }
        let lift = live.maxY - resting.maxY
        let iconLimit = lift > 6 ? live.maxY : resting.maxY - 3
        if p.y < iconLimit { return .icon }
        if p.y <= resting.maxY + 19 { return .crest }
        return .air
    }
}

/// Only a bounded trace of moves above the Dock is retained. No click or drag
/// is consumed. Shake and circle occupy separate bands and share a cooldown.
struct SnowGestures {
    enum Trigger: Equatable { case shake, spiral(CGPoint) }

    private var direction = 0
    private var firstTurn: TimeInterval?
    private var turningX: CGFloat?
    private var cooldown: TimeInterval = 0
    private var trace: [(point: CGPoint, time: TimeInterval)] = []

    mutating func reset() {
        direction = 0
        firstTurn = nil
        turningX = nil
        trace.removeAll(keepingCapacity: true)
    }

    mutating func move(_ p: CGPoint, zone: SnowPointerZone, velocity: CGFloat, time: TimeInterval,
                       sensitivity: Double, shake: Bool, spiral: Bool) -> Trigger? {
        guard time >= cooldown else { return nil }
        let amount = max(0, min(1, sensitivity / 100))
        let trigger: Trigger
        if zone == .crest && shake {
            trace.removeAll(keepingCapacity: true)
            guard abs(velocity) > CGFloat(900 - 500 * amount) else { return nil }
            let sign = velocity > 0 ? 1 : -1
            if direction == 0 {
                direction = sign
                turningX = p.x
                return nil
            }
            guard sign != direction else { return nil }
            // Count the *next* reversal after a meaningful return stroke.
            if let last = firstTurn, let x = turningX, time - last < 0.24 + 0.26 * amount {
                guard abs(p.x - x) >= CGFloat(24 - 12 * amount) else { return nil }
                trigger = .shake
            } else {
                firstTurn = time
                direction = sign
                turningX = p.x
                return nil
            }
        } else if zone == .air && spiral {
            direction = 0
            firstTurn = nil
            if let last = trace.last {
                let dt = time - last.time
                if dt > 0.19 { trace.removeAll(keepingCapacity: true) }
                else if dt < 0.009 || hypot(p.x - last.point.x, p.y - last.point.y) < 2 { return nil }
            }
            trace.append((p, time))
            if trace.count > 112 { trace.removeFirst() }
            guard let center = circle(ending: p, time: time, amount: amount) else { return nil }
            trigger = .spiral(center)
        } else {
            reset()
            return nil
        }
        reset()
        cooldown = time + 1.8
        return trigger
    }

    private func circle(ending p: CGPoint, time: TimeInterval, amount: Double) -> CGPoint? {
        guard trace.count >= 9 else { return nil }
        // Test closed suffixes so the pointer's approach is never part of the
        // circle. Check both the aspect ratio and the winding around its centre.
        var minX = p.x, maxX = p.x, minY = p.y, maxY = p.y
        for i in trace.indices.reversed() {
            let q = trace[i].point
            let elapsed = time - trace[i].time
            if elapsed > 0.75 + amount * 0.6 { break }
            minX = min(minX, q.x)
            maxX = max(maxX, q.x)
            minY = min(minY, q.y)
            maxY = max(maxY, q.y)
            let w = maxX - minX, h = maxY - minY
            let diameter = min(w, h)
            if max(w,h) > 120 { break }
            guard trace.count - i >= 9, elapsed > 0.1, diameter > CGFloat(38 - 18 * amount),
                  diameter > 0.60 * max(w,h),
                  hypot(q.x - p.x, q.y - p.y) < diameter * CGFloat(0.16 + amount * 0.2) else { continue }
            let center = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
            var angle: CGFloat = 0
            var previous = q
            for entry in trace[i...] {
                let a = CGPoint(x: previous.x - center.x, y: previous.y - center.y)
                let b = CGPoint(x: entry.point.x - center.x, y: entry.point.y - center.y)
                guard hypot(b.x, b.y) > diameter * 0.22 else { return nil }
                angle += atan2(a.x * b.y - a.y * b.x, a.x * b.x + a.y * b.y)
                previous = entry.point
            }
            if abs(angle) > 1.72 * .pi { return center }
        }
        return nil
    }
}
