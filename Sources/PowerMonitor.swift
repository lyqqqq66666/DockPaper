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

    var thermalTitle: String {
        switch thermalState {
        case .nominal: return "正常"
        case .fair: return "微温"
        case .serious: return "偏热（自动降帧）"
        case .critical: return "过热（暂停动效）"
        @unknown default: return "未知"
        }
    }

    var powerSourceTitle: String {
        isOnBattery ? "电池供电" : "外接电源"
    }

    static func musicPollInterval(connected: Bool, playing: Bool, visible: Bool, sleeping: Bool) -> TimeInterval? {
        guard connected, !sleeping, visible else { return nil }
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
