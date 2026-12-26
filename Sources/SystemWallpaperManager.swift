import AppKit
import ImageIO

/// A desktop image is not proof of what loginwindow will render.
@MainActor
final class SystemWallpaperManager: ObservableObject {
    struct ImageState: Codable, Equatable {
        let display: String
        let url: URL
        let options: Data

        var isSinglePicture = true

        // Keyed archives may order equivalent dictionary keys differently.
        static func == (lhs: Self, rhs: Self) -> Bool {
            guard lhs.url == rhs.url, lhs.display == rhs.display,
                  lhs.isSinglePicture == rhs.isSinglePicture else { return false }
            if lhs.options == rhs.options { return true }
            guard let a = try? lhs.decodedOptions(), let b = try? rhs.decodedOptions() else { return false }
            return (a as NSDictionary).isEqual(to: b)
        }

        func decodedOptions() throws -> [String: Any] {
            if options.isEmpty { return [:] }
            guard let saved = try NSKeyedUnarchiver.unarchivedObject(
                ofClasses: [NSDictionary.self, NSString.self, NSNumber.self, NSColor.self],
                from: options) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
            return saved
        }

        // The system default may represent an aerial. Its still image can be
        // backed up, but the desktop URL cannot restore the motion settings.
        var isSystemAerial: Bool {
            guard url.isFileURL else { return false }
            let path = url.resolvingSymlinksInPath()
            return path.path == "/System/Library/Wallpapers/.default/DefaultAerial.heic"
                && CGImageSourceCreateWithURL(path as CFURL, nil) != nil
        }

        var restorable: Bool {
            let path = url.resolvingSymlinksInPath()
            guard isSinglePicture, url.isFileURL, !path.path.hasPrefix("/System/"),
                  ["png","jpeg","jpg"].contains(path.pathExtension.lowercased()),
                  let src = CGImageSourceCreateWithURL(path as CFURL, nil),
                  CGImageSourceGetCount(src) == 1 else { return false }
            return true
        }
    }

    private struct Receipt: Codable {
        let original: ImageState
        let folder: UUID
        func target(in root: URL) -> URL {
            root.appendingPathComponent(folder.uuidString).appendingPathComponent("初雪橘猫.png")
        }
        func backup(in root: URL) -> URL {
            target(in: root).deletingLastPathComponent().appendingPathComponent("Original." + original.url.pathExtension)
        }
    }

    static let shared = SystemWallpaperManager(
        root: URL.applicationSupportDirectory.appendingPathComponent("DockPaper/Wallpaper"),
        poster: Bundle.main.url(forResource: "LockStill", withExtension: "png",
                                subdirectory: "SnowKitten.saver/Contents/Resources"),
        read: current, write: setImage
    )

    @Published private(set) var currentImage: ImageState?
    @Published private(set) var canRestore = false
    @Published private(set) var restoresStillOnly = false
    @Published private(set) var hasConflict = false
    @Published private(set) var explanation = ""
    @Published private(set) var message = ""
    var canApply: Bool { currentImage != nil && explanation.isEmpty && !canRestore }
    let poster: URL?
    private let root: URL
    var hasRestoreRecord: Bool { fm.fileExists(atPath: journal.path) }
    private var journal: URL { root.appendingPathComponent("Restore.json") }
    private let read: @MainActor () -> ImageState?
    private let write: @MainActor (ImageState) throws -> Void
    private let fm = FileManager.default

    init(root: URL, poster: URL?, read: @escaping @MainActor () -> ImageState?,
         write: @escaping @MainActor (ImageState) throws -> Void) {
        self.root = root
        self.poster = poster
        self.read = read
        self.write = write
        refresh()
    }

    private static func displayID(_ screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, id) as String
    }

    // NSWorkspace can return a single frame from a rotating collection. Only accept
    // unambiguous, fixed image-file choices in the read-only store.
    static func fixedImage(_ url: URL, in data: Data) -> Bool {
        guard let store = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any] else { return false }
        var found = false
        func check(_ dict: [String: Any]) -> Bool {
            if let desktop = dict["Desktop"] as? [String: Any],
               let content = desktop["Content"] as? [String: Any],
               let choices = content["Choices"] as? [[String: Any]] {
                for choice in choices {
                    guard let raw = choice["Configuration"] as? Data, !raw.isEmpty,
                          let cfg = try? PropertyListSerialization.propertyList(from: raw, format: nil)
                            as? [String: Any],
                          let ref = cfg["url"] as? [String: Any],
                          let path = ref["relative"] as? String,
                          URL(string: path)?.standardizedFileURL == url.standardizedFileURL else { continue }
                    guard choice["Provider"] as? String == "com.apple.wallpaper.choice.image",
                          cfg["type"] as? String == "imageFile", choices.count == 1,
                          content["Shuffle"] == nil || content["Shuffle"] as? String == "$null"
                    else { return false }
                    found = true
                }
            }
            return dict.values.compactMap { $0 as? [String: Any] }.allSatisfy(check)
        }
        return check(store) && found
    }

    private static func current() -> ImageState? {
        guard let screen = NSScreen.screens.first, let id = displayID(screen),
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              let options = NSWorkspace.shared.desktopImageOptions(for: screen),
              options.keys.allSatisfy({ [NSWorkspace.DesktopImageOptionKey.imageScaling, .allowClipping, .fillColor].contains($0) }),
              let data = try? NSKeyedArchiver.archivedData(withRootObject:
                  Dictionary(uniqueKeysWithValues: options.map { ($0.key.rawValue, $0.value) }),
                  requiringSecureCoding: true) else { return nil }
        let index = try? Data(contentsOf: ScreenSaverManager.wallpaperStoreIndexURL)
        return ImageState(display: id, url: url.standardizedFileURL, options: data,
                          isSinglePicture: index.map { fixedImage(url, in: $0) } ?? false)
    }

    private static func setImage(_ state: ImageState) throws {
        guard let screen = NSScreen.screens.first, displayID(screen) == state.display else {
            throw CocoaError(.fileReadUnknown)
        }
        var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
        for (key,value) in try state.decodedOptions() {
            options[.init(rawValue: key)] = value
        }
        try NSWorkspace.shared.setDesktopImageURL(state.url, for: screen, options: options)
    }

    private func receipt() throws -> Receipt {
        try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: journal))
    }

    func refresh() {
        let now = read()
        if currentImage != now { message = "" }
        currentImage = now
        canRestore = false
        restoresStillOnly = false
        hasConflict = false
        guard let now else { explanation = "无法读取当前墙纸或显示选项，仅供预览。"; return }
        if fm.fileExists(atPath: journal.path) {
            guard let saved = try? receipt() else { explanation = "无法读取墙纸备份，当前墙纸未更改。"; return }
            guard saved.original.display == now.display, saved.target(in: root) == now.url else {
                hasConflict = true
                explanation = "当前桌面或墙纸已更改。已保留新选择和原备份，请切回应用时的桌面。"
                return
            }
            canRestore = true
            restoresStillOnly = saved.original.isSystemAerial
            explanation = restoresStillOnly
                ? "已应用橘猫墙纸。恢复原图后，可在系统设置中重新选择动态效果。"
                : "已应用橘猫墙纸。锁屏画面由 macOS 决定。"
        } else if (!now.restorable && !now.isSystemAerial) || now.url.path.hasPrefix(root.path + "/") {
            explanation = "暂时无法备份这张墙纸。请先在系统设置中选择单张 JPG 或 PNG。"
        } else if poster.flatMap({ NSImage(contentsOf: $0) }) == nil {
            explanation = "找不到「初雪橘猫」墙纸。"
        } else {
            explanation = ""
        }
    }

    /// Keep the original backup on disk if the user chooses to manage a different image.
    func detach() {
        refresh()
        guard hasConflict, let saved = try? receipt() else { return }
        do {
            try fm.moveItem(at: journal, to: saved.backup(in: root).deletingLastPathComponent()
                .appendingPathComponent("Detached.json"))
            refresh()
            message = "已取消关联，当前墙纸未改动。旧备份仍保留在本机。"
        } catch { message = error.localizedDescription }
    }

    /// Only called after explicit confirmation of the image shown in the preview.
    @discardableResult
    func apply(confirmed: ImageState, acceptStillOnly: Bool = false) -> Bool {
        refresh()
        guard canApply, currentImage == confirmed, let poster else {
            message = "墙纸或显示器已变化，请重新核对。"
            return false
        }
        guard !confirmed.isSystemAerial || acceptStillOnly else {
            message = "请先确认原墙纸只能备份静态画面。"
            return false
        }
        let saved = Receipt(original: confirmed, folder: UUID())
        let target = saved.target(in: root)
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: confirmed.url.resolvingSymlinksInPath(), to: saved.backup(in: root))
            try fm.copyItem(at: poster, to: target)
            guard read() == confirmed, fm.contentsEqual(atPath: confirmed.url.resolvingSymlinksInPath().path, andPath: saved.backup(in: root).path) else { throw CocoaError(.fileReadUnknown) }
            try JSONEncoder().encode(saved).write(to: journal, options: .atomic)
            try write(ImageState(display: confirmed.display, url: target, options: Data()))
            refresh()
            guard canRestore else { message = "未能确认系统切换结果，已保留备份。"; return false }
            return true
        } catch {
            if read() == confirmed {
                if (try? receipt())?.folder == saved.folder { try? fm.removeItem(at: journal) }
                try? fm.removeItem(at: target.deletingLastPathComponent())
            }
            refresh()
            message = "应用失败。" + error.localizedDescription
            return false
        }
    }

    @discardableResult
    func restore() -> Bool {
        refresh()
        guard canRestore, let saved = try? receipt() else { return false }
        do {
            let backup = saved.backup(in: root)
            let original = saved.original
            let same = fm.contentsEqual(atPath: original.url.resolvingSymlinksInPath().path, andPath: backup.path)
            let destination = ImageState(display: original.display, url: same ? original.url : backup,
                                         options: original.options)
            let aerial = original.isSystemAerial
            let readable = aerial
                ? CGImageSourceCreateWithURL(destination.url as CFURL, nil) != nil
                : destination.restorable
            guard readable, read() == currentImage else { throw CocoaError(.fileReadUnknown) }
            try write(destination)
            guard let restored = read(), restored.display == destination.display,
                  restored.url == destination.url else { throw CocoaError(.fileReadUnknown) }
            guard restored.options == destination.options ||
                  (try? (restored.decodedOptions() as NSDictionary).isEqual(to: destination.decodedOptions())) == true
            else { throw CocoaError(.fileReadUnknown) }
            try fm.removeItem(at: journal)
            if same { try? fm.removeItem(at: backup.deletingLastPathComponent()) }
            refresh()
            message = aerial ? "已恢复原图。如需动态效果，请在系统设置中重新选择原墙纸。"
                : (same ? "已恢复原系统墙纸。" : "原文件已变更，已从备份恢复画面。")
            return true
        } catch {
            refresh()
            message = "恢复未确认，备份已保留。" + error.localizedDescription
            return false
        }
    }
}
