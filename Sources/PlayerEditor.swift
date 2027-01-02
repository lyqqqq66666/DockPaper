import AppKit
import SwiftUI

/// Only this temporary panel and its toolbar take input. The desktop remains click-through.
@MainActor
final class PlayerEditor: NSPanel {
    let geometry: PlayerGeometry
    private(set) var draft: CGRect
    private let bar = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
    private let state = ToolbarState()
    private var finish: ((PlayerPlacement?) -> Void)?
    private let preview: (CGRect) -> Void
    private let handles = PlayerHandles()
    private var drag: (point: CGPoint, rect: CGRect, anchor: CGPoint?)?
    private var pinch: (rect: CGRect, scale: CGFloat)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(geometry: PlayerGeometry, frame: CGRect, preview: @escaping (CGRect) -> Void,
         finish: @escaping (PlayerPlacement?) -> Void) {
        self.geometry = geometry
        self.draft = frame
        self.preview = preview
        self.finish = finish
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        for window in [self, bar] {
            window.isOpaque = false
            window.isReleasedWhenClosed = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.hidesOnDeactivate = false
            window.isMovable = false
            window.level = .init(rawValue: NSWindow.Level.floating.rawValue + 1)
            window.collectionBehavior = [.transient, .ignoresCycle]
        }
        contentView = handles
        let toolbar = NSHostingView(rootView: EditorToolbar(state: state,
            reset: { [weak self] in self?.reset() },
            cancel: { [weak self] in self?.end(save: false) },
            save: { [weak self] in self?.end(save: true) }))
        toolbar.sizingOptions = []
        bar.contentView = toolbar
        update(frame)
    }

    func present() {
        makeKeyAndOrderFront(nil)
        addChildWindow(bar, ordered: .above)
        bar.orderFrontRegardless()
    }

    func end(save: Bool) {
        guard let callback = finish else { return }
        finish = nil
        removeChildWindow(bar)
        bar.close()
        orderOut(nil)
        close()
        callback(save ? geometry.placement(draft) : nil)
    }

    override func resignKey() {
        super.resignKey()
        end(save: false)
    }

    override func cancelOperation(_ sender: Any?) { end(save: false) }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: end(save: true)
        case 53: end(save: false)
        default: super.keyDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = event.locationInWindow
        let corner = handles.corners.first { abs($0.x - p.x) < 15 && abs($0.y - p.y) < 15 }
        let anchor = corner.map { CGPoint(x: $0.x > handles.bounds.midX ? 0 : 1,
                                          y: $0.y > handles.bounds.midY ? 0 : 1) }
        drag = (convertPoint(toScreen: p), draft, anchor)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag else { return }
        let now = convertPoint(toScreen: event.locationInWindow)
        let delta = CGPoint(x: now.x - drag.point.x, y: now.y - drag.point.y)
        if let a = drag.anchor {
            let x = drag.rect.width * (1 - 2*a.x), y = drag.rect.height * (1 - 2*a.y)
            update(geometry.scaled(drag.rect, by: 1 + (delta.x*x + delta.y*y)/(x*x + y*y), anchor: a))
        } else {
            let snap = !event.modifierFlags.contains(.option)
            update(geometry.moved(drag.rect, by: delta, snap: snap), guides: snap)
        }
    }

    override func mouseUp(with event: NSEvent) {
        drag = nil
        handles.guides = []
    }

    override func magnify(with event: NSEvent) {
        if event.phase == .began || pinch == nil { pinch = (draft, 1) }
        guard var gesture = pinch else { return }
        gesture.scale *= 1 + event.magnification
        update(geometry.scaled(gesture.rect, by: gesture.scale, anchor: CGPoint(x: 0.5, y: 0.5)))
        pinch = event.phase == .ended || event.phase == .cancelled ? nil : gesture
    }

    func reset() { update(geometry.rect(.standard)) }

    private func update(_ r: CGRect, guides: Bool = false) {
        draft = r
        setFrame(r.insetBy(dx: -9, dy: -9), display: true)
        bar.setFrame(geometry.toolbar(for: r), display: true)
        handles.guides = guides ? [abs(r.midX - geometry.area.midX) < 0.5,
                                   abs(r.midY - geometry.area.midY) < 0.5] : []
        let percent = Int((geometry.placement(r).scale * 100).rounded())
        if state.percent != percent { state.percent = percent }
        preview(r)
    }
}

private final class PlayerHandles: NSView {
    var guides: [Bool] = [] { didSet { if guides != oldValue { needsDisplay = true } } }
    var corners: [CGPoint] {
        [CGFloat(9), bounds.maxX - 9].flatMap { x in
            [CGFloat(9), bounds.maxY - 9].map { CGPoint(x: x, y: $0) }
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
        for p in corners {
            addCursorRect(CGRect(x: p.x-12, y: p.y-12, width: 24, height: 24), cursor: .crosshair)
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        // A tiny nonzero alpha lets AppKit hit-test the transparent center.
        NSColor.black.withAlphaComponent(0.005).setFill()
        bounds.fill()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 9, dy: 9), xRadius: 12, yRadius: 12)
        NSColor.white.withAlphaComponent(0.8).setStroke()
        border.lineWidth = 3
        border.stroke()
        NSColor.controlAccentColor.setStroke()
        border.lineWidth = 1.5
        border.stroke()
        if guides.count == 2 {
            if guides[0] { NSBezierPath.strokeLine(from: CGPoint(x: bounds.midX, y: 0), to: CGPoint(x: bounds.midX, y: bounds.height)) }
            if guides[1] { NSBezierPath.strokeLine(from: CGPoint(x: 0, y: bounds.midY), to: CGPoint(x: bounds.width, y: bounds.midY)) }
        }
        NSColor.white.setFill()
        for p in corners {
            let grip = NSBezierPath(ovalIn: CGRect(x: p.x-6, y: p.y-6, width: 12, height: 12))
            grip.fill()
            grip.lineWidth = 2
            grip.stroke()
        }
    }
}

@MainActor private final class ToolbarState: ObservableObject {
    @Published var percent = 100
}

private struct EditorToolbar: View {
    @ObservedObject var state: ToolbarState
    let reset, cancel, save: () -> Void
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        HStack(spacing: 12) {
            Button(action: reset) { Label("恢复默认", systemImage: "arrow.counterclockwise") }
            Text("\(state.percent)%").monospacedDigit().foregroundStyle(.secondary).frame(width: 46)
            Button("取消", action: cancel)
            Button(action: save) {
                Text("完成").padding(.horizontal, 15).padding(.vertical, 6)
                    .foregroundStyle(.white).background(CardPalette.switchBlueBottom, in: Capsule())
            }
        }
        .font(.system(size: 13, weight: .medium))
        .buttonStyle(TactilePressButtonStyle(reduceMotion: quiet))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if #available(macOS 26.0, *) {
                Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
            } else {
                PanelSurface(shape: Capsule()).background(.regularMaterial, in: Capsule())
            }
        }
    }
}
