import AppKit
import SwiftUI
import WebKit

struct PaperTrack: Codable, Sendable, Equatable {
  var status = "音乐未连接"
  var title = ""
  var artist = ""
  var position = 0.0
  var duration = 0.0
  var playing = false
  var art: String?

  func payload(previousArt: String?) -> Any? {
    var value = self
    if art == previousArt { value.art = nil }
    guard let data = try? JSONEncoder().encode(value) else { return nil }
    return try? JSONSerialization.jsonObject(with: data)
  }
}

enum MusicAction: Sendable {
  case read, toggle, next, previous
  case seek(Double)
  var command: String {
    switch self {
    case .read: return ""
    case .toggle: return "playpause"
    case .previous: return "previous track"
    case .next: return "next track"
    case .seek(let f):
      return "set player position to (duration of current track) * \(min(1,max(0,f)))"
    }
  }
}

// Keep Apple events serialized and off the UI thread.
actor MusicBridge {
  private var lastID = ""
  static func script(_ action: MusicAction, lastID: String) -> String {
    """
    with timeout of 4 seconds
    tell application id "com.apple.Music"
    \(action.command)
    if player state is stopped then return {}
    set dpTrack to current track
    set dpCover to ""
    if persistent ID of dpTrack is not "\(lastID)" then
    try
    set dpCover to raw data of artwork 1 of dpTrack
    end try
    end if
    return {name of dpTrack, artist of dpTrack, player position, duration of dpTrack, player state is playing, persistent ID of dpTrack, dpCover}
    end tell
    end timeout
    """
  }
  func read(_ action: MusicAction, refresh: Bool) -> PaperTrack {
    if refresh { lastID = "" }
    let source = Self.script(action, lastID: lastID)
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    if let error {
      lastID = ""
      let denied = (error["NSAppleScriptErrorNumber"] as? Int) == -1743
      return PaperTrack(status: denied ? "请在系统设置的自动化中授权" : "音乐暂时不可用", art: "")
    }
    guard let result, result.numberOfItems == 7 else {
      lastID = ""
      return PaperTrack(status: "请在音乐中选曲", art: "")
    }
    let id = result.atIndex(6)?.stringValue ?? ""
    var track = PaperTrack(
      status: "已连接", title: result.atIndex(1)?.stringValue ?? "",
      artist: result.atIndex(2)?.stringValue ?? "", position: result.atIndex(3)?.doubleValue ?? 0,
      duration: result.atIndex(4)?.doubleValue ?? 0,
      playing: result.atIndex(5)?.booleanValue ?? false)
    if id != lastID || id.isEmpty {
      track.art = ""
      if let data = result.atIndex(7)?.data,
        let src = CGImageSourceCreateWithData(data as CFData, nil),
        let img = CGImageSourceCreateThumbnailAtIndex(
          src, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 400,
          ] as CFDictionary)
      {
        track.art =
          NSBitmapImageRep(cgImage: img).representation(using: .jpeg, properties: [:])?
          .base64EncodedString() ?? ""
      }
      lastID = id.allSatisfy({ $0.isHexDigit }) ? id : ""
    }
    return track
  }
}

struct PaperLayout {
  let x, y, z: Double
  init(size: CGSize, compact: Bool, position: Double) {
    let w = size.width
    let h = size.height
    z = min(h / 1000 * 1.23, w / 1600 * 1.23) * (compact ? 0.72 : 1)
    x =
      (compact ? w * 0.28 : w * 0.14) + min(1, max(0, position))
      * max(0, w * (compact ? 0.58 : 0.72) - 525 * z)
    y = h * 0.46 - 55 * z
  }
  init(rect: CGRect, screen: CGRect) {
    z = rect.width / PlayerGeometry.art.width
    x = rect.minX - screen.minX + PlayerGeometry.anchor.x * z
    y = screen.maxY - rect.maxY + PlayerGeometry.anchor.y * z
  }
  func controls(_ frame: CGRect) -> CGRect {
    CGRect(x: frame.minX + x + 15 * z, y: frame.maxY - y - 293 * z, width: 264 * z, height: 88 * z)
  }
}

@MainActor
private class TransportView: NSView {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    let x = p.x / bounds.width
    let model = PaperModel.shared
    if p.y > bounds.height * 0.60 {
      model.request(.seek((x * 264 - 15) / 234))
    } else if x < 0.385 {
      model.request(.previous)
    } else if x > 0.615 {
      model.request(.next)
    } else {
      model.request(.toggle)
    }
  }
}

@MainActor
final class PaperModel: NSObject, ObservableObject, WKNavigationDelegate {
  static let shared = PaperModel()
  @Published var playerEnabled = PlayerPlacement.migrateVisibility(.standard) {
    didSet {
      save("playerEnabled", playerEnabled)
      surfaceFailed = false
      if !playerEnabled { editor?.end(save: false) }
      AppConfig.shared.onIntentOrStateChange?()
      layout()
    }
  }
  @Published private(set) var placement = PlayerPlacement.saved(.standard)
  @Published private(set) var surfaceFailed = false
  @Published private(set) var editing = false
  @Published var playerMotion = PlayerPlacement.migrateMotion(.standard) {
    didSet { save("playerMotion", playerMotion); sync() }
  }
  var standaloneSupported: Bool {
    if #available(macOS 26.0, *) { return true }
    return false
  }
  var hasDesktop: Bool { enabled || (playerEnabled && standaloneSupported && !surfaceFailed) }
  var canEdit: Bool { playerEnabled && standaloneSupported && !editing && !suspended && !surfaceFailed }
  var playerStatus: String {
    if !playerEnabled { return "未开启" }
    if !standaloneSupported && !enabled { return "独立显示需要 macOS 26" }
    if surfaceFailed { return "加载失败，请重新开启播放器" }
    if editing { return "正在调整位置" }
    if suspended { return "动态效果已暂停" }
    return enabled ? "随动态壁纸显示" : "独立显示"
  }
  private var editor: PlayerEditor?
  private var surface: PlayerSurface?
  var dismissQuickPanel: (() -> Void)?
  @Published var enabled = UserDefaults.standard.bool(forKey: "paper.enabled") {
    didSet {
      save("enabled", enabled)
      AppConfig.shared.onIntentOrStateChange?()
      layout()
    }
  }
  @Published var purple = UserDefaults.standard.bool(forKey: "paper.purple") {
    didSet {
      save("purple", purple)
      let store = ThemeStore.shared
      let target: ThemeID = purple ? .violetMist : .firstSnow
      if store.preferences.desktopTheme != target {
        _ = store.selectDesktopTheme(target, currentEnabled: enabled, currentPurple: oldValue)
      }
      sync()
    }
  }
  private let hasLegacyLayout = PlayerPlacement.usesLegacyLayout(.standard)
  private let compact = UserDefaults.standard.bool(forKey: "paper.compact")
  private let position = UserDefaults.standard.double(forKey: "paper.position")
  @Published var still = UserDefaults.standard.bool(forKey: "paper.still") {
    didSet {
      save("still", still)
      sync()
    }
  }
  @Published var connected = UserDefaults.standard.bool(forKey: "paper.music") {
    didSet {
      save("music", connected)
      generation += 1
      denied = false
      resetTrack()
      layout()
    }
  }
  @Published private(set) var track = PaperTrack()
  @Published private(set) var power = PowerMonitor.currentSnapshot()
  private let bridge = MusicBridge()
  private var generation = 0, pending = 0
  private var denied = false, refresh = true, ready = false
  private var desktop: NSPanel?, transport: NSPanel?, web: WKWebView?
  private var timer: Timer?
  private var currentPollInterval: TimeInterval?
  private var layoutInfo: PaperLayout?
  private var sentArt: String?
  private var musicPageVisible = false
  private var quickMusicVisible = false
  weak var quickPanel: NSWindow?
  private var musicRunning: Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty
  }
  private var suspended: Bool {
    AppConfig.shared.allEffectsPaused || AppConfig.shared.env.desktopSuspended
  }
  private var desktopVisible: Bool {
    ready && desktop?.occlusionState.contains(.visible) == true
  }
  private var playerVisible: Bool {
    playerEnabled && !editing && (enabled ? desktopVisible : surface?.visible == true)
  }
  private var pollInterval: TimeInterval? {
    let studio = musicPageVisible && StudioWindowController.shared.window?.occlusionState.contains(.visible) == true
    let quick = quickMusicVisible && quickPanel?.occlusionState.contains(.visible) == true
    return PowerSnapshot.musicPollInterval(
      connected: connected, playing: track.playing, visible: playerVisible || studio || quick,
      sleeping: suspended, running: connected && musicRunning, denied: denied)
  }
  func setMusicPageVisible(_ visible: Bool, quick: Bool = false) {
    if quick { quickMusicVisible = visible } else { musicPageVisible = visible }
    rescheduleMusicTimer()
  }
  private func save(_ key: String, _ value: Any) {
    UserDefaults.standard.set(value, forKey: "paper." + key)
  }
  private func resetTrack() {
    refresh = true
    track = PaperTrack(status: connected ? "请打开音乐" : "音乐未连接", art: "")
  }
  func effectsPauseChanged() {
    generation += 1
    refresh = true
    layout()
  }

  func request(_ action: MusicAction) {
    if case .read = action, pollInterval == nil { rescheduleMusicTimer(); return }
    guard connected, !denied else { return }
    if case .read = action, pending > 0 { return }
    guard musicRunning else {
      if !refresh {
        generation += 1
        resetTrack()
        layout()
      }
      return
    }
    pending += 1
    let token = generation
    let force = refresh
    Task {
      var result = await bridge.read(action, refresh: force)
      pending -= 1
      guard generation == token else {
        if pending == 0 && refresh { request(.read) }
        return
      }
      denied = result.status.contains("授权")
      refresh = false
      if result.art == nil { result.art = track.art }
      if result != track {
        track = result
        layout()
      } else {
        rescheduleMusicTimer()
      }
    }
  }
  func applyDesktopTheme(_ id: ThemeID) {
    let entry = ThemeCatalog.entry(for: id)
    _ = ThemeStore.shared.selectDesktopTheme(id, currentEnabled: enabled, currentPurple: purple)
    if purple != entry.isPurpleDesktop {
      purple = entry.isPurpleDesktop
    }
  }

  @discardableResult
  func applyFullTheme(_ id: ThemeID) -> ThemeApplyResult {
    let result = ThemeStore.shared.applyFullTheme(id, currentEnabled: enabled, currentPurple: purple)
    guard result.didUpdateDesktop else { return result }
    let entry = ThemeCatalog.entry(for: id)
    if !enabled { enabled = true }
    if purple != entry.isPurpleDesktop {
      purple = entry.isPurpleDesktop
    }
    ScreenSaverManager.shared.refreshStatus()
    return result
  }

  func rollbackTheme() {
    guard let snapshot = ThemeStore.shared.lastRollbackSnapshot else { return }
    ThemeStore.shared.rollback(to: snapshot)
    enabled = snapshot.wallpaperEnabled
    purple = snapshot.purple
  }

  func restoreDefaultTheme() {
    _ = ThemeStore.shared.restoreDefaults(currentEnabled: enabled, currentPurple: purple)
    purple = false
  }

  func start() {
    let nc = NotificationCenter.default
    nc.addObserver(
      self, selector: #selector(displayChanged), name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    AppConfig.shared.onEnergyChange = { [weak self] in self?.energyChanged() }
    nc.addObserver(self, selector: #selector(visibility(_:)), name: NSWindow.didChangeOcclusionStateNotification, object: nil)
    let ws = NSWorkspace.shared.notificationCenter
    ws.addObserver(self, selector: #selector(energyChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    ws.addObserver(self, selector: #selector(cancelEditing), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
      ws.addObserver(self, selector: #selector(musicChanged(_:)), name: name, object: nil)
    }
    // Keep legacy purple key synchronized with migrated ThemePreferences.
    let migratedPurple = ThemeStore.shared.desktopEntry.isPurpleDesktop
    if purple != migratedPurple {
      purple = migratedPurple
    }
    power = AppConfig.shared.env.power
    if connected { resetTrack() }
    layout()
  }

  @objc private func musicChanged(_ note: Notification) {
    guard connected, let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
          app.bundleIdentifier == "com.apple.Music" else { return }
    generation += 1
    resetTrack()
    layout()
  }

  private func rescheduleMusicTimer() {
    let desired = pollInterval
    guard desired != currentPollInterval else { return }
    let starting = currentPollInterval == nil
    timer?.invalidate()
    timer = nil
    currentPollInterval = desired
    guard let interval = desired else { return }
    timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.request(.read) }
    }
    timer?.tolerance = interval * 0.1
    if starting { request(.read) }
  }

  @objc private func energyChanged() {
    let snapshot = AppConfig.shared.env.power
    power = snapshot
    layout()
  }

  private func panel(level: Int) -> NSPanel {
    let p = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.level = NSWindow.Level(rawValue: level)
    p.isReleasedWhenClosed = false
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    p.hidesOnDeactivate = false
    return p
  }
  @objc private func displayChanged() {
    cancelEditing()
    layout()
  }

  @objc private func cancelEditing() { editor?.end(save: false) }

  private func geometry(_ screen: NSScreen) -> PlayerGeometry {
    PlayerGeometry(screen: screen.frame, visible: screen.visibleFrame)
  }

  private func playerRect(_ geometry: PlayerGeometry) -> CGRect {
    if let placement { return geometry.rect(placement) }
    if hasLegacyLayout { return geometry.legacy(compact: compact, position: position) }
    return geometry.rect(.standard)
  }

  func editPlayer() {
    guard canEdit, let screen = NSScreen.screens.first else { return }
    let g = geometry(screen)
    let initial = g.rect(g.placement(playerRect(g)))
    let session = PlayerEditor(geometry: g, frame: initial, preview: { [weak self] rect in
      self?.surface?.move(to: rect)
    }, finish: { [weak self] value in
      guard let self else { return }
      if let value, let data = try? JSONEncoder().encode(value) {
        save("placement", data)
        placement = value
      }
      editor = nil
      editing = false
      layout()
    })
    dismissQuickPanel?()
    editor = session
    editing = true
    layout()
    if editing { session.present() }
  }

  private func closeDesktop() {
    guard let closing = desktop else { return }
    sentArt = nil
    web?.navigationDelegate = nil
    web?.stopLoading()
    desktop = nil
    web = nil
    ready = false
    closing.contentView = nil
    closing.close()
  }

  private func closeSurface() {
    let closing = surface
    surface = nil
    closing?.close()
  }

  func layout() {
    defer { rescheduleMusicTimer() }
    if editing && (suspended || NSScreen.screens.isEmpty) { cancelEditing(); return }
    guard hasDesktop, !AppConfig.shared.allEffectsPaused, let screen = NSScreen.screens.first,
          let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Wallpaper")
    else {
      closeDesktop()
      closeSurface()
      transport?.close()
      transport = nil
      return
    }
    let frame = screen.frame
    let rect = playerRect(geometry(screen))
    let info = PaperLayout(rect: rect, screen: frame)
    layoutInfo = info
    if !enabled { closeDesktop() }
    if enabled && desktop == nil {
      let p = panel(level: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
      p.ignoresMouseEvents = true
      p.setFrame(frame, display: false)
      let w = WKWebView(frame: CGRect(origin: .zero, size: frame.size))
      w.navigationDelegate = self
      p.contentView = w
      desktop = p
      web = w
      w.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }
    if desktop?.frame != frame { desktop?.setFrame(frame, display: true) }
    if #available(macOS 26.0, *), playerEnabled, (!enabled || editing), !surfaceFailed {
      if surface?.editing != editing || surface?.referenceWidth != rect.width {
        closeSurface()
        surface = PlayerSurface(file: url, frame: rect, editing: editing) { [weak self] success in
          guard let self else { return }
          if !success {
            surfaceFailed = true
            cancelEditing()
            AppConfig.shared.onIntentOrStateChange?()
          }
          layout()
        }
      }
      surface?.move(to: editor?.draft ?? rect)
    } else { closeSurface() }
    if connected && !track.title.isEmpty && playerVisible && !suspended {
      if transport == nil {
        let t = panel(level: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        t.contentView = TransportView()
        t.backgroundColor = NSColor.black.withAlphaComponent(0.002)
        transport = t
      }
      transport?.setFrame(info.controls(frame), display: true)
      if transport?.isVisible == false { transport?.orderFrontRegardless() }
    } else {
      transport?.orderOut(nil)
    }
    sync()
  }
  @objc private func visibility(_ note: Notification) {
    guard let window = note.object as? NSWindow else { return }
    if window === desktop || window === surface?.panel {
      layout()
    } else if (musicPageVisible && window === StudioWindowController.shared.window)
                || (quickMusicVisible && window === quickPanel) {
      rescheduleMusicTimer()
    }
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard webView === web else { return }
    ready = true
    sentArt = nil
    desktop?.orderFrontRegardless()
    layout()
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    if webView === web {
      ready = false
      rescheduleMusicTimer()
      transport?.orderOut(nil)
      webView.reload()
    }
  }
  private func sync() {
    guard let l = layoutInfo, let screen = NSScreen.screens.first else { return }
    let pixels = screen.frame.width * screen.frame.height * screen.backingScaleFactor * screen.backingScaleFactor
    let fps = power.wallpaperFPS(economy: AppConfig.shared.lowPowerMode, pixels: pixels)
    let motion = fps > 0 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if let surface {
      surface.update(track: track, active: surface.visible && !suspended, motion: motion && playerMotion, fps: fps)
    }
    let show = playerEnabled && !editing
    let desktopTrack = show ? track : PaperTrack(art: "")
    guard ready, let object = desktopTrack.payload(previousArt: sentArt) else { return }
    sentArt = desktopTrack.art
    let active = desktopVisible && !suspended
    let args: [String: Any] = [
      "active": active, "motion": motion && playerMotion, "backgroundMotion": motion && !still,
      "fps": fps, "show": show, "purple": purple, "lock": false,
      "visible": desktopVisible,
      "x": l.x, "y": l.y, "z": l.z, "track": object,
    ]
    web?.callAsyncJavaScript(
      "sync(opts)", arguments: ["opts": args], in: nil, in: .page, completionHandler: nil)
  }
}

struct PaperSettings: View {
  @ObservedObject private var paper = PaperModel.shared
  @ObservedObject private var saver = ScreenSaverManager.shared
  @Environment(\.accessibilityReduceMotion) private var quiet
  @Environment(\.accessibilityReduceTransparency) private var opaque

  private func toggle(_ label: String, _ value: Binding<Bool>, icon: String? = nil) -> some View {
    HStack(spacing: 8) {
      if let icon {
        Image(systemName: icon).foregroundStyle(CardPalette.switchBlueBottom).frame(width: 18)
      }
      Text(label).font(.system(size: 13, weight: icon == nil ? .regular : .semibold))
      Spacer()
      GlassCapsuleSwitch(isOn: value, reduceMotion: quiet, reduceTransparency: opaque)
        .accessibilityLabel(label)
    }.frame(minHeight: 26)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      toggle("动态壁纸", $paper.enabled, icon: "photo")
      if paper.enabled {
        Picker("壁纸主题", selection: Binding(
          get: { paper.purple },
          set: { paper.applyDesktopTheme($0 ? .violetMist : .firstSnow) }
        )) {
          Text("初雪 · 雾蓝").tag(false)
          Text("蓝紫").tag(true)
        }.pickerStyle(.segmented).controlSize(.small)
        toggle("壁纸动画", Binding(get: { !paper.still }, set: { paper.still = !$0 }))
      } else {
        Text("保留当前系统墙纸").panelNote()
      }
      PanelDivider()
      toggle("桌面播放器", $paper.playerEnabled, icon: "record.circle")
      if paper.playerEnabled {
        HStack {
          Text("初雪橘猫")
          Spacer()
          Text(paper.playerStatus).foregroundStyle(.secondary)
        }.font(.system(size: 12))
        toggle("播放器动画", $paper.playerMotion)
      }
      PanelAction(title: "调整位置与大小", symbol: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left",
                  tint: .blue, active: paper.canEdit,
                  hint: paper.playerEnabled ? "拖动或缩放，完成后自动锁定" : "请先开启桌面播放器") {
        paper.editPlayer()
      }
      PanelDivider()
      toggle("连接 Apple 音乐", $paper.connected, icon: "music.note")
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          Text(paper.track.title.isEmpty ? paper.track.status : paper.track.title)
            .font(.system(size: 12, weight: .medium))
          if !paper.track.artist.isEmpty {
            Text(paper.track.artist).font(.caption).foregroundStyle(.secondary)
          }
        }.lineLimit(1)
        Spacer(minLength: 0)
        Group {
          Button("上一首", systemImage: "backward.fill") { paper.request(.previous) }
          Button(paper.track.playing ? "暂停" : "播放", systemImage: paper.track.playing ? "pause.fill" : "play.fill") {
            paper.request(.toggle)
          }
          Button("下一首", systemImage: "forward.fill") { paper.request(.next) }
        }.labelStyle(.iconOnly).controlSize(.small).disabled(!paper.connected)
      }.frame(minHeight: 30)
      PanelDivider()
      Button {
        paper.dismissQuickPanel?()
        StudioWindowController.shared.show(section: .saver)
      } label: {
        HStack {
          Label("锁屏与屏保", systemImage: "lock.display")
          Spacer()
          Text(saver.status.badgeText).foregroundStyle(.secondary)
          Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }.font(.system(size: 13)).frame(height: 26).contentShape(Rectangle())
      }.buttonStyle(TactilePressButtonStyle(reduceMotion: quiet))
    }
    .padding(4)
    .onAppear { paper.setMusicPageVisible(true, quick: true) }
    .onDisappear { paper.setMusicPageVisible(false, quick: true) }
  }
}
