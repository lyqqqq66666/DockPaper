import AppKit
import CryptoKit
import Foundation

enum ScreenSaverStatus: Equatable, Sendable {
    case notInstalled
    case outdated(installedVersion: String, bundledVersion: String)
    case pendingSelection
    case unverifiable(reason: String)
    case confirmed
    case failed(String)

    var badgeText: String {
        switch self {
        case .notInstalled: return "未安装"
        case .outdated: return "版本过旧"
        case .pendingSelection: return "待系统选择"
        case .unverifiable: return "待确认"
        case .confirmed: return "系统已选"
        case .failed: return "失败"
        }
    }

    var detailText: String {
        switch self {
        case .notInstalled:
            return "应用已内置「初雪橘猫」，但尚未安装到当前用户的屏幕保护程序目录。"
        case .outdated(let installed, let bundled):
            return "已安装版本（\(installed)）与当前应用内置版本（\(bundled)）不一致，建议更新。"
        case .pendingSelection:
            return "已安装最新版本。请前往「系统设置 → 墙纸 → 屏幕保护程序 → 自定义 → 其他」选择「初雪橘猫」，切换后这里会自动更新。"
        case .unverifiable(let reason):
            return "已安装最新版本，但无法可靠确认系统当前是否选中：\(reason)"
        case .confirmed:
            return "系统已选中「初雪橘猫」。实际播放和锁屏背景需分别查看。"
        case .failed(let message):
            return message
        }
    }

    var isInstalledAndCurrent: Bool {
        switch self {
        case .pendingSelection, .unverifiable, .confirmed: return true
        case .notInstalled, .outdated, .failed: return false
        }
    }
}

struct SaverBundleMetadata: Equatable, Sendable {
    let bundleID: String
    let version: String
    let shortVersion: String
    let movieHash: String?
    let movieBytes: Int64?

    var displayVersion: String {
        shortVersion.isEmpty ? version : "\(shortVersion) (\(version))"
    }
}

struct SaverInstallPaths: Sendable {
    let bundledSaverURL: URL?
    let userScreenSaversDir: URL
    let systemScreenSaversDir: URL
    let backupDir: URL

    var userInstalledSaverURL: URL {
        userScreenSaversDir.appendingPathComponent("初雪橘猫.saver", isDirectory: true)
    }

    var legacyURL: URL {
        userScreenSaversDir.appendingPathComponent("SnowKitten.saver", isDirectory: true)
    }

    var systemInstalledSaverURL: URL {
        systemScreenSaversDir.appendingPathComponent("SnowKitten.saver", isDirectory: true)
    }

    static var production: SaverInstallPaths {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let appSupport = home.appendingPathComponent("Library/Application Support/DockPaper/Backup", isDirectory: true)
        return SaverInstallPaths(
            bundledSaverURL: Bundle.main.url(forResource: "SnowKitten", withExtension: "saver"),
            userScreenSaversDir: home.appendingPathComponent("Library/Screen Savers", isDirectory: true),
            systemScreenSaversDir: URL(fileURLWithPath: "/Library/Screen Savers", isDirectory: true),
            backupDir: appSupport
        )
    }
}

enum SaverSelectionProbeResult: Equatable, Sendable {
    case selected
    case notSelected
    case unverifiable(reason: String)
}

@MainActor
final class ScreenSaverManager: ObservableObject {
    static let shared = ScreenSaverManager()

    @Published private(set) var status: ScreenSaverStatus = .notInstalled
    @Published private(set) var installedPath: URL?
    @Published private(set) var installedMetadata: SaverBundleMetadata?
    @Published private(set) var bundledMetadata: SaverBundleMetadata?
    @Published private(set) var canRollbackInstall = false
    @Published var lastActionMessage: String = ""

    private let paths: SaverInstallPaths
    private let selectionProbe: (URL) -> SaverSelectionProbeResult
    private struct Installation {
        let previous: URL?
        let backup: URL?
        let installed: SaverBundleMetadata
    }
    private var undo: Installation?
    private var storeWatcher: DispatchSourceFileSystemObject?
    private var storeDirFD: Int32 = -1
    private var pendingRefresh: DispatchWorkItem?

    init(
        paths: SaverInstallPaths = .production,
        selectionProbe: @escaping (URL) -> SaverSelectionProbeResult = ScreenSaverManager.defaultSelectionProbe
    ) {
        self.paths = paths
        self.selectionProbe = selectionProbe
        refreshStatus()
    }

    /// Watches `~/Library/Application Support/com.apple.wallpaper/Store` for atomic plist updates
    /// so switching screen savers in System Settings updates DockPaper in real time with 0% polling CPU.
    func startWatching() {
        guard storeWatcher == nil else { return }
        let storeDir = Self.wallpaperStoreDirURL
        guard FileManager.default.fileExists(atPath: storeDir.path) else { return }
        let fd = open(storeDir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        storeDirFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .attrib, .extend, .delete],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pendingRefresh?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.refreshStatus()
                    }
                }
                self.pendingRefresh = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
            }
        }
        source.setCancelHandler { [fd] in
            close(fd)
        }
        storeWatcher = source
        source.resume()
    }

    func stopWatching() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        storeWatcher?.cancel()
        storeWatcher = nil
        storeDirFD = -1
    }

    func refreshStatus() {
        let fm = FileManager.default
        bundledMetadata = paths.bundledSaverURL.flatMap(Self.readMetadata(from:))

        let local = [paths.userInstalledSaverURL, paths.legacyURL].filter { fm.fileExists(atPath: $0.path) }
        let targetURL = local.first ?? [paths.systemInstalledSaverURL,
            paths.systemScreenSaversDir.appendingPathComponent("初雪橘猫.saver")]
            .first { fm.fileExists(atPath: $0.path) }
        if local.count > 1 {
            installedPath = local.first
            installedMetadata = nil
            status = .failed("检测到中英文两个副本。请在访达核对后只保留一个。")
            return
        }

        installedPath = targetURL
        guard let targetURL else {
            installedMetadata = nil
            status = .notInstalled
            return
        }

        guard let installed = Self.readMetadata(from: targetURL) else {
            installedMetadata = nil
            status = .failed("无法读取屏保版本，请在访达检查已安装的副本。")
            return
        }
        installedMetadata = installed

        if let bundled = bundledMetadata, !Self.isMetadataMatching(installed: installed, bundled: bundled) {
            status = .outdated(installedVersion: installed.displayVersion, bundledVersion: bundled.displayVersion)
            return
        }

        switch selectionProbe(targetURL) {
        case .selected:
            status = .confirmed
        case .notSelected:
            status = .pendingSelection
        case .unverifiable(let reason):
            status = .unverifiable(reason: reason)
        }
    }

    // Stage and verify the new bundle before moving an existing installation.
    @discardableResult
    func installOrUpdate() -> Bool {
        let fm = FileManager.default
        let dest = paths.userInstalledSaverURL
        let existing = [dest, paths.legacyURL].filter { fm.fileExists(atPath: $0.path) }
        guard existing.count <= 1, let source = paths.bundledSaverURL,
              let expected = Self.readMetadata(from: source),
              expected.bundleID == "dev.dockpaper.snowkitten", (expected.movieBytes ?? 0) > 0,
              existing.allSatisfy({ Self.readMetadata(from: $0)?.bundleID == expected.bundleID })
        else { return failure("请核对内置资源和已安装的副本，未替换任何文件。") }

        let work = paths.backupDir.appendingPathComponent(UUID().uuidString)
        let stage = work.appendingPathComponent("Staged.saver")
        let backup = work.appendingPathComponent("Previous.saver")
        var moved = false
        do {
            try fm.createDirectory(at: paths.userScreenSaversDir, withIntermediateDirectories: true)
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            try fm.copyItem(at: source, to: stage)
            guard Self.readMetadata(from: stage) == expected else { throw CocoaError(.fileReadCorruptFile) }
            if let original = existing.first {
                try fm.moveItem(at: original, to: backup)
                moved = true
            }
            try fm.moveItem(at: stage, to: dest)
            undo = Installation(previous: existing.first, backup: moved ? backup : nil, installed: expected)
            canRollbackInstall = true
            refreshStatus()
            lastActionMessage = "已安装「初雪橘猫」。请在系统设置中核对选择，旧版升级后可能需要重新选中。"
            return true
        } catch {
            try? fm.removeItem(at: stage)
            if moved, let original = existing.first {
                do { try fm.moveItem(at: backup, to: original) }
                catch { return failure("安装中断，原件保留在 " + backup.path) }
            }
            return failure("安装失败，原有副本未替换。" + error.localizedDescription)
        }
    }

    private func failure(_ message: String) -> Bool {
        lastActionMessage = message
        status = .failed(message)
        return false
    }

    @discardableResult
    func rollbackLastInstall() -> Bool {
        guard let undo else { return false }
        let fm = FileManager.default
        let dest = paths.userInstalledSaverURL
        guard Self.readMetadata(from: dest) == undo.installed,
              !fm.fileExists(atPath: paths.legacyURL.path) else {
            return failure("屏保已被其他操作更改，未覆盖当前副本。")
        }
        let held = paths.backupDir.appendingPathComponent(UUID().uuidString)
        do {
            if let backup = undo.backup, let original = undo.previous {
                guard Self.readMetadata(from: backup)?.bundleID == undo.installed.bundleID else {
                    return failure("找不到完整的旧版备份，已保留当前副本。")
                }
                try fm.moveItem(at: dest, to: held)
                do { try fm.moveItem(at: backup, to: original) }
                catch {
                    do { try fm.moveItem(at: held, to: dest) }
                    catch { return failure("撤回中断，当前副本保留在 " + held.path) }
                    throw error
                }
                try? fm.removeItem(at: held)
            } else {
                try fm.removeItem(at: dest)
            }
            self.undo = nil
            canRollbackInstall = false
            refreshStatus()
            lastActionMessage = "已撤回本次安装，请重新核对系统的屏保选择。"
            return true
        } catch {
            return failure("撤回失败。" + error.localizedDescription)
        }
    }

    /// Plays the bundled 10s silent preview movie. Explicitly NOT locking the Mac.
    @discardableResult
    func playPreview() -> Bool {
        guard let url = Bundle.main.url(
            forResource: "Lock",
            withExtension: "mp4",
            subdirectory: "SnowKitten.saver/Contents/Resources"
        ) else {
            lastActionMessage = "未找到内置演示视频 Lock.mp4。"
            return false
        }
        let ok = NSWorkspace.shared.open(url)
        lastActionMessage = ok ? "已打开 10 秒无声演示视频（这只是演示，不会锁屏）。" : "无法打开演示视频。"
        return ok
    }

    /// Reveals the bundled `.saver` file in Finder.
    func revealBundledSaver() {
        if let url = paths.bundledSaverURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            lastActionMessage = "应用内未找到 SnowKitten.saver。"
        }
    }

    /// Reveals the installed `.saver` file in Finder if present.
    func revealInstalledSaver() {
        guard let installedPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([installedPath])
    }

    /// Launches the public system ScreenSaverEngine.app. Does not lock the Mac or alter password policy.
    @discardableResult
    func startScreenSaver() -> Bool {
        let engine = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
        guard FileManager.default.fileExists(atPath: engine.path) else {
            lastActionMessage = "当前系统未找到 ScreenSaverEngine.app，请从系统设置中预览屏保。"
            return false
        }
        let ok = NSWorkspace.shared.open(engine)
        lastActionMessage = ok
            ? "已请求启动系统屏幕保护程序（实际显示取决于系统当前选中的屏保）。"
            : "无法启动系统屏幕保护程序，请在系统设置中手动点击预览。"
        return ok
    }

    /// Opens macOS Wallpaper / Screen Saver settings pane.
    func openSystemScreenSaverSettings() {
        SystemPane.wallpaper.open()
        lastActionMessage = "请在「系统设置 → 墙纸 → 屏幕保护程序 → 自定义 → 其他」中选择「初雪橘猫」，选中后这里会自动检测更新。"
    }

    /// Public, non-private-API lock guidance string (never uses SACLockScreenImmediate).
    static var lockGuidanceMessage: String {
        "为保持零私有 API 与开源安全，立即锁屏由 macOS 系统完成：请按快捷键 ⌃⌘Q（Control + Command + Q），或点左上角 苹果菜单 → 锁定屏幕。播放演示视频不会锁定电脑。"
    }

    // MARK: - Metadata & Conservative Selection Probe

    static func readMetadata(from saverURL: URL) -> SaverBundleMetadata? {
        let plistURL = saverURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = dict["CFBundleIdentifier"] as? String else {
            return nil
        }
        let version = (dict["CFBundleVersion"] as? String) ?? ""
        let shortVersion = (dict["CFBundleShortVersionString"] as? String) ?? ""
        let movieURL = saverURL.appendingPathComponent("Contents/Resources/Lock.mp4")
        var movieBytes: Int64?
        var movieHash: String?
        if let attrs = try? FileManager.default.attributesOfItem(atPath: movieURL.path),
           let size = attrs[.size] as? NSNumber {
            movieBytes = size.int64Value
        }
        if let movieData = try? Data(contentsOf: movieURL, options: .mappedIfSafe) {
            let digest = SHA256.hash(data: movieData)
            movieHash = digest.map { String(format: "%02x", $0) }.joined()
        }
        return SaverBundleMetadata(
            bundleID: bundleID,
            version: version,
            shortVersion: shortVersion,
            movieHash: movieHash,
            movieBytes: movieBytes
        )
    }

    static func isMetadataMatching(installed: SaverBundleMetadata, bundled: SaverBundleMetadata) -> Bool {
        if installed.bundleID != bundled.bundleID { return false }
        if installed.version != bundled.version || installed.shortVersion != bundled.shortVersion { return false }
        if let bHash = bundled.movieHash, let iHash = installed.movieHash {
            return iHash == bHash
        }
        return installed.movieBytes == bundled.movieBytes
    }

    nonisolated static var wallpaperStoreDirURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store", isDirectory: true)
    }

    nonisolated static var wallpaperStoreIndexURL: URL {
        wallpaperStoreDirURL.appendingPathComponent("Index.plist", isDirectory: false)
    }

    /// Parses macOS 14–26 `com.apple.wallpaper/Store/Index.plist` cleanly (read-only, zero private APIs).
    /// Returns `nil` when the plist is absent or has an unrecognized schema so callers can fall back honestly.
    nonisolated static func parseWallpaperStoreSelection(
        data: Data,
        installedURL: URL
    ) -> SaverSelectionProbeResult? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }

        let targetPath = installedURL.standardizedFileURL.path
        let sections: [String] = ["AllSpacesAndDisplays", "SystemDefault"]
        var sawIdleSection = false

        for key in sections {
            guard let section = root[key] as? [String: Any],
                  let idle = section["Idle"] as? [String: Any],
                  let content = idle["Content"] as? [String: Any],
                  let choices = content["Choices"] as? [[String: Any]],
                  let first = choices.first,
                  let provider = first["Provider"] as? String else {
                continue
            }
            sawIdleSection = true
            guard provider == "com.apple.wallpaper.choice.screen-saver" else {
                return .notSelected
            }
            if let cfgData = first["Configuration"] as? Data,
               !cfgData.isEmpty,
               let cfg = try? PropertyListSerialization.propertyList(from: cfgData, format: nil) as? [String: Any],
               let module = cfg["module"] as? [String: Any],
               let relative = module["relative"] as? String {
                if let url = URL(string: relative), url.isFileURL {
                    let chosenPath = url.standardizedFileURL.path
                    if chosenPath == targetPath {
                        return .selected
                    }
                    return .notSelected
                }
                return .unverifiable(reason: "无法解析屏保路径。")
            }
        }

        return sawIdleSection ? .unverifiable(reason: "系统墙纸配置中未包含屏保路径字段。") : nil
    }

    /// Reads macOS 14–26 Wallpaper Store `Index.plist` first, then falls back to legacy `com.apple.screensaver`.
    /// Returns `.unverifiable` honestly if neither source can confirm the selected screen saver.
    nonisolated static func defaultSelectionProbe(installedURL: URL) -> SaverSelectionProbeResult {
        if let data = try? Data(contentsOf: wallpaperStoreIndexURL),
           let parsed = parseWallpaperStoreSelection(data: data, installedURL: installedURL) {
            return parsed
        }
        let domain = "com.apple.screensaver"
        if let defs = UserDefaults(suiteName: domain),
           let module = defs.dictionary(forKey: "moduleDict") {
            let name = (module["moduleName"] as? String) ?? ""
            let path = (module["path"] as? String) ?? ""
            if path == installedURL.path {
                return .selected
            }
            if !path.isEmpty || (!name.isEmpty && name != "SnowKitten" && name != "初雪橘猫") {
                return .notSelected
            }
        }
        return .unverifiable(reason: "无法读取系统屏保配置，请在系统设置中核对。")
    }
}
