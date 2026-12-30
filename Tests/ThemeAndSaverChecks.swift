import AppKit
import Foundation
import SwiftUI

@main
@MainActor
enum ThemeAndSaverChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        precondition(ScreenSaverStatus.notInstalled.installTitle == "安装屏保")
        precondition(ScreenSaverStatus.outdated(installedVersion: "1", bundledVersion: "2").installTitle == "更新屏保")
        for state in [ScreenSaverStatus.confirmed, .pendingSelection, .failed("安装失败"), .unverifiable(reason: "待确认")] {
            precondition(state.installTitle == nil)
        }
        try checkThemeMigrationAndPairing()
        try checkScreenSaverStateMachineAndRollback()
        try checkWallpaperStoreParser()
        try checkWallpaperRestore()
        let timing = SaverTiming(idleSeconds: nil, acMinutes: 10, batteryMinutes: 2)
        precondition(timing.warning(for: 1200)?.contains("接电和电池") == true)
        precondition(timing.warning(for: 120)?.contains("电池") == true)
        precondition(timing.warning(for: 60) == nil && timing.warning(for: nil) == nil)
        precondition(timing.warning(for: 0) != nil)
        checkAppearanceMode()
        checkPowerPolicies()
        checkStudioWindowClampingAndSingleton()

        print("Theme migration, pairing, screen saver rollback, power policy, and Studio window checks passed.")
    }

    private static func checkThemeMigrationAndPairing() throws {
        // 1. Legacy violet user migrates cleanly without silently pairing a missing saver.
        let violetSuite = "dev.dockpaper.test.violet.\(UUID().uuidString)"
        let violetUD = UserDefaults(suiteName: violetSuite)!
        defer { violetUD.removePersistentDomain(forName: violetSuite) }
        violetUD.set(true, forKey: "paper.purple")
        violetUD.set(0.42, forKey: "paper.position")
        violetUD.set(true, forKey: "paper.compact")

        let violetStore = ThemeStore(defaults: violetUD)
        precondition(violetStore.preferences.desktopTheme == .violetMist)
        precondition(violetStore.preferences.saverTheme == nil)
        precondition(violetStore.preferences.pairingMode == .independent)
        precondition(violetStore.preferences.migratedFromLegacyPaper)
        precondition(violetUD.double(forKey: "paper.position") == 0.42)
        precondition(violetUD.bool(forKey: "paper.compact"))

        // Refusing to apply an unpaired theme as a full suite.
        let refused = violetStore.applyFullTheme(.violetMist, currentEnabled: true, currentPurple: true)
        precondition(!refused.didUpdateDesktop && refused.rollbackSnapshot == nil)
        precondition(violetStore.preferences.desktopTheme == .violetMist)

        // Switching to firstSnow as a full theme pairs desktop + saver and supports rollback.
        let applied = violetStore.applyFullTheme(.firstSnow, currentEnabled: false, currentPurple: true)
        precondition(applied.didUpdateDesktop && applied.needsSaverSetup)
        precondition(violetStore.preferences.desktopTheme == .firstSnow)
        precondition(violetStore.preferences.saverTheme == .firstSnow)
        precondition(violetStore.preferences.pairingMode == .synced)
        guard let snap = applied.rollbackSnapshot else {
            fatalError("Expected rollback snapshot after full theme apply")
        }
        violetStore.rollback(to: snap)
        precondition(violetStore.preferences.desktopTheme == .violetMist)
        precondition(violetStore.preferences.saverTheme == nil)
        precondition(violetStore.preferences.pairingMode == .independent)

        // 2. Legacy mist user migrates into synced firstSnow.
        let mistSuite = "dev.dockpaper.test.mist.\(UUID().uuidString)"
        let mistUD = UserDefaults(suiteName: mistSuite)!
        defer { mistUD.removePersistentDomain(forName: mistSuite) }
        mistUD.set(false, forKey: "paper.purple")
        let mistStore = ThemeStore(defaults: mistUD)
        precondition(mistStore.preferences.desktopTheme == .firstSnow)
        precondition(mistStore.preferences.saverTheme == .firstSnow)
        precondition(mistStore.preferences.pairingMode == .synced)

        // Turning sync off preserves both sides.
        mistStore.setPairingMode(.independent)
        precondition(mistStore.preferences.desktopTheme == .firstSnow)
        precondition(mistStore.preferences.saverTheme == .firstSnow)

        // Favorites toggle cleanly.
        let favBefore = mistStore.isFavorite(.violetMist)
        mistStore.toggleFavorite(.violetMist)
        precondition(mistStore.isFavorite(.violetMist) != favBefore)
    }

    private static func makeFakeSaver(at url: URL, version: String, movieData: Data) throws {
        let fm = FileManager.default
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "dev.dockpaper.snowkitten",
            "CFBundleName": "SnowKitten",
            "CFBundleVersion": version,
            "CFBundleShortVersionString": "1.\(version)",
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: contents.appendingPathComponent("Info.plist"))
        try movieData.write(to: resources.appendingPathComponent("Lock.mp4"))
    }

    private static func checkScreenSaverStateMachineAndRollback() throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent("dockpaper-saver-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        let bundled = temp.appendingPathComponent("Bundled/SnowKitten.saver", isDirectory: true)
        try makeFakeSaver(at: bundled, version: "2", movieData: Data("video-v2".utf8))

        let paths = SaverInstallPaths(
            bundledSaverURL: bundled,
            userScreenSaversDir: temp.appendingPathComponent("UserSavers", isDirectory: true),
            systemScreenSaversDir: temp.appendingPathComponent("SystemSavers", isDirectory: true),
            backupDir: temp.appendingPathComponent("Backup", isDirectory: true)
        )

        var probeResult: SaverSelectionProbeResult = .notSelected
        let manager = ScreenSaverManager(paths: paths, selectionProbe: { _ in probeResult })
        precondition(manager.status == .notInstalled)

        // Pre-install an older copy to verify outdated detection + transactional backup/rollback.
        try makeFakeSaver(at: paths.userInstalledSaverURL, version: "1", movieData: Data("video-v1".utf8))
        manager.refreshStatus()
        if case .outdated = manager.status {
            // expected
        } else {
            fatalError("Expected .outdated, got \(manager.status)")
        }

        precondition(manager.installOrUpdate())
        precondition(manager.status == .pendingSelection)
        precondition(manager.canRollbackInstall)

        probeResult = .unverifiable(reason: "test")
        manager.refreshStatus()
        if case .unverifiable = manager.status {
            // expected
        } else {
            fatalError("Expected .unverifiable, got \(manager.status)")
        }

        probeResult = .selected
        manager.refreshStatus()
        precondition(manager.status == .confirmed)

        // Rollback restores v1 -> status goes back to outdated.
        precondition(manager.rollbackLastInstall())
        if case .outdated = manager.status {
            // expected
        } else {
            fatalError("Expected .outdated after rollback, got \(manager.status)")
        }

        precondition(!manager.rollbackLastInstall())
        try fm.moveItem(at: paths.userInstalledSaverURL, to: paths.legacyURL)
        // A file in the backup directory's place must not cause deletion of the old plug-in.
        try fm.removeItem(at: paths.backupDir)
        try Data("blocked".utf8).write(to: paths.backupDir)
        precondition(!manager.installOrUpdate())
        precondition(ScreenSaverManager.readMetadata(from: paths.legacyURL)?.version == "1")
        try fm.removeItem(at: paths.backupDir)
        precondition(manager.installOrUpdate())
        precondition(!fm.fileExists(atPath: paths.legacyURL.path))
        precondition(manager.rollbackLastInstall())
        precondition(ScreenSaverManager.readMetadata(from: paths.legacyURL)?.version == "1")
        try fm.removeItem(at: paths.legacyURL)
        precondition(manager.installOrUpdate())
        precondition(manager.rollbackLastInstall())
        precondition(manager.status == .notInstalled)
    }

    private static func checkWallpaperRestore() throws {
        typealias State = SystemWallpaperManager.ImageState
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = root.appendingPathComponent("Store")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let first = root.appendingPathComponent("Desktop.png")
        let poster = URL(fileURLWithPath: fm.currentDirectoryPath + "/Saver/LockStill.png")
        try fm.copyItem(at: URL(fileURLWithPath: fm.currentDirectoryPath + "/Saver/preview.png"), to: first)
        let original = State(display: "main", url: first, options: Data([7]))
        let wallpaperConfig = try PropertyListSerialization.data(fromPropertyList:
            ["type": "imageFile", "url": ["relative": first.absoluteString]], format: .binary, options: 0)
        for shuffle in ["$null", "rotating"] {
            let store = try PropertyListSerialization.data(fromPropertyList: ["SystemDefault": ["Desktop": [
                "Content": ["Choices": [["Provider": "com.apple.wallpaper.choice.image", "Configuration": wallpaperConfig]],
                            "Shuffle": shuffle]]]], format: .binary, options: 0)
            precondition(SystemWallpaperManager.fixedImage(first, in: store) == (shuffle == "$null"))
        }
        final class Desktop {
            var state: State?
            var writes = 0
            var reject = false
        }
        let screen = Desktop()
        @MainActor func manager() -> SystemWallpaperManager {
            SystemWallpaperManager(root: store, poster: poster, read: { screen.state }, write: {
                screen.writes += 1
                if screen.reject { throw CocoaError(.fileWriteNoPermission) }
                screen.state = $0
            })
        }
        screen.state = State(display: "main", url: URL(fileURLWithPath: "/System/Library/CoreServices/DefaultDesktop.heic"), options: Data())
        let sync = manager()
        let aerial = screen.state!
        precondition(!sync.apply(confirmed: aerial) && screen.writes == 0)
        if aerial.isSystemAerial {
            precondition(sync.canApply && sync.apply(confirmed: aerial, acceptStillOnly: true))
            let restart = manager()
            precondition(restart.canRestore && restart.restoresStillOnly)
            precondition(restart.restore() && screen.state == aerial)
        }
        screen.state = State(display: "main", url: first, options: Data(), isSinglePicture: false)
        sync.refresh()
        precondition(!sync.canApply && !sync.apply(confirmed: screen.state!, acceptStillOnly: true))
        screen.state = original
        sync.refresh()
        precondition(sync.canApply && !sync.restore())
        screen.reject = true
        precondition(!sync.apply(confirmed: original) && screen.state == original && sync.canApply)
        screen.reject = false
        precondition(sync.apply(confirmed: original))
        // Exercise quit and recovery through an isolated fake desktop. Never
        // launch settings, terminate the app, or write to a real display.
        let config = AppConfig.shared
        let prior = UserDefaults.standard.object(forKey: QuitBehavior.key)
        defer {
            config.quitBehavior = .keep
            UserDefaults.standard.set(prior, forKey: QuitBehavior.key)
        }
        var prompts = 0
        var settingsOpened = false
        func run(_ choice: ExitFlow.Choice, manual: Bool = false) -> Bool {
            ExitFlow.run(manual: manual, config: config, wallpaper: sync, prompt: { _, _, choices in
                prompts += 1
                precondition(choices.contains(choice))
                return choice
            }, settings: { settingsOpened = true })
        }
        UserDefaults.standard.set("unknown", forKey: QuitBehavior.key)
        precondition(QuitBehavior.load(from: .standard) == .keep)
        let before = screen.state
        config.quitBehavior = .keep
        precondition(run(.cancel) && prompts == 0 && screen.state == before)
        config.quitBehavior = .ask
        precondition(QuitBehavior.load(from: .standard) == .ask)
        precondition(!run(.cancel) && run(.keep) && screen.state == before)
        precondition(!run(.settings, manual: true) && settingsOpened && screen.state == before)
        let changed = State(display: "main", url: poster, options: Data())
        let writesBeforePrompt = screen.writes
        var attempts = 0
        let shouldQuit = ExitFlow.run(manual: false, config: config, wallpaper: sync, prompt: { _, _, _ in
            attempts += 1
            screen.state = changed
            return attempts == 1 ? .restoreQuit : .cancel
        })
        precondition(!shouldQuit && attempts == 2 && screen.state == changed && screen.writes == writesBeforePrompt)
        screen.state = before
        config.quitBehavior = .restore
        screen.reject = true
        precondition(!run(.cancel) && sync.canRestore)
        precondition(run(.keep) && sync.canRestore)
        screen.reject = false
        screen.state = State(display: "main", url: poster, options: Data())
        precondition(!run(.cancel) && screen.state?.url == poster)
        screen.state = before
        let count = prompts
        precondition(run(.cancel) && screen.state == original && prompts == count)
        precondition(run(.cancel) && prompts == count)
        config.quitBehavior = .ask
        precondition(!run(.cancel) && run(.keep))
        precondition(sync.apply(confirmed: original))
        precondition(run(.restoreQuit) && screen.state == original && !config.allEffectsPaused)
        precondition(sync.apply(confirmed: original))
        precondition(!run(.restore, manual: true) && config.allEffectsPaused && screen.state == original)
        config.allEffectsPaused = false
        precondition(sync.apply(confirmed: original))
        let managed = screen.state!
        let relaunched = manager()
        precondition(relaunched.canRestore && !relaunched.canApply)
        screen.state = State(display: "another", url: managed.url, options: Data())
        precondition(!relaunched.restore())
        screen.state = State(display: "main", url: poster, options: Data())
        precondition(!relaunched.restore() && screen.state?.url == poster)
        screen.state = managed
        screen.reject = true
        precondition(!relaunched.restore() && relaunched.canRestore)
        screen.reject = false
        precondition(relaunched.restore() && screen.state == original && !relaunched.canRestore)
        precondition(sync.apply(confirmed: original))
        try fm.removeItem(at: first)
        precondition(manager().restore())
        precondition(screen.state?.options == original.options && screen.state?.url != first)
        precondition(fm.fileExists(atPath: screen.state!.url.path))
    }

    private static func checkWallpaperStoreParser() throws {
        let installed = URL(fileURLWithPath: "/Users/test/Library/Screen Savers/SnowKitten.saver")

        func indexPlist(provider: String, relative: String?) throws -> Data {
            let cfg: Data
            if let relative {
                cfg = try PropertyListSerialization.data(
                    fromPropertyList: ["module": ["relative": relative]],
                    format: .binary,
                    options: 0
                )
            } else {
                cfg = Data()
            }
            let root: [String: Any] = [
                "AllSpacesAndDisplays": [
                    "Idle": [
                        "Content": [
                            "Choices": [
                                ["Provider": provider, "Configuration": cfg]
                            ]
                        ]
                    ]
                ]
            ]
            return try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
        }

        let matched = try indexPlist(
            provider: "com.apple.wallpaper.choice.screen-saver",
            relative: "file:///Users/test/Library/Screen%20Savers/SnowKitten.saver"
        )
        precondition(ScreenSaverManager.parseWallpaperStoreSelection(data: matched, installedURL: installed) == .selected)

        let wrongDirectory = try indexPlist(provider: "com.apple.wallpaper.choice.screen-saver",
                                              relative: "file:///tmp/SnowKitten.saver")
        precondition(ScreenSaverManager.parseWallpaperStoreSelection(data: wrongDirectory, installedURL: installed) == .notSelected)
        let otherSaver = try indexPlist(
            provider: "com.apple.wallpaper.choice.screen-saver",
            relative: "file:///System/Library/Screen%20Savers/Random.saver"
        )
        precondition(ScreenSaverManager.parseWallpaperStoreSelection(data: otherSaver, installedURL: installed) == .notSelected)

        // macOS 27.3.1 stores the Chinese module URL in multiple scopes.
        let cat = URL(fileURLWithPath: "/tmp/初雪橘猫.saver")
        func section(_ url: URL) throws -> [String: Any] {
            let data = try indexPlist(provider: "com.apple.wallpaper.choice.screen-saver",
                                      relative: url.absoluteString)
            let root = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
            return root["AllSpacesAndDisplays"] as! [String: Any]
        }
        func probe(_ store: [String: Any]) throws -> SaverSelectionProbeResult? {
            let data = try PropertyListSerialization.data(fromPropertyList: store, format: .binary, options: 0)
            return ScreenSaverManager.parseWallpaperStoreSelection(data: data, installedURL: cat)
        }
        let chosen = try section(cat)
        var store: [String: Any] = ["Spaces": ["A": ["Default": chosen, "Displays": ["one": chosen]]]]
        let scoped = try probe(store)
        precondition(scoped == .selected)
        store["AllSpacesAndDisplays"] = chosen
        store["SystemDefault"] = chosen
        store["Displays"] = ["one": chosen]
        let consistent = try probe(store)
        precondition(consistent == .selected)
        store["Spaces"] = ["B": ["Displays": ["two": try section(installed)]]]
        guard case .unverifiable = try probe(store) else { fatalError("Conflicting Space selection") }
        store["Spaces"] = ["B": ["Default": ["Idle": ["Content": ["Choices": []]]]]]
        guard case .unverifiable = try probe(store) else { fatalError("Ambiguous Space selection") }

        let nonSaver = try indexPlist(provider: "com.apple.wallpaper.choice.aerials", relative: nil)
        precondition(ScreenSaverManager.parseWallpaperStoreSelection(data: nonSaver, installedURL: installed) == .notSelected)

        precondition(ScreenSaverManager.parseWallpaperStoreSelection(data: Data("bad".utf8), installedURL: installed) == nil)
    }

    private static func checkAppearanceMode() {
        precondition(AppearanceMode.system.nsAppearance == nil)
        precondition(AppearanceMode.light.nsAppearance?.name == .aqua)
        precondition(AppearanceMode.dark.nsAppearance?.name == .darkAqua)

        let iconPath = FileManager.default.currentDirectoryPath + "/assets/AppIcon.icns"
        guard let icon = NSImage(contentsOfFile: iconPath) else {
            fatalError("Expected valid assets/AppIcon.icns")
        }
        precondition(icon.size.width >= 128 && icon.size.height >= 128)
    }

    private static func checkPowerPolicies() {
        precondition(!PowerSnapshot(thermalState: .nominal, isOnBattery: false, isSystemLowPower: false).shouldThrottleWallpaper)
        precondition(!PowerSnapshot(thermalState: .fair, isOnBattery: true, isSystemLowPower: false).shouldThrottleWallpaper)
        precondition(PowerSnapshot(thermalState: .serious, isOnBattery: false, isSystemLowPower: false).shouldThrottleWallpaper)
        precondition(PowerSnapshot(thermalState: .critical, isOnBattery: false, isSystemLowPower: false).shouldThrottleWallpaper)
        precondition(PowerSnapshot(thermalState: .nominal, isOnBattery: false, isSystemLowPower: true).shouldThrottleWallpaper)

        var env = EnvironmentSnapshot()
        for flag in [\EnvironmentSnapshot.isSystemSleeping, \.isScreenSleeping, \.isSessionInactive,
                     \.isSystemLowPower, \.isDockHidden, \.isFullscreen] {
            env[keyPath: flag] = true
            precondition(env.desktopSuspended)
            env[keyPath: flag] = false
            precondition(!env.desktopSuspended)
        }
        env.isScreenSleeping = true
        env.isSystemSleeping = true
        env.isSystemSleeping = false
        precondition(env.desktopSuspended)
        let normal = PowerSnapshot()
        let battery = PowerSnapshot(isOnBattery: true)
        precondition(normal.wallpaperFPS(economy: false, pixels: 6e6) == 30)
        precondition(normal.wallpaperFPS(economy: true, pixels: 6e6) == 24)
        precondition(normal.wallpaperFPS(economy: true, pixels: 14e6) == 20)
        precondition(battery.wallpaperFPS(economy: true, pixels: 6e6) == 15)
        precondition(battery.dockCap == 30 && normal.dockCap == 60)
        for heat in [ProcessInfo.ThermalState.serious, .critical] {
            let hot = PowerSnapshot(thermalState: heat)
            precondition(hot.wallpaperFPS(economy: false, pixels: 6e6) == 0 && hot.dockCap <= 15)
        }
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: true, sleeping: false, running: false, denied: false) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: true, sleeping: false, running: true, denied: true) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: false, playing: true, visible: true, sleeping: false, running: true, denied: false) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: true, sleeping: true, running: true, denied: false) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: false, sleeping: false, running: true, denied: false) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: false, visible: true, sleeping: false, running: true, denied: false) == 6.0)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: true, sleeping: false, running: true, denied: false) == 2.0)
    }

    private static func checkStudioWindowClampingAndSingleton() {
        let displays: [CGRect] = [
            CGRect(x: 0, y: 0, width: 1280, height: 775),   // 13" Air / compact
            CGRect(x: 0, y: 0, width: 1440, height: 875),   // 13" Air / Pro
            CGRect(x: 0, y: 0, width: 1470, height: 924),   // 13.6" Air (notch)
            CGRect(x: 0, y: 0, width: 1512, height: 949),   // 14" Pro (notch)
            CGRect(x: 0, y: 0, width: 1710, height: 1074),  // 15" Air (notch)
            CGRect(x: 0, y: 0, width: 1728, height: 1079),  // 16" Pro (notch)
        ]
        for visible in displays {
            let frame = StudioWindowController.clampedInitialFrame(for: visible)
            precondition(visible.contains(frame), "Window clipped on \(visible): \(frame)")
            precondition(frame.width <= 1060 && frame.height <= 720)
        }

        // Light & dark offscreen StudioView sanity check + singleton reuse.
        let controller = StudioWindowController.shared
        controller.show(section: .overview)
        let firstWindow = controller.window
        precondition(firstWindow != nil)
        controller.show(section: .saver)
        precondition(controller.window === firstWindow, "StudioWindowController must reuse a single window")
        precondition(controller.selectedSection == .saver)
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            firstWindow?.appearance = NSAppearance(named: appearance)
            firstWindow?.contentView?.layoutSubtreeIfNeeded()
        }
        firstWindow?.close()
        precondition(controller.window == nil)
    }
}
