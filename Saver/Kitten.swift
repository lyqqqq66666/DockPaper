import AVFoundation
import ScreenSaver

@objc(SnowKitten)
final class SnowKitten: ScreenSaverView {
  private var player: AVQueuePlayer?
  private var loop: AVPlayerLooper?
  private var surface: AVPlayerLayer?
  override func startAnimation() {
    super.startAnimation()
    guard player == nil,
      let url = Bundle(for: SnowKitten.self).url(forResource: "Lock", withExtension: "mp4")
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
