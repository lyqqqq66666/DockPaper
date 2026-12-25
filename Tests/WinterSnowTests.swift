import CoreGraphics
import Foundation

// swiftc -O Sources/{SnowPhysics,GroundSnow}.swift Tests/WinterSnowTests.swift -o /tmp/test-winter && /tmp/test-winter
@main
enum WinterSnowTests {
    static func main() {
        checkGround()
        checkZonesAndGestures()
        checkSweepRecovery()
        checkSettledProfile()
        for fps in [15, 30, 60, 120, 240] {
            for width: CGFloat in [260, 680, 1496, 2140] {
                for x: CGFloat in [74, width / 2, width - 74] {
                    checkMelt(width: width, x: x, fps: fps)
                }
            }
        }
        print("Winter snow geometry, accumulation and melt checks passed.")
    }

    private static func checkGround() {
        for (measured, y) in [(false, 4.0), (true, 10.0), (true, 8.0), (true, 7.0), (true, 6.0), (false, 0.0)] {
            for gap: CGFloat in [8, 40, 280] {
                let dock = CGRect(x: gap, y: y, width: 1512 - 2 * gap, height: 54)
                let ground = GroundSnow(width: 1512, dock: dock, precise: measured, leftGap: gap, rightGap: gap)
                let rim = ground.path(from: 0, to: 1512)
                if y == 0 || y == 6 {
                    precondition(rim.isEmpty)
                } else {
                    for phase in stride(from: 0.0, to: 6.29, by: 0.25) {
                        let wave = ground.path(from: 0, to: 1512, phase: CGFloat(phase))
                        precondition(wave.boundingBoxOfPath.maxY <= ground.clearance + 0.001)
                    }
                    let frame = rim.boundingBoxOfPath
                    precondition(frame.minX == 0 && frame.maxX == 1512 && frame.minY == 0)
                    precondition(frame.maxY <= min(ground.clearance, y) + 0.001)
                    precondition(ground.rimHeight(at: 756) < ground.rimHeight(at: ground.left))
                }
                for x in stride(from: dock.minX, through: dock.maxX, by: 1) {
                    precondition(ground.bankHeight(at: x) == 0)
                }
                if gap > 28 {
                    let left = ground.path(from: max(0, ground.left - 128), to: ground.left, bank: true)
                    let right = ground.path(from: ground.right, to: min(ground.width, ground.right + 128), bank: true)
                    precondition(left.boundingBoxOfPath.maxX <= dock.minX - 7)
                    precondition(right.boundingBoxOfPath.minX >= dock.maxX + 7)
                    precondition(left.boundingBoxOfPath.height > 2 && right.boundingBoxOfPath.height < 8)
                }
            }
        }
    }

    private static func checkZonesAndGestures() {
        let rest = CGRect(x: 80, y: 8, width: 1000, height: 62)
        func zone(_ y: CGFloat, _ dock: CGRect) -> SnowPointerZone {
            SnowPointerZone.at(CGPoint(x: rest.midX, y: y), resting: rest, live: dock)
        }
        precondition(zone(35, rest) == .icon)
        precondition(zone(72, rest) == .crest)
        precondition(zone(78, rest.insetBy(dx: -40, dy: 0)) == .crest)
        precondition(zone(78, rest.insetBy(dx: -40, dy: -22)) == .icon)
        precondition(zone(105, rest) == .air)
        precondition(zone(0, rest) == .outside)
        precondition(SnowPointerZone.at(CGPoint(x: 12,y: 80), resting: rest, live: rest) == .outside)

        for region in [SnowPointerZone.icon, .crest, .air, .outside] {
            for enabled in [false, true] {
                var gestures = SnowGestures()
                var results: [SnowGestures.Trigger] = []
                for i in 0..<10 {
                    let sign: CGFloat = i.isMultiple(of: 2) ? 1 : -1
                    let pt = CGPoint(x: 560 + 28 * sign, y: 77)
                    if let event = gestures.move(pt, zone: region, velocity: sign * 900,
                                                 time: 1 + Double(i) * 0.07, sensitivity: 50,
                                                 shake: enabled, spiral: true) {
                        results.append(event)
                    }
                }
                precondition(results == (region == .crest && enabled ? [.shake] : []))
            }
        }

        for clockwise in [false, true] {
            for enabled in [false, true] {
                var gestures = SnowGestures()
                var count = 0
                for i in 0...80 {
                    let a = CGFloat(i) / 32 * 2 * .pi * (clockwise ? -1 : 1)
                    let pt = CGPoint(x: 480 + 29 * cos(a), y: 140 + 29 * sin(a))
                    if let event = gestures.move(pt, zone: .air, velocity: 1000,
                                                 time: 2 + Double(i) * 0.016, sensitivity: 50,
                                                 shake: true, spiral: enabled) {
                        guard case .spiral(let center) = event else { preconditionFailure("Unexpected shake") }
                        precondition(abs(center.x - 480) < 2 && abs(center.y - 140) < 2)
                        count += 1
                    }
                }
                precondition(count == (enabled ? 1 : 0))
            }
        }
    }

    private static func checkSweepRecovery() {
        for fps in [15, 30, 60, 120] {
            let snow = SnowHeightmap()
            let bins = snow.bins
            for _ in 0..<100 {
                _ = snow.sweep(fromX: 80, toX: 1100, width: 1200, velocityX: 1850)
            }
            precondition(snow.isRecovering)
            for i in 1..<63 { precondition(snow.bins[i] > bins[i] * 0.2) }
            snow.settle(dt: 0.2)
            precondition(snow.isRecovering)
            for _ in 0..<(4 * fps) { snow.settle(dt: 1 / Double(fps)) }
            precondition(!snow.isRecovering && snow.bins == bins)
        }
        let dock = CGRect(x: 300, y: 10, width: 912, height: 65)
        func ground(_ depth: CGFloat) -> GroundSnow {
            GroundSnow(width: 1512, dock: dock, precise: true, leftGap: 300, rightGap: 300, depth: depth)
        }
        precondition(ground(0).rimHeight(at: 480) == 0 && ground(0).bankHeight(at: 144) == 0)
        precondition(ground(30).rimHeight(at: 681) < ground(100).rimHeight(at: 681))
        precondition(ground(100).path(from: 0, to: 1512).boundingBoxOfPath.maxY <= ground(100).clearance)
    }

    private static func checkSettledProfile() {
        let snow = SnowHeightmap()
        for _ in 0..<240 { snow.accumulate(dt: 0.75, snowLevel: 100) }
        let mid = snow.bins[10...53]
        precondition(mid.max()! - mid.min()! > 0.15)
        precondition(snow.bins.first == 0 && snow.bins.last == 0)
        _ = snow.buildPath(width: 1496, baseY: 0)
        snow.accumulate(dt: 0.75, snowLevel: 100)
        precondition(!snow.isDirty)
        precondition(snow.sweep(fromX: 60, toX: 1050, width: 1496, velocityX: 1850) > 0)
        let swept = snow.bins
        snow.shakeOff()
        precondition(zip(snow.bins, swept).allSatisfy { $0 <= $1 })
    }

    private static func checkMelt(width: CGFloat, x: CGFloat, fps: Int) {
        let snow = SnowHeightmap()
        snow.estimatedShoulderPadding = width > 1000 ? 26 : 0
        let before = snow.bins
        let inset = snow.cornerInset(forWidth: width)
        let resting = snow.buildPath(width: width, baseY: 0).boundingBoxOfPath
        precondition(resting.minX >= inset - 0.001 && resting.maxX <= width - inset + 0.001)
        func frame(_ active: Bool) {
            snow.updateMelt(dt: 1 / Double(fps), pointerLocalX: active ? x : nil,
                            width: width, radiusCore: 56, radiusOuter: 104, active: active)
        }
        for _ in 0...fps / 4 { frame(true) }
        precondition(snow.hasActiveMelt && snow.meltFactor(atLocalX: x, width: width) > 0.99)
        let body = snow.buildPath(width: width, baseY: 0)
        let lip = snow.buildFrontLipPath(width: width, baseY: 0)
        for dx: CGFloat in [-44, 0, 44] {
            for y in stride(from: -1.0, through: 13, by: 0.5) {
                let point = CGPoint(x: x + dx, y: y)
                precondition(!body.contains(point) && !lip.contains(point))
            }
        }
        for _ in 0..<(fps * 2) { frame(false) }
        precondition(!snow.hasActiveMelt && snow.meltFactors.allSatisfy { $0 == 0 })
        precondition(before == snow.bins)
        precondition(snow.buildPath(width: width, baseY: 0).boundingBoxOfPath == resting)
        frame(false)
        precondition(!snow.isDirty)
    }
}
