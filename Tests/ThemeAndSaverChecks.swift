import AppKit
import Foundation
import SwiftUI

@main
@MainActor
enum ThemeAndSaverChecks {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)

        try checkThemeMigrationAndPairing()
        try checkScreenSaverStateMachineAndRollback()
        try checkWallpaperStoreParser()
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

        let otherSaver = try indexPlist(
            provider: "com.apple.wallpaper.choice.screen-saver",
            relative: "file:///System/Library/Screen%20Savers/Random.saver"
        )
        precondition(ScreenSaverManager.parseWallpaperStoreSelection(data: otherSaver, installedURL: installed) == .notSelected)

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

        precondition(PowerSnapshot.musicPollInterval(connected: false, playing: true, visible: true, sleeping: false) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: true, sleeping: true) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: false, sleeping: false) == nil)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: false, visible: true, sleeping: false) == 6.0)
        precondition(PowerSnapshot.musicPollInterval(connected: true, playing: true, visible: true, sleeping: false) == 2.0)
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
