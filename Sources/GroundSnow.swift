import CoreGraphics
import Foundation

/// Scene coordinates, in points. The shelf under the Dock is always low enough
/// for the glass, even as it stretches past its resting width. Banks live outside.
struct GroundSnow: Equatable {
    let width: CGFloat
    let left: CGFloat
    let right: CGFloat
    let clearance: CGFloat
    let fadesAtLeft: Bool
    let fadesAtRight: Bool
    let depth: CGFloat

    init(width: CGFloat, dock: CGRect, precise: Bool, leftGap: CGFloat, rightGap: CGFloat, depth: CGFloat = 30) {
        self.depth = max(0, min(100, depth))
        self.width = width
        left = max(0, dock.minX - 7)
        right = min(width, dock.maxX + 7)
        // AX reports the list bounds, slightly inset from the physical glass.
        // Preserve room for the glass bevel and anti-aliasing in the lower gap.
        let safe = dock.minY - (precise ? 6 : 1.25)
        clearance = safe >= 1 ? min(3.8, safe) : 0
        fadesAtLeft = leftGap > dock.minX + 1
        fadesAtRight = rightGap > width - dock.maxX + 1
    }

    func rimHeight(at x: CGFloat, phase: CGFloat = 0) -> CGFloat {
        guard clearance > 0 else { return 0 }
        let edge = max(0, 1 - min(x - left, right - x) / 145)
        let swell = min(1, edge * edge)
        let variation = 0.54 * sin(x * 0.042 - phase) + 0.22 * cos(x * 0.094 + phase)
            + 0.14 * sin(x * 0.17 - 2 * phase)
        // Scale the relief in a tight gap so clipping never flattens it to a rule.
        let relief = (2.15 + 2.0 * swell + variation) * min(1, clearance / 3.25)
        let h = min(clearance, relief * depthScale)
        let start = fadesAtLeft ? min(1, x / 36) : 1
        let end = fadesAtRight ? min(1, (width - x) / 36) : 1
        return max(0, h * start * end)
    }

    private var depthScale: CGFloat {
        depth < 30 ? depth / 30 : 1 + (depth - 30) / 100
    }

    var bankSpan: CGFloat { min(260, max(128, max(left, width - right))) }

    func bankHeight(at x: CGFloat) -> CGFloat {
        let distance = x < left ? left - x : x - right
        let span = min(bankSpan, x < left ? left : width - right)
        guard span > 12, distance > 0, distance < span else { return 0 }
        let t = distance / span
        let ripple = 0.6 * sin(t * 11) + 0.4 * sin(t * 20)
        return sin(t * .pi) * (min(7.2, span / 10) + ripple) * depthScale
    }

    /// Quadratic midpoint interpolation stays within the sampled safety bounds.
    func path(from start: CGFloat, to end: CGFloat, bank: Bool = false, phase: CGFloat = 0) -> CGPath {
        let p = CGMutablePath()
        guard end > start, bank || clearance > 0 else { return p }
        let count = max(2, Int(ceil((end - start) / (bank ? 5 : 11))))
        p.move(to: CGPoint(x: start, y: 0))
        var previous = CGPoint.zero
        for i in 0...count {
            let x = start + CGFloat(i) * (end - start) / CGFloat(count)
            let point = CGPoint(x: x, y: bank ? bankHeight(at: x) : rimHeight(at: x, phase: phase))
            if i == 0 {
                p.addLine(to: point)
            } else {
                let target = CGPoint(x: (previous.x + point.x) / 2, y: (previous.y + point.y) / 2)
                p.addQuadCurve(to: target, control: previous)
            }
            previous = point
        }
        p.addLine(to: previous)
        p.addLine(to: CGPoint(x: end, y: 0))
        p.closeSubpath()
        return p
    }
}
