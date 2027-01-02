import AppKit
import SpriteKit
import WebKit

// Measure just this uniquely named probe and its WebKit helpers, never all WebKit processes.
private struct Usage {
    var cpu: UInt64 = 0
    var wakes: UInt64 = 0
    init(_ pids: Set<Int32>) throws {
        for pid in pids {
            var r = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &r) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4,
                    UnsafeMutableRawPointer($0).assumingMemoryBound(to: rusage_info_t?.self))
            }
            guard status == 0 else { throw ProbeError.lostProcess }
            cpu += r.ri_user_time + r.ri_system_time
            wakes += r.ri_interrupt_wkups
        }
    }
}
private enum ProbeError: Error { case lostProcess, notRendering, suspended }

@main @MainActor
struct EnergyProbe {
    private static func processes() throws -> Set<Int32> {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/lsappinfo")
        task.arguments = ["info", "-all"]
        task.standardOutput = pipe
        try task.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        task.waitUntilExit()
        let prefix = "\"" + ProcessInfo.processInfo.processName + " "
        var ids: Set<Int32> = [getpid()]
        var matched = Set<String>()
        for block in output.components(separatedBy: "\n\n") where
            block.hasPrefix(prefix) && block.contains("bundleID=\"com.apple.WebKit.") {
            if let part = block.components(separatedBy: "pid = ").dropFirst().first,
               let pid = Int32(part.prefix(while: { $0.isNumber })) {
                ids.insert(pid)
                for role in ["GPU", "WebContent"] where block.contains("bundleID=\"com.apple.WebKit.\(role)\"") {
                    matched.insert(role)
                }
            }
        }
        guard matched.count == 2 else { throw ProbeError.lostProcess }
        return ids
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                #if PLAYER_CASES
                if #available(macOS 26.0, *) { try await measurePlayer() }
                else { throw ProbeError.notRendering }
                #else
                try await measure()
                #endif
                exit(0)
            } catch {
                print("Invalid measurement:", error)
                exit(1)
            }
        }
        app.run()
    }

    #if PLAYER_CASES
    /// Exercise the production transparent surface without media access, a key window or input monitors.
    @available(macOS 26.0, *)
    private static func measurePlayer() async throws {
        guard let screen = NSScreen.screens.first, let domain = Bundle.main.bundleIdentifier,
              domain.hasPrefix("dev.dockpaper.probe."),
              let file = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Wallpaper")
        else { throw ProbeError.notRendering }
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let geometry = PlayerGeometry(screen: screen.frame, visible: screen.visibleFrame)
        let rect = geometry.rect(.standard)
        let power = PowerMonitor.currentSnapshot()
        let fps = power.wallpaperFPS(economy: true, pixels: screen.frame.width * screen.frame.height *
                                    screen.backingScaleFactor * screen.backingScaleFactor)
        guard fps > 0 else { throw ProbeError.suspended }
        let seconds = max(3, Int(ProcessInfo.processInfo.environment["SECONDS_PER_CASE"] ?? "") ?? 8)
        print("screen=\(screen.frame.size) @\(screen.backingScaleFactor)x \(power.powerSourceTitle) seconds=\(seconds)")
        print("thermal=\(power.thermalState.rawValue) fps=\(fps) displays=\(NSScreen.screens.count)")
        print("case cpu_percent interrupt_wakes_per_sec processes")
        let surface = PlayerSurface(file: file, frame: rect, editing: false) { _ in }
        defer { surface.close() }
        surface.panel.level = .floating
        surface.panel.alphaValue = 0.02
        for _ in 0..<100 where !surface.visible { try await Task.sleep(for: .milliseconds(50)) }
        guard surface.visible, surface.panel.ignoresMouseEvents else { throw ProbeError.notRendering }
        for _ in 0..<3 {
            for mode in ["still", "playing", "resize", "settled", "suspended"] {
                let playing = mode == "playing"
                var track = PaperTrack()
                track.title = "Demo"
                track.playing = playing
                surface.move(to: rect)
                surface.update(track: track, active: mode != "suspended", motion: playing, fps: fps)
                try await Task.sleep(for: .seconds(2))
                let ids = try processes()
                let start = try Usage(ids), t = mach_absolute_time()
                if mode == "resize" {
                    let clock = ContinuousClock()
                    let begin = clock.now
                    // Synthetic 24 Hz input, confined to the probe and stopped at the end of this case.
                    for i in 1...(24 * seconds) {
                        let phase = Double(i) * .pi / 48
                        let layout = PlayerPlacement(horizontal: 0.5 + 0.4 * sin(phase),
                                                     vertical: 0.5, scale: 0.8 + 0.2 * cos(phase))
                        surface.move(to: geometry.rect(layout))
                        try await clock.sleep(until: begin + .seconds(Double(i) / 24))
                    }
                } else {
                    try await Task.sleep(for: .seconds(seconds))
                }
                let elapsed = mach_absolute_time() - t, end = try Usage(ids)
                guard CGDisplayIsAsleep(CGMainDisplayID()) == 0, surface.visible,
                      PowerMonitor.currentSnapshot() == power, try ids == processes(),
                      screen.visibleFrame.insetBy(dx: 14, dy: 14) == geometry.area
                else { throw ProbeError.suspended }
                var scale = mach_timebase_info_data_t()
                mach_timebase_info(&scale)
                let duration = Double(elapsed) * Double(scale.numer) / Double(scale.denom) / 1e9
                let cpu = 100 * Double(end.cpu - start.cpu) / Double(elapsed)
                let wakes = Double(end.wakes - start.wakes) / duration
                print(mode, String(format: "%.2f %.2f", cpu, wakes), ids.count)
                fflush(nil)
            }
        }
    }
    #endif

    static func measure() async throws {
        guard CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { throw ProbeError.suspended }
        guard let screen = NSScreen.screens.first,
              let domain = Bundle.main.bundleIdentifier, domain.hasPrefix("dev.dockpaper.probe.")
        else { throw ProbeError.notRendering }
        defer { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let size = screen.frame.size
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.alphaValue = 0.02
        panel.level = .floating
        let web = WKWebView(frame: CGRect(origin: .zero, size: size))
        let sk = SKView(frame: CGRect(x: 0, y: 0, width: size.width, height: 210))
        sk.allowsTransparency = true
        sk.ignoresSiblingOrder = true
        panel.contentView?.addSubview(web)
        panel.contentView?.addSubview(sk)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let scene = DockOverlayScene(size: sk.bounds.size)
        sk.presentScene(scene)
        let rest = CGRect(x: size.width * 0.2, y: 9, width: size.width * 0.6, height: 64)
        scene.updateLayout(restingDockInScene: rest, liveDockInScene: rest, layoutTier: .full,
                           isMagnificationActive: false, isPointerInDockBand: false)
        scene.syncConfig()
        let file = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Wallpaper")!
        web.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
        for _ in 0..<200 {
            try await Task.sleep(for: .milliseconds(50))
            if !web.isLoading { break }
        }
        _ = try await web.evaluateJavaScript("""
          window.framesDrawn=0;
          const originalRender=render;
          render=function(...args){framesDrawn++;originalRender(...args)};true;
          """)
        let layout = PaperLayout(size: size, compact: false, position: 0.5)
        let power = PowerMonitor.currentSnapshot()
        #if ADAPTIVE_WALLPAPER
        let fps = power.wallpaperFPS(economy: AppConfig.shared.lowPowerMode,
            pixels: size.width * size.height * screen.backingScaleFactor * screen.backingScaleFactor)
        #else
        let fps = 30
        #endif
        let seconds = max(3, Int(ProcessInfo.processInfo.environment["SECONDS_PER_CASE"] ?? "") ?? 8)
        print("screen=\(size) @\(screen.backingScaleFactor)x \(PowerMonitor.currentSnapshot().powerSourceTitle) seconds=\(seconds)")
        print("thermal=\(power.thermalState.rawValue) fps=\(fps) displays=\(NSScreen.screens.count)")
        print("case cpu_percent interrupt_wakes_per_sec canvas_fps processes")
        let cases = ProcessInfo.processInfo.environment["BACKGROUND_ONLY"] == "1"
            ? ["background"] : ["paused", "dock", "wall", "both", "full"]
        var samples: [String: [(Double, Double)]] = [:]
        for round in 0..<3 {
            for mode in round == 1 ? Array(cases.reversed()) : cases {
                guard !power.shouldThrottleWallpaper, PowerMonitor.currentSnapshot() == power,
                      CGDisplayIsAsleep(CGMainDisplayID()) == 0 else {
                    throw ProbeError.suspended
                }
                let full = mode == "full"
                let wall = mode == "wall" || mode == "both" || full
                let dock = mode == "dock" || mode == "both" || full
                let level: Double = full ? 100 : 65
                let config = AppConfig.shared
                if config.snowLevel != level {
                    config.snowLevel = level
                    config.winter.decorations = full ? Set(Decoration.allCases) : WinterSettings().decorations
                    scene.syncConfig()
                }
                sk.isPaused = !dock
                scene.isPaused = !dock
                sk.preferredFramesPerSecond = scene.preferredFrameRate
                _ = try await web.evaluateJavaScript("""
                  sync({active:\(wall || mode == "background"),motion:true,fps:\(fps),show:\(mode != "background"),lock:false,purple:false,
                        x:\(layout.x),y:\(layout.y),z:\(layout.z),track:{status:"音乐未连接",playing:\(full),title:\(full)?"Demo":""}})
                  """)
                try await Task.sleep(for: .seconds(2))
                let ids = try processes()
                let first = try await web.evaluateJavaScript("framesDrawn") as! Int
                let previousFrame = scene.lastUpdateTime
                let start = try Usage(ids), t = mach_absolute_time()
                try await Task.sleep(for: .seconds(seconds))
                let elapsed = mach_absolute_time() - t, end = try Usage(ids)
                let last = try await web.evaluateJavaScript("framesDrawn") as! Int
                guard CGDisplayIsAsleep(CGMainDisplayID()) == 0,
                      screen.frame.size == size, PowerMonitor.currentSnapshot() == power,
                      try ids == processes(), panel.occlusionState.contains(.visible),
                      (scene.lastUpdateTime != previousFrame) == dock, (last > first) == wall
                else {
                    print(mode, ids, panel.occlusionState.rawValue, scene.lastUpdateTime ?? -1, previousFrame ?? -1, first, last)
                    throw ProbeError.notRendering
                }
                var scale = mach_timebase_info_data_t()
                mach_timebase_info(&scale)
                let duration = Double(elapsed) * Double(scale.numer) / Double(scale.denom) / 1e9
                let cpu = 100 * Double(end.cpu - start.cpu) / Double(elapsed)
                let wakes = Double(end.wakes - start.wakes) / duration
                let actualFPS = Double(last - first) / duration
                guard !wall || actualFPS >= Double(fps) * 0.8 else { throw ProbeError.notRendering }
                samples[mode, default: []].append((cpu, wakes))
                print(mode, String(format:"%.2f %.2f %.1f", cpu, wakes, actualFPS), ids.count)
                fflush(nil)
            }
        }
        for mode in cases {
            let cpu = samples[mode]!.map { $0.0 }.sorted()
            let wakes = samples[mode]!.map { $0.1 }.sorted()
            print("median", mode, String(format:"%.2f %.2f", cpu[1], wakes[1]))
        }
    }
}
