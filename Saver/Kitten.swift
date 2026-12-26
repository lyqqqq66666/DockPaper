import AVFoundation
import ScreenSaver

// The legacy host may keep an older class loaded across upgrades. Keep this
// name unique per plugin build and in sync with NSPrincipalClass.
@objc(DockPaperKittenV4)
final class DockPaperKittenV4: ScreenSaverView {
  private var player: AVQueuePlayer?
  private var loop: AVPlayerLooper?
  private var surface: AVPlayerLayer?
  // Some hosts draw the preview before calling startAnimation.
  private lazy var poster = Bundle(for: DockPaperKittenV4.self)
    .url(forResource: "LockStill", withExtension: "png").flatMap(NSImage.init(contentsOf:))

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    guard let poster, bounds.width > 0, bounds.height > 0 else { return }
    let scale = max(bounds.width / poster.size.width, bounds.height / poster.size.height)
    let size = CGSize(width: poster.size.width * scale, height: poster.size.height * scale)
    poster.draw(in: CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                           width: size.width, height: size.height))
  }

  override func layout() {
    super.layout()
    if let surface, surface.frame != bounds {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      surface.frame = bounds
      CATransaction.commit()
    }
  }

  override func startAnimation() {
    super.startAnimation()
    needsDisplay = true
    if isPreview && bounds.width <= 240 && poster != nil { return }
    guard player == nil,
      let url = Bundle(for: DockPaperKittenV4.self).url(forResource: "Lock", withExtension: "mp4")
    else { return }
    let queue = AVQueuePlayer()
    queue.isMuted = true
    player = queue
    loop = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
    wantsLayer = true
    let video = AVPlayerLayer(player: queue)
    video.videoGravity = .resizeAspectFill
    video.frame = bounds
    video.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
    layer?.addSublayer(video)
    surface = video
    queue.play()
  }
  override func stopAnimation() {
    player?.pause()
    loop?.disableLooping()
    surface?.removeFromSuperlayer()
    surface = nil
    loop = nil
    player = nil
    super.stopAnimation()
  }
}
