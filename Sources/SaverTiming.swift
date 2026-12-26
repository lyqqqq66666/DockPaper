import Foundation

struct SaverTiming: Equatable {
    var idleSeconds: Int?
    var acMinutes: Int?
    var batteryMinutes: Int?

    static func read() -> Self {
        let value = CFPreferencesCopyValue("idleTime" as CFString, "com.apple.screensaver" as CFString,
                                           kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            ?? CFPreferencesCopyAppValue("idleTime" as CFString, "com.apple.screensaver" as CFString)
        let url = URL(fileURLWithPath: "/Library/Preferences/com.apple.PowerManagement.plist")
        let power = (try? Data(contentsOf: url)).flatMap {
            try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any]
        }
        func minutes(_ source: String) -> Int? {
            (power?[source] as? [String: Any])?["Display Sleep Timer"] as? Int
        }
        return Self(idleSeconds: value as? Int, acMinutes: minutes("AC Power"),
                    batteryMinutes: minutes("Battery Power"))
    }

    func warning(for seconds: Int?) -> String? {
        guard let seconds else { return nil }
        if seconds == 0 { return "自动屏保已关闭。" }
        let conflicts = [("接电", acMinutes), ("电池", batteryMinutes)].compactMap { name, minutes -> String? in
            guard let minutes, minutes > 0, minutes <= seconds / 60 else { return nil }
            return name
        }
        guard !conflicts.isEmpty else { return nil }
        return conflicts.joined(separator: "和") + "时可能先息屏。请把屏保启动时间设得更早。"
    }

    var summary: String {
        func duration(_ minutes: Int?) -> String {
            guard let minutes else { return "待核对" }
            return minutes == 0 ? "永不" : "\(minutes) 分钟"
        }
        return "自动息屏   接电 \(duration(acMinutes))  ·  电池 \(duration(batteryMinutes))"
    }
}
