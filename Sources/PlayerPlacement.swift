import Foundation

/// Persist fractions of the available travel, so an edge stays an edge on another display.
struct PlayerPlacement: Codable, Equatable {
    var horizontal: CGFloat
    var vertical: CGFloat
    var scale: CGFloat

    static let standard = PlayerPlacement(horizontal: 0.5, vertical: 0.5, scale: 1)

    static func migrateVisibility(_ defaults: UserDefaults) -> Bool {
        if let saved = defaults.object(forKey: "paper.playerEnabled") as? Bool { return saved }
        let visible = defaults.bool(forKey: "paper.enabled") && !defaults.bool(forKey: "paper.hidden")
        defaults.set(visible, forKey: "paper.playerEnabled")
        return visible
    }

    static func usesLegacyLayout(_ defaults: UserDefaults) -> Bool {
        if let existing = defaults.object(forKey: "paper.legacyLayout") as? Bool { return existing }
        let legacy = defaults.object(forKey: "paper.position") != nil ||
                     defaults.bool(forKey: "paper.compact") || defaults.bool(forKey: "paper.enabled")
        defaults.set(legacy, forKey: "paper.legacyLayout")
        return legacy
    }

    static func migrateMotion(_ defaults: UserDefaults) -> Bool {
        if let saved = defaults.object(forKey: "paper.playerMotion") as? Bool { return saved }
        let motion = !defaults.bool(forKey: "paper.still")
        defaults.set(motion, forKey: "paper.playerMotion")
        return motion
    }

    static func saved(_ defaults: UserDefaults) -> Self? {
        guard let data = defaults.data(forKey: "paper.placement"),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              value.horizontal.isFinite, value.vertical.isFinite, value.scale.isFinite else { return nil }
        return value
    }
}

/// AppKit screen coordinates. The canvas origin is the top left of the metal faceplate.
/// Bounds include the tail sweep and paw, but exclude the diffuse light and shadows.
struct PlayerGeometry {
    let screen: CGRect
    let area: CGRect
    let unit: CGFloat
    static let art = CGSize(width: 720, height: 570)
    static let anchor = CGPoint(x: 205, y: 260)

    init(screen: CGRect, visible: CGRect) {
        self.screen = screen
        area = visible.insetBy(dx: 14, dy: 14)
        unit = min(screen.height / 1000, screen.width / 1600) * 1.23
    }

    var maximum: CGFloat {
        min(1.6, area.width / Self.art.width / unit, (area.height - 70) / Self.art.height / unit)
    }

    func size(_ scale: CGFloat) -> CGSize {
        let z = unit * min(maximum, max(0.4, scale))
        return CGSize(width: Self.art.width * z, height: Self.art.height * z)
    }

    func rect(_ value: PlayerPlacement) -> CGRect {
        let s = size(value.scale)
        return CGRect(x: area.minX + (area.width - s.width) * min(1, max(0, value.horizontal)),
                      y: area.minY + (area.height - s.height) * min(1, max(0, value.vertical)),
                      width: s.width, height: s.height)
    }

    func placement(_ frame: CGRect) -> PlayerPlacement {
        let scale = min(maximum, max(0.4, frame.width / Self.art.width / unit))
        let s = size(scale)
        func fraction(_ offset: CGFloat, _ travel: CGFloat) -> CGFloat {
            travel > 0.01 ? min(1, max(0, offset / travel)) : 0.5
        }
        return PlayerPlacement(horizontal: fraction(frame.minX - area.minX, area.width - s.width),
                               vertical: fraction(frame.minY - area.minY, area.height - s.height), scale: scale)
    }

    func legacy(compact: Bool, position: Double) -> CGRect {
        let l = PaperLayout(size: screen.size, compact: compact, position: position)
        let frame = CGRect(x: screen.minX + l.x - Self.anchor.x * l.z,
                           y: screen.maxY - l.y - (Self.art.height - Self.anchor.y) * l.z,
                           width: Self.art.width * l.z, height: Self.art.height * l.z)
        // Preserve the original canvas anchor, including its transparent tail margin.
        // Re-clamp only when the actual controls would no longer be reachable.
        if area.contains(l.controls(screen)) { return frame }
        return rect(placement(frame))
    }

    func moved(_ start: CGRect, by delta: CGPoint, snap: Bool) -> CGRect {
        var r = start.offsetBy(dx: delta.x, dy: delta.y)
        if snap {
            if abs(r.midX - area.midX) < 8 { r.origin.x = area.midX - r.width / 2 }
            if abs(r.midY - area.midY) < 8 { r.origin.y = area.midY - r.height / 2 }
            if abs(r.minX - area.minX) < 8 { r.origin.x = area.minX }
            if abs(r.maxX - area.maxX) < 8 { r.origin.x = area.maxX - r.width }
            if abs(r.minY - area.minY) < 8 { r.origin.y = area.minY }
            if abs(r.maxY - area.maxY) < 8 { r.origin.y = area.maxY - r.height }
        }
        return rect(placement(r))
    }

    func scaled(_ start: CGRect, by factor: CGFloat, anchor: CGPoint) -> CGRect {
        let s = size(start.width / Self.art.width / unit * factor)
        return rect(placement(CGRect(x: start.minX + (start.width - s.width) * anchor.x,
                                     y: start.minY + (start.height - s.height) * anchor.y,
                                     width: s.width, height: s.height)))
    }

    func toolbar(for r: CGRect) -> CGRect {
        let width = min(304, area.width)
        let x = min(area.maxX - width, max(area.minX, r.midX - width / 2))
        let y = r.minY - 60 >= area.minY ? r.minY - 60 : min(area.maxY - 46, r.maxY + 14)
        return CGRect(x: x, y: y, width: width, height: 46)
    }
}
