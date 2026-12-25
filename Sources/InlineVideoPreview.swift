import AppKit
import AVFoundation
import SwiftUI

/// Lightweight muted looping inline video player (Dynamic Wallpaper style).
/// Tears down its AVQueuePlayer cleanly the moment `isPlaying` turns false or the view disappears.
struct InlineVideoPreview: NSViewRepresentable {
    let url: URL
    let isPlaying: Bool

    func makeNSView(context: Context) -> PlayerContainerView {
        PlayerContainerView()
    }

    func updateNSView(_ nsView: PlayerContainerView, context: Context) {
        if isPlaying {
            nsView.start(url: url)
        } else {
            nsView.stop()
        }
    }

    static func dismantleNSView(_ nsView: PlayerContainerView, coordinator: ()) {
        nsView.stop()
    }

    final class PlayerContainerView: NSView {
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var playerLayer: AVPlayerLayer?
        private var currentURL: URL?

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layout() {
            super.layout()
            playerLayer?.frame = bounds
        }

        func start(url: URL) {
            if currentURL == url, player != nil { return }
            stop()
            currentURL = url

            let queue = AVQueuePlayer()
            queue.isMuted = true
            let item = AVPlayerItem(url: url)
            let loop = AVPlayerLooper(player: queue, templateItem: item)

            let avLayer = AVPlayerLayer(player: queue)
            avLayer.videoGravity = .resizeAspectFill
            avLayer.frame = bounds
            avLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer?.addSublayer(avLayer)

            player = queue
            looper = loop
            playerLayer = avLayer
            queue.play()
        }

        func stop() {
            player?.pause()
            looper?.disableLooping()
            playerLayer?.removeFromSuperlayer()
            playerLayer = nil
            looper = nil
            player = nil
            currentURL = nil
        }
    }
}
