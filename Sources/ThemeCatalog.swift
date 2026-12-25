import Foundation
import SwiftUI

enum ThemeID: String, CaseIterable, Codable, Identifiable, Sendable {
    case firstSnow = "first-snow"
    case violetMist = "violet-mist"

    var id: String { rawValue }
}

enum ThemePairingMode: String, CaseIterable, Codable, Sendable {
    case synced
    case independent

    var title: String {
        switch self {
        case .synced: return "桌面与屏保使用同一主题"
        case .independent: return "分开设置"
        }
    }
}

struct ThemeEntry: Identifiable, Equatable, Sendable {
    let id: ThemeID
    let version: String
    let displayName: String
    let shortSummary: String
    let description: String
    let paletteHex: [String]
    let isPurpleDesktop: Bool
    let pairedSaverID: String?
    let minMacOS: String
    let supportedArchs: [String]
    let isImplemented: Bool
    let thumbnailResource: String?

    var hasPairedSaver: Bool { pairedSaverID != nil }

    var compatibilityLabel: String {
        "macOS \(minMacOS)+ · \(supportedArchs.joined(separator: " / "))"
    }

    var pairingLabel: String {
        hasPairedSaver ? "含桌面与雪地猫咪屏保" : "仅桌面壁纸（无配套屏保）"
    }
}

enum ThemeCatalog {
    static let all: [ThemeEntry] = [
        ThemeEntry(
            id: .firstSnow,
            version: "1.0.0",
            displayName: "初雪",
            shortSummary: "雾蓝桌面 · 配套雪地猫咪屏保",
            description: "雾蓝夜雪桌面与 SnowKitten 雪地猫咪屏保配对。同步指主题配对，不宣称动画帧同步；桌面不叠加第二层雪。",
            paletteHex: ["#376591", "#82B4DD", "#C9E7FA"],
            isPurpleDesktop: false,
            pairedSaverID: "dev.dockpaper.snowkitten",
            minMacOS: "26.0",
            supportedArchs: ["arm64", "x86_64（待实测）"],
            isImplemented: true,
            thumbnailResource: "mist"
        ),
        ThemeEntry(
            id: .violetMist,
            version: "1.0.0",
            displayName: "蓝紫",
            shortSummary: "单选桌面 · 无配套屏保",
            description: "同构图蓝紫光晕桌面主题，目前仅提供桌面层，没有配套屏保。应用时不会静默覆盖你原有的屏保。",
            paletteHex: ["#254576", "#7547FE", "#8FA8FF"],
            isPurpleDesktop: true,
            pairedSaverID: nil,
            minMacOS: "26.0",
            supportedArchs: ["arm64", "x86_64（待实测）"],
            isImplemented: true,
            thumbnailResource: "mist"
        ),
    ]

    static func entry(for id: ThemeID) -> ThemeEntry {
        all.first { $0.id == id } ?? all[0]
    }
}

struct ThemeApplyResult: Equatable, Sendable {
    var didUpdateDesktop: Bool
    var needsSaverSetup: Bool
    var notice: String
    var rollbackSnapshot: ThemeRollbackSnapshot?
}

struct ThemeRollbackSnapshot: Equatable, Sendable {
    let desktopTheme: ThemeID
    let saverTheme: ThemeID?
    let pairingMode: ThemePairingMode
    let wallpaperEnabled: Bool
    let purple: Bool
}

struct ThemePreferences: Equatable, Codable, Sendable {
    var schemaVersion: Int = 1
    var desktopTheme: ThemeID = .firstSnow
    var saverTheme: ThemeID? = .firstSnow
    var pairingMode: ThemePairingMode = .synced
    var favoriteThemeIDs: Set<String> = [ThemeID.firstSnow.rawValue]
    var migratedFromLegacyPaper: Bool = false

    static let defaultsKey = "dp.theme.v1"

    /// Lossless migration from legacy `paper.*` UserDefaults keys.
    /// Never overwrites music, dock, partner, or position settings.
    static func load(from ud: UserDefaults) -> Self {
        if let data = ud.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(Self.self, from: data) {
            return decoded
        }
        var migrated = Self()
        if ud.object(forKey: "paper.purple") != nil {
            let wasPurple = ud.bool(forKey: "paper.purple")
            if wasPurple {
                migrated.desktopTheme = .violetMist
                // Violet has no paired saver; keep saver side untouched as independent.
                migrated.saverTheme = nil
                migrated.pairingMode = .independent
            } else {
                migrated.desktopTheme = .firstSnow
                migrated.saverTheme = .firstSnow
                migrated.pairingMode = .synced
            }
            migrated.migratedFromLegacyPaper = true
        }
        return migrated
    }

    func save(to ud: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        ud.set(data, forKey: Self.defaultsKey)
    }
}

@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()

    private let defaults: UserDefaults
    @Published var preferences: ThemePreferences {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save(to: defaults)
        }
    }
    @Published var lastNotice: String = ""
    @Published var lastRollbackSnapshot: ThemeRollbackSnapshot?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.preferences = ThemePreferences.load(from: defaults)
    }

    var desktopEntry: ThemeEntry {
        ThemeCatalog.entry(for: preferences.desktopTheme)
    }

    var saverEntry: ThemeEntry? {
        preferences.saverTheme.map(ThemeCatalog.entry(for:))
    }

    var isCurrentPairMismatched: Bool {
        preferences.pairingMode == .synced && !desktopEntry.hasPairedSaver
    }

    func toggleFavorite(_ id: ThemeID) {
        if preferences.favoriteThemeIDs.contains(id.rawValue) {
            preferences.favoriteThemeIDs.remove(id.rawValue)
        } else {
            preferences.favoriteThemeIDs.insert(id.rawValue)
        }
    }

    func isFavorite(_ id: ThemeID) -> Bool {
        preferences.favoriteThemeIDs.contains(id.rawValue)
    }

    /// Switch pairing mode. Turning sync off keeps the current desktop & saver selection untouched.
    func setPairingMode(_ mode: ThemePairingMode) {
        guard mode != preferences.pairingMode else { return }
        if mode == .synced {
            let entry = desktopEntry
            if entry.hasPairedSaver {
                preferences.pairingMode = .synced
                preferences.saverTheme = entry.id
                lastNotice = "已同步为「\(entry.displayName)」主题配对（桌面与屏保配对，不要求动画帧同步）。"
            } else {
                preferences.pairingMode = .independent
                lastNotice = "「\(entry.displayName)」暂无配套屏保，已保留独立设置，不会覆盖原屏保。"
            }
        } else {
            preferences.pairingMode = .independent
            lastNotice = "已改为分开设置，当前桌面与屏保保持不变。"
        }
    }

    /// Apply only the desktop theme without modifying companion, dock, or music settings.
    func selectDesktopTheme(_ id: ThemeID, currentEnabled: Bool, currentPurple: Bool) -> ThemeApplyResult {
        let snapshot = ThemeRollbackSnapshot(
            desktopTheme: preferences.desktopTheme,
            saverTheme: preferences.saverTheme,
            pairingMode: preferences.pairingMode,
            wallpaperEnabled: currentEnabled,
            purple: currentPurple
        )
        let entry = ThemeCatalog.entry(for: id)
        preferences.desktopTheme = id
        var notice = "桌面已切换为「\(entry.displayName)」。"
        if preferences.pairingMode == .synced {
            if entry.hasPairedSaver {
                preferences.saverTheme = id
            } else {
                preferences.pairingMode = .independent
                notice = "「\(entry.displayName)」无配套屏保，已仅切换桌面并切回分开设置，未覆盖屏保。"
            }
        }
        lastNotice = notice
        lastRollbackSnapshot = snapshot
        return ThemeApplyResult(
            didUpdateDesktop: true,
            needsSaverSetup: false,
            notice: notice,
            rollbackSnapshot: snapshot
        )
    }

    /// Apply a full theme suite (desktop + paired saver) only when the theme includes a paired saver.
    func applyFullTheme(_ id: ThemeID, currentEnabled: Bool, currentPurple: Bool) -> ThemeApplyResult {
        let snapshot = ThemeRollbackSnapshot(
            desktopTheme: preferences.desktopTheme,
            saverTheme: preferences.saverTheme,
            pairingMode: preferences.pairingMode,
            wallpaperEnabled: currentEnabled,
            purple: currentPurple
        )
        let entry = ThemeCatalog.entry(for: id)
        guard entry.hasPairedSaver else {
            let notice = "「\(entry.displayName)」暂未配套屏保，不能作为整套主题应用。已保留原有桌面与屏保。"
            lastNotice = notice
            return ThemeApplyResult(
                didUpdateDesktop: false,
                needsSaverSetup: false,
                notice: notice,
                rollbackSnapshot: nil
            )
        }
        preferences.desktopTheme = id
        preferences.saverTheme = id
        preferences.pairingMode = .synced
        let notice = "已应用「\(entry.displayName)」桌面配对。若系统尚未选中雪地猫咪屏保，请按指引安装并选择。"
        lastNotice = notice
        lastRollbackSnapshot = snapshot
        return ThemeApplyResult(
            didUpdateDesktop: true,
            needsSaverSetup: true,
            notice: notice,
            rollbackSnapshot: snapshot
        )
    }

    func restoreDefaults(currentEnabled: Bool, currentPurple: Bool) -> ThemeRollbackSnapshot {
        let snapshot = ThemeRollbackSnapshot(
            desktopTheme: preferences.desktopTheme,
            saverTheme: preferences.saverTheme,
            pairingMode: preferences.pairingMode,
            wallpaperEnabled: currentEnabled,
            purple: currentPurple
        )
        preferences.desktopTheme = .firstSnow
        preferences.saverTheme = .firstSnow
        preferences.pairingMode = .synced
        lastNotice = "已恢复默认主题「初雪」。原有音乐、程序坞及伙伴设置保持不变。"
        lastRollbackSnapshot = snapshot
        return snapshot
    }

    func rollback(to snapshot: ThemeRollbackSnapshot) {
        preferences.desktopTheme = snapshot.desktopTheme
        preferences.saverTheme = snapshot.saverTheme
        preferences.pairingMode = snapshot.pairingMode
        lastNotice = "已撤回刚才的主题变更。"
        lastRollbackSnapshot = nil
    }
}
