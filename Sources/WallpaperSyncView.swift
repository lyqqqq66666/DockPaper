import SwiftUI
import AppKit

struct WallpaperSyncView: View {
    var movie: URL? = nil
    @State private var playing = false
    @State private var hovering = false
    @State private var suppressHover = false
    private var active: Bool { playing || (hovering && !suppressHover && !quiet) }
    @ObservedObject private var sync = SystemWallpaperManager.shared
    @Environment(\.accessibilityReduceMotion) private var quiet
    @ObservedObject private var saver = ScreenSaverManager.shared
    @State private var askDetach = false
    @State private var pending: SystemWallpaperManager.ImageState?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("同步系统墙纸", systemImage: "photo.on.rectangle")
                .font(.system(size: 14, weight: .semibold))
            HStack(spacing: 14) {
                preview(sync.currentImage?.url, "当前系统墙纸")
                preview(sync.poster, active ? "初雪橘猫 · 屏保预览" : "初雪橘猫 · 锁屏参考图", video: movie)
            }
            .frame(maxHeight: 256)
            if sync.canRestore {
                PanelAction(title: sync.restoresStillOnly ? "恢复原墙纸静态图" : "一键恢复原墙纸",
                            symbol: "arrow.uturn.backward", tint: .blue) { sync.restore() }
            } else if sync.hasConflict {
                Button("取消旧关联") { askDetach = true }.buttonStyle(.link)
            } else {
                PanelAction(title: saver.status == .confirmed ? "同步锁屏与屏保" : "应用橘猫墙纸",
                            symbol: "photo.on.rectangle", tint: .blue, active: sync.canApply) {
                    sync.refresh()
                    saver.refreshStatus()
                    if sync.canApply { pending = sync.currentImage }
                }
            }
            Text(sync.explanation.isEmpty
                 ? (sync.currentImage?.isSystemAerial == true
                    ? "原墙纸只能备份静态画面，动态效果需在系统设置中重新选择。"
                    : "将系统墙纸换成橘猫静态图。锁屏画面由 macOS 决定。")
                 : sync.explanation)
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !sync.message.isEmpty { Text(sync.message).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(16).insetPanel(tint: .blue)
        .onAppear { sync.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in sync.refresh() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)) { _ in sync.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in sync.refresh() }
        .alert("取消旧墙纸的恢复关联？", isPresented: $askDetach) {
            Button("保留", role: .cancel) {}
            Button("取消关联", role: .destructive) { sync.detach() }
        } message: {
            Text("仅移除一键恢复入口。当前系统墙纸和已保存的备份都将保留。")
        }
        .alert("将系统墙纸换成「初雪橘猫」？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { original in
            Button("取消", role: .cancel) {}
            Button(original.isSystemAerial ? "备份静态图并应用" : "备份并应用") {
                sync.apply(confirmed: original, acceptStillOnly: original.isSystemAerial)
            }
        } message: { original in
            Text((saver.status == .confirmed ? "「初雪橘猫」已是当前动态屏保。" : "屏保需在系统设置中单独选择。")
                 + "将更换主显示器当前桌面的系统墙纸。退出时按「通用」中的设置处理。锁屏画面由 macOS 决定。"
                 + (original.isSystemAerial ? "\n\n只能恢复原墙纸的静态画面。动态效果需在系统设置中重新选择。" : "可随时在这里恢复原墙纸。"))
        }
    }

    private func preview(_ url: URL?, _ title: String, video: URL? = nil) -> some View {
        VStack(spacing: 5) {
            Color.clear.aspectRatio(1.6, contentMode: .fit)
                .overlay {
                    if active, let video {
                        InlineVideoPreview(url: video, isPlaying: true)
                    } else if let url, let image = NSImage(contentsOf: url) {
                        Image(nsImage: image).resizable().scaledToFill()
                    } else {
                        Text("预览不可用").font(.caption)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    if video != nil {
                        Button {
                            playing.toggle()
                            suppressHover = !playing
                        } label: {
                            Label(playing ? "停止预览" : active ? "持续预览" : "预览屏保",
                                  systemImage: playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(.black.opacity(0.58), in: Capsule())
                        }
                        .buttonStyle(TactilePressButtonStyle(reduceMotion: quiet))
                        .padding(9)
                    }
                }
                .onHover { inside in
                    if video != nil {
                        hovering = inside
                        if !inside { suppressHover = false }
                    }
                }
                .onDisappear { playing = false; hovering = false }
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
}

struct SaverTimingView: View {
    @State private var timing = SaverTiming.read()
    @State private var manualMinutes = -1
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("屏保启动时间", systemImage: "clock").font(.system(size: 13, weight: .semibold))
                Spacer()
                if let seconds = timing.idleSeconds {
                    Text(seconds == 0 ? "永不" : seconds % 60 == 0 ? "\(seconds / 60) 分钟后" : "\(seconds) 秒后")
                } else {
                    Picker("对比启动时间", selection: $manualMinutes) {
                        Text("请选择").tag(-1)
                        ForEach([1,2,3,5,10,15,20,30,60], id: \.self) { Text("\($0) 分钟").tag($0) }
                    }.fixedSize()
                }
                Button("刷新") { timing = .read() }.buttonStyle(.link)
            }
            Text(timing.summary).font(.caption)
            if timing.idleSeconds == nil {
                Text("请选择系统设置中的屏保启动时间，检查是否会提前息屏。这里的选择不会更改系统设置。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let warning = timing.warning(for: timing.idleSeconds ?? (manualMinutes < 0 ? nil : manualMinutes * 60)) {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption)
            }
        }.padding(16).insetPanel()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in timing = .read() }
    }
}
