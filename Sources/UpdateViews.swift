import SwiftUI
import UserNotifications

struct UpdateStrip: View {
    @ObservedObject var updates: UpdateCoordinator

    var body: some View {
        if updates.onboarding {
            VStack(alignment: .leading, spacing: 4) {
                Text("联网检查并下载更新，何时重启由你决定。")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                HStack {
                    Button("暂不开启") { updates.setAutomatic(false) }
                    Spacer()
                    Button("开启自动更新") { updates.setAutomatic(true) }
                }.buttonStyle(.link).font(.system(size: 12, weight: .medium))
            }
        } else {
            switch updates.phase {
            case .ready where !updates.hidden:
                HStack(spacing: 9) {
                    Button { updates.showDetails() } label: {
                        Label("新版本已就绪", systemImage: "checkmark.circle.fill")
                    }.buttonStyle(.plain).help("查看更新内容")
                    Spacer(minLength: 0)
                    Button("重启并更新") { updates.restart() }.buttonStyle(.link)
                    Button { updates.remindLater() } label: {
                        Image(systemName: "xmark").frame(width: 20, height: 20)
                    }.buttonStyle(.plain).help("24 小时后再提醒").accessibilityLabel("稍后提醒")
                }.font(.system(size: 12, weight: .medium))
            case .downloading(let percent):
                progress("正在下载更新　\(percent)%")
            case .verifying, .preparing, .installing:
                progress(updates.phase == .installing ? "正在安装更新" : "正在验证更新")
            default: EmptyView()
            }
        }
    }

    private func progress(_ text: String) -> some View {
        Button { updates.showDetails() } label: {
            Label(text, systemImage: "arrow.down.circle").font(.system(size: 12)).monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
        }.buttonStyle(.plain)
    }
}

struct UpdateSettings: View {
    @ObservedObject var updates: UpdateCoordinator
    @Environment(\.accessibilityReduceMotion) private var quiet
    @Environment(\.accessibilityReduceTransparency) private var opaque

    private var status: String {
        guard updates.configured else { return "此构建未配置更新服务。" }
        switch updates.phase {
        case .idle: return updates.automatic ? "将自动检查并下载更新，安装前会提醒你。" : "手动检查时将联网获取版本信息。"
        case .restoring: return "正在确认已下载的版本…"
        case .checking: return "正在检查更新…"
        case .current: return "已是最新版本"
        case .available: return "发现新版本"
        case .downloading(let amount): return "正在下载更新　\(amount)%"
        case .verifying, .preparing: return "正在验证更新…"
        case .ready: return "新版本已就绪"
        case .installing: return "正在安装，DockPaper 将重新打开。"
        case .failed(let reason): return reason
        }
    }

    private func toggle(_ title: String, _ value: Bool, _ change: @escaping @MainActor @Sendable (Bool) -> Void) -> some View {
        HStack {
            Text(title)
            Spacer()
            GlassCapsuleSwitch(isOn: Binding(get: { value }, set: change), reduceMotion: quiet, reduceTransparency: opaque)
                .accessibilityLabel(title)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("软件更新", systemImage: "arrow.triangle.2.circlepath").fontWeight(.semibold)
                Spacer()
                Text("当前版本 " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")).foregroundStyle(.secondary)
            }
            Text(status).font(.system(size: 12)).foregroundStyle(.secondary)
            if updates.configured {
                if let item = updates.package {
                    Text("DockPaper " + item.version).bold()
                    if !item.notes.isEmpty { Text(item.notes).fixedSize(horizontal: false, vertical: true) }
                }
                if let notice = updates.notice { Text(notice).foregroundStyle(.secondary) }
                if case .downloading(let amount) = updates.phase { ProgressView(value: Double(amount), total: 100) }
                HStack {
                    switch updates.phase {
                    case .ready:
                        PanelAction(title: "重启并更新", symbol: "arrow.clockwise", tint: .blue, action: updates.restart)
                        if !updates.hidden { Button("稍后", action: updates.remindLater) }
                        Button("清除下载", action: updates.discard)
                    case .available:
                        PanelAction(title: "下载更新", symbol: "arrow.down.circle", tint: .blue, action: updates.download)
                    case .idle, .failed, .current:
                        PanelAction(title: "检查更新", symbol: "arrow.triangle.2.circlepath", tint: .blue, action: updates.check)
                    case .restoring, .installing: EmptyView()
                    default: Button("取消", action: updates.cancel)
                    }
                    if let date = updates.lastSuccess {
                        Text("上次检查 " + date.formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                PanelDivider()
                toggle("自动检查并下载更新", updates.automatic, updates.setAutomatic)
                toggle("更新就绪时通知我", updates.wantsNotifications, updates.setNotifications)
                if updates.wantsNotifications && updates.permission == .denied {
                    Text("系统未允许通知。可在「系统设置 → 通知 → DockPaper」中开启。")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }.font(.system(size: 13)).padding(16)
            .background(PanelSurface(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)))
            .onAppear { updates.refreshPermission() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                updates.refreshPermission()
            }
    }
}
