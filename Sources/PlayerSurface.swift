import AppKit
import SwiftUI
import WebKit

/// The full wallpaper keeps its WKWebView. A local transparent WebView is only
/// mounted for standalone playback or a temporary, foreground edit preview.
@MainActor
final class PlayerSurface {
    let panel: NSPanel
    private(set) var ready = false
    private var loading: Task<Void, Never>?
    private var send: (([String: Any]) -> Void)?
    private var sentArt: String?
    let referenceWidth: CGFloat
    let editing: Bool
    var visible: Bool { ready && panel.occlusionState.contains(.visible) }

    @available(macOS 26.0, *)
    init(file: URL, frame: CGRect, editing: Bool, onReady: @escaping (Bool) -> Void) {
        self.editing = editing
        referenceWidth = frame.width
        let window = NSPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                             backing: .buffered, defer: false)
        panel = window
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.level = editing ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        move(to: frame)
        let page = WebPage()
        let host = NSHostingView(rootView: TransparentPlayer(page: page, size: window.frame.size))
        host.sizingOptions = []
        window.contentView = host
        send = { args in
            Task { @MainActor in
                _ = try? await page.callJavaScript("sync(opts)", arguments: ["opts": args])
            }
        }
        loading = Task { @MainActor [weak self] in
            do {
                for try await event in page.load(file) {
                    guard !Task.isCancelled else { return }
                    if case .finished = event { break }
                }
                let decoded = try await page.callJavaScript("""
                  document.body.classList.add("player-only");
                  await Promise.all([cat, lids, foreleg].map(i => i.decode()));
                  return typeof sync === 'function';
                  """)
                guard !Task.isCancelled, let self else { return }
                guard decoded as? Bool == true else { onReady(false); return }
                ready = true
                onReady(true)
                if !Task.isCancelled { panel.orderFrontRegardless() }
            } catch {
                if !Task.isCancelled { onReady(false) }
            }
        }
    }

    func move(to frame: CGRect) {
        // Allow the soft glow below the faceplate and a small shadow on each side.
        let z = frame.width / PlayerGeometry.art.width
        let bounds = CGRect(x: frame.minX - 64*z, y: frame.minY - 240*z,
                            width: frame.width + 128*z, height: frame.height + 256*z)
        if panel.frame != bounds { panel.setFrame(bounds, display: false) }
    }

    func update(track: PaperTrack, active: Bool, motion: Bool, fps: Int) {
        guard ready else { return }
        let z = referenceWidth / PlayerGeometry.art.width
        guard let data = track.payload(previousArt: sentArt) else { return }
        sentArt = track.art
        send?(["active": active, "visible": visible, "motion": motion && !editing, "fps": fps,
               "background": false, "show": true, "lock": false, "purple": false,
               "x": (PlayerGeometry.anchor.x + 64)*z, "y": (PlayerGeometry.anchor.y + 16)*z,
               "z": z, "track": data])
    }

    func close() {
        loading?.cancel()
        send = nil
        panel.contentView = nil
        panel.close()
    }
}

@available(macOS 26.0, *)
private struct TransparentPlayer: View {
    let page: WebPage
    let size: CGSize

    var body: some View {
        GeometryReader { proxy in
            // During a gesture scale the existing layers without rebuilding canvas textures.
            WebView(page)
                .webViewContentBackground(.hidden)
                .frame(width: size.width, height: size.height)
                .scaleEffect(proxy.size.width / size.width, anchor: .topLeading)
                .allowsHitTesting(false)
        }
    }
}
