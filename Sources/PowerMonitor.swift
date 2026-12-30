import Foundation
import IOKit.ps

struct PowerSnapshot: Equatable, Sendable {
    var thermalState: ProcessInfo.ThermalState = .nominal
    var isOnBattery: Bool = false
    var isSystemLowPower: Bool = false

    var shouldThrottleForHeat: Bool {
        thermalState == .serious || thermalState == .critical
    }

    var shouldThrottleWallpaper: Bool {
        isSystemLowPower || shouldThrottleForHeat
    }

    // Use actual rendering load rather than guessing cooling capacity from a model number.
    func wallpaperFPS(economy: Bool, pixels: CGFloat) -> Int {
        if shouldThrottleWallpaper { return 0 }
        if isOnBattery { return economy || thermalState == .fair ? 15 : 20 }
        if thermalState == .fair || (economy && pixels > 8_000_000) { return 20 }
        return economy ? 24 : 30
    }

    var dockCap: Int {
        switch thermalState {
        case .critical: return 10
        case .serious: return 15
        default: return isOnBattery || thermalState == .fair ? 30 : 60
        }
    }

    var thermalTitle: String {
        switch thermalState {
        case .nominal: return "正常"
        case .fair: return "微温"
        case .serious: return "偏热（壁纸静止，程序坞降帧）"
        case .critical: return "过热（壁纸静止，程序坞最高 10 帧）"
        @unknown default: return "未知"
        }
    }

    var powerSourceTitle: String {
        isOnBattery ? "电池供电" : "外接电源"
    }

    static func musicPollInterval(connected: Bool, playing: Bool, visible: Bool, sleeping: Bool,
                                  running: Bool, denied: Bool) -> TimeInterval? {
        guard connected, running, !denied, !sleeping, visible else { return nil }
        return playing ? 2.0 : 6.0
    }
}

enum PowerMonitor {
    static func currentSnapshot() -> PowerSnapshot {
        PowerSnapshot(
            thermalState: ProcessInfo.processInfo.thermalState,
            isOnBattery: readIsOnBattery(),
            isSystemLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }

    /// Reads AC vs Battery power source via public IOKit API. Returns false on desktop Macs or unreadable sources.
    static func readIsOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return false
        }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let state = desc[kIOPSPowerSourceStateKey as String] as? String,
               state == kIOPSBatteryPowerValue as String {
                return true
            }
        }
        return false
    }
}
