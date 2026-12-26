import AppKit

enum QuitBehavior: String, CaseIterable {
    case keep, restore, ask
    static let key = "dp.quitBehavior"
    static func load(from defaults: UserDefaults) -> Self {
        Self(rawValue: defaults.string(forKey: key) ?? "") ?? .keep
    }

    var title: String {
        switch self {
        case .keep: "保留当前墙纸和屏保"
        case .restore: "恢复原墙纸"
        case .ask: "每次退出时询问"
        }
    }

    var detail: String {
        switch self {
        case .keep: "退出只停止桌面动态效果和程序坞装饰。系统墙纸、屏保和音乐播放保持原样。"
        case .restore: "从 DockPaper 退出时恢复原墙纸，保留系统屏保。航拍墙纸只能恢复静态画面。手动换过的墙纸不会被覆盖。"
        case .ask: "每次退出时选择保留当前墙纸或恢复原图。系统屏保需在系统设置中切换。"
        }
    }
}

/// Only handles user-initiated actions. Closing a window or ending the OS session
/// must not silently change system wallpaper or block logout with a prompt.
@MainActor
enum ExitFlow {
    enum Choice: String {
        case keep = "保留并退出"
        case restore = "恢复并留在应用"
        case restoreQuit = "恢复并退出"
        case settings = "打开系统设置"
        case cancel = "取消"
    }
    typealias Prompt = @MainActor (String, String, [Choice]) -> Choice

    static func run(manual: Bool, config: AppConfig, wallpaper: SystemWallpaperManager = .shared,
                    prompt: Prompt = ask,
                    settings: @MainActor () -> Void = { SystemPane.wallpaper.open() }) -> Bool {
        let preference = config.quitBehavior
        if !manual && preference == .keep { return true }
        wallpaper.refresh()
        if !manual && preference == .restore && !wallpaper.hasRestoreRecord { return true }

        let note = "系统屏保会保留。如需更换，请在系统设置中选择其他屏保。"
        let limitation = wallpaper.restoresStillOnly ? "原航拍墙纸只能恢复静态画面。" : ""
        var choice: Choice
        if manual {
            guard wallpaper.canRestore else {
                let reason = wallpaper.hasRestoreRecord ? wallpaper.explanation : "没有可恢复的墙纸备份。"
                if prompt("当前墙纸将保留", reason + note, [.settings, .cancel]) == .settings { settings() }
                return false
            }
            choice = prompt("恢复原墙纸？", limitation + "留在应用会暂停所有桌面动态效果，方便查看原图。" + note,
                            [.restore, .restoreQuit, .settings, .cancel])
        } else if preference == .ask || !wallpaper.canRestore {
            let reason = wallpaper.canRestore ? limitation :
                (wallpaper.hasRestoreRecord ? wallpaper.explanation : "没有可恢复的墙纸备份。")
            choice = prompt("退出 DockPaper？", "退出会停止桌面动态效果和程序坞装饰。" + reason + note,
                            wallpaper.canRestore ? [.keep, .restoreQuit, .cancel] : [.keep, .cancel])
        } else {
            choice = .restoreQuit
        }
        switch choice {
        case .cancel: return false
        case .keep: return true
        case .settings: settings(); return false
        case .restore, .restoreQuit:
            guard wallpaper.restore() else {
                let reason = wallpaper.message.isEmpty ? wallpaper.explanation : wallpaper.message
                if choice == .restoreQuit {
                    return prompt("未能确认恢复原墙纸", reason, [.cancel, .keep]) == .keep
                }
                _ = prompt("未能确认恢复原墙纸", reason, [.cancel])
                return false
            }
            if choice == .restoreQuit { return true }
            config.allEffectsPaused = true
            return false
        }
    }

    private static func ask(_ title: String, _ message: String, _ choices: [Choice]) -> Choice {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        for choice in choices {
            let button = alert.addButton(withTitle: choice.rawValue)
            if choice == .cancel { button.keyEquivalent = "\u{1b}" }
        }
        NSApp.activate(ignoringOtherApps: true)
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return choices.indices.contains(index) ? choices[index] : .cancel
    }
}
