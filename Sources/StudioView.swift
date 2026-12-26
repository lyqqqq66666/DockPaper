import AppKit
import ServiceManagement
import SwiftUI

enum StudioSection: String, CaseIterable, Identifiable, Sendable {
    case overview = "总览"
    case wallpaper = "壁纸与主题"
    case saver = "锁屏与屏保"
    case dock = "程序坞装饰"
    case companions = "桌面伙伴"
    case music = "音乐"
    case library = "素材库"
    case performance = "性能"
    case general = "通用"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .wallpaper: return "photo.on.rectangle.angled"
        case .saver: return "lock.display"
        case .dock: return "dock.rectangle"
        case .companions: return "pawprint.fill"
        case .music: return "music.note"
        case .library: return "books.vertical"
        case .performance: return "leaf.fill"
        case .general: return "gearshape.fill"
        }
    }

    var tint: Color {
        switch self {
        case .overview: return .blue
        case .wallpaper: return .cyan
        case .saver: return .indigo
        case .dock: return .mint
        case .companions: return .pink
        case .music: return .purple
        case .library: return .orange
        case .performance: return .green
        case .general: return .secondary
        }
    }
}

struct StudioView: View {
    @ObservedObject private var config = AppConfig.shared
    @ObservedObject private var paper = PaperModel.shared
    @ObservedObject private var themeStore = ThemeStore.shared
    @ObservedObject private var saver = ScreenSaverManager.shared
    @ObservedObject private var controller = StudioWindowController.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var columns: NavigationSplitViewVisibility = .automatic
    @State private var selection: StudioSection = .overview
    @State private var showLockGuide = false
    @State private var previewTheme: ThemeID?
    @State private var confirmReset = false
    @State private var playingSaverInline = false
    @State private var hoveringSaverCard = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            VStack(spacing: 0) {
                List(StudioSection.allCases, selection: $controller.selectedSection) { item in
                    Label {
                        Text(item.rawValue).font(.system(size: 13, weight: .medium))
                    } icon: {
                        Image(systemName: item.symbol)
                            .foregroundStyle(item.tint.gradient)
                            .frame(width: 18)
                    }
                    .tag(item)
                    .padding(.vertical, 2)
                }
                .listStyle(.sidebar)

                PanelDivider()
                HStack(spacing: 4) {
                    ForEach(AppearanceMode.allCases) { mode in
                        let selected = config.appearanceMode == mode
                        Button {
                            config.appearanceMode = mode
                        } label: {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(selected ? Color.white : Color.secondary)
                                .frame(maxWidth: .infinity, minHeight: 26)
                                .background(
                                    selected ? Color.accentColor : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("外观：\(mode.title)")
                        .accessibilityLabel("外观：\(mode.title)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(4)
                .background(PanelSurface(shape: RoundedRectangle(cornerRadius: 10, style: .continuous)))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 204, max: 240)
        } detail: {
            VStack(spacing: 0) {
                pageHeader
                    .padding(.horizontal, 24)
                    .padding(.top, columns == .detailOnly ? 8 : 24)
                    .padding(.bottom, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        switch selection {
                        case .overview: overviewPage
                        case .wallpaper: wallpaperPage
                        case .saver: saverPage
                        case .dock: dockPage
                        case .companions: companionsPage
                        case .music: musicPage
                        case .library: libraryPage
                        case .performance: performancePage
                        case .general: generalPage
                        }
                    }
                    .padding([.horizontal, .bottom], 24)
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // When collapsed, the window controls move over the detail column.
            .ignoresSafeArea(.container, edges: columns == .detailOnly ? [] : .top)
            .background(studioBackground.ignoresSafeArea(.container, edges: .top))
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            selection = controller.selectedSection
            saver.refreshStatus()
        }
        .onChange(of: controller.selectedSection) { _, newValue in
            selection = newValue
        }
    }

    @ViewBuilder
    private var studioBackground: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
        } else {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [.cyan.opacity(0.06), .indigo.opacity(0.04), .blue.opacity(0.06)]
                    : [.cyan.opacity(0.09), .indigo.opacity(0.04), .blue.opacity(0.08)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var pageHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: selection.symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(selection.tint.gradient)
                .frame(width: 34, height: 34)
                .insetPanel(tint: selection.tint, radius: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(selection.rawValue).font(.system(size: 22, weight: .bold))
                Text(headerSubtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            statusPill("程序坞：\(config.isEffectivelyActive ? "运行中" : config.statusMessage)",
                       tint: config.isEffectivelyActive ? .green : .secondary)
            statusPill("屏保：\(saver.status.badgeText)", tint: saverBadgeColor)
        }
    }

    private var headerSubtitle: String {
        switch selection {
        case .overview: return "屏保与桌面预览、主题状态与常用操作"
        case .wallpaper: return "调整桌面配色和布局，系统墙纸可单独设置"
        case .saver: return "锁屏背景由 macOS 决定，屏保在闲置时播放"
        case .dock: return "雪量、风向、灯光装饰与位置避让（与快捷面板双向同步）"
        case .companions: return "主角与轮流来访的小伙伴配置"
        case .music: return "Apple 音乐连接状态、进度、封面与授权排障"
        case .library: return "以稳定主题 ID 管理的本地主题与兼容性信息"
        case .performance: return "供电、热状态、省电模式与帧率门控策略"
        case .general: return "开机自启、界面外观与退出行为"
        }
    }

    private var saverBadgeColor: Color {
        switch saver.status {
        case .confirmed: return .green
        case .pendingSelection, .unverifiable: return .orange
        case .outdated, .failed: return .red
        case .notInstalled: return .secondary
        }
    }

    // MARK: - 1. 总览

    private var overviewPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                previewCard(
                    title: "初雪橘猫 · 屏保",
                    subtitle: saver.status.badgeText,
                    badgeTint: saverBadgeColor,
                    isPurple: false,
                    isSaverPreview: true,
                    hint: "悬停或点按原地预览",
                    primaryActionTitle: playingSaverInline ? "停止预览" : "原地预览",
                    primarySymbol: playingSaverInline ? "stop.fill" : "play.fill"
                ) {
                    playingSaverInline.toggle()
                }
                previewCard(
                    title: "桌面壁纸层",
                    subtitle: paper.enabled ? themeStore.desktopEntry.displayName : "未开启",
                    badgeTint: paper.enabled ? .blue : .secondary,
                    isPurple: paper.purple,
                    isSaverPreview: false,
                    hint: paper.compact ? "手动紧凑布局" : "标准桌面布局",
                    primaryActionTitle: paper.enabled ? "切换配色" : "启用桌面层",
                    primarySymbol: paper.enabled ? "paintpalette.fill" : "power"
                ) {
                    if paper.enabled {
                        paper.applyDesktopTheme(paper.purple ? .firstSnow : .violetMist)
                    } else {
                        paper.enabled = true
                    }
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("快捷搭配").font(.system(size: 14, weight: .semibold))
                    Text(themeStore.preferences.pairingMode.title)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    if !themeStore.lastNotice.isEmpty {
                        Text(themeStore.lastNotice).font(.system(size: 11.5)).foregroundStyle(.blue)
                    }
                    HStack(spacing: 8) {
                        PanelAction(title: "配对初雪主题", symbol: "sparkles", tint: .blue) {
                            _ = paper.applyFullTheme(.firstSnow)
                        }
                        if themeStore.lastRollbackSnapshot != nil {
                            PanelAction(title: "撤回变更", symbol: "arrow.uturn.backward", tint: .secondary) {
                                paper.rollbackTheme()
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .insetPanel(tint: .blue)

                VStack(alignment: .leading, spacing: 8) {
                    Text("运行概况").font(.system(size: 14, weight: .semibold))
                    statusRow("桌面壁纸", config.allEffectsPaused && paper.enabled ? "动态效果已暂停" : paper.enabled ? "已开启（\(themeStore.desktopEntry.displayName)）" : "已关闭")
                    statusRow("供电 / 热状态", "\(paper.power.powerSourceTitle) · \(paper.power.thermalTitle)")
                    statusRow("辅助功能定位", config.isUsingAccessibility ? "自动" : "估算")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .insetPanel()
            }
        }
        .onDisappear { playingSaverInline = false }
    }

    // MARK: - 2. 壁纸与主题

    private var wallpaperPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                studioSwitch("动态壁纸 · 主显示器", $paper.enabled)
                PanelDivider()
                HStack(spacing: 10) {
                    Text("桌面主题").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Picker("桌面主题", selection: Binding(
                        get: { themeStore.preferences.desktopTheme },
                        set: { paper.applyDesktopTheme($0) }
                    )) {
                        Text("初雪 · 雾蓝").tag(ThemeID.firstSnow)
                        Text("蓝紫").tag(ThemeID.violetMist)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                PanelDivider()
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("主题同步模式").font(.system(size: 13, weight: .semibold))
                        Text("只记录配对。更换系统墙纸需单独确认。").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { themeStore.preferences.pairingMode },
                        set: { themeStore.setPairingMode($0) }
                    )) {
                        Text("同步配对").tag(ThemePairingMode.synced)
                        Text("分开设置").tag(ThemePairingMode.independent)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
                if !themeStore.lastNotice.isEmpty {
                    Text(themeStore.lastNotice).font(.system(size: 11.5)).foregroundStyle(.blue)
                }
                PanelDivider()
                studioSwitch("静止画面", $paper.still)
                studioSwitch("收起猫咪和唱片机", $paper.hidden)
                studioSwitch("手动紧凑布局（为台前调度留空）", $paper.compact)
                GlassCapsuleSlider(
                    label: "水平位置",
                    labelWidth: 64,
                    value: $paper.position,
                    range: 0...1,
                    startTint: CardPalette.iceBlueLight,
                    endTint: CardPalette.iceBlue,
                    readout: "\(Int((paper.position * 100).rounded()))%",
                    centered: false,
                    snapZeroRadius: 0,
                    isDisabled: false
                )
            }
            .padding(18)
            .insetPanel()

            HStack(spacing: 10) {
                PanelAction(title: "配对初雪主题", symbol: "sparkles", tint: .blue) {
                    _ = paper.applyFullTheme(.firstSnow)
                }
                PanelAction(title: "重置桌面配对", symbol: "arrow.counterclockwise") {
                    paper.restoreDefaultTheme()
                }
                if themeStore.lastRollbackSnapshot != nil {
                    PanelAction(title: "撤回配对", symbol: "arrow.uturn.backward") {
                        paper.rollbackTheme()
                    }
                }
            }
            WallpaperSyncView()
        }
    }

    // MARK: - 3. 锁屏与屏保

    private var saverPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            WallpaperSyncView(movie: Self.saverVideoURL())

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("初雪橘猫").font(.system(size: 15, weight: .bold))
                    statusPill(saver.status.badgeText, tint: saverBadgeColor)
                    Spacer()
                    Button("重新检测") { saver.refreshStatus() }.buttonStyle(.link).font(.caption)
                }
                Text(saver.status.detailText).font(.system(size: 12)).foregroundStyle(.secondary)
                PanelDivider()
                statusRow("内置 / 已安装版本",
                          "\(saver.bundledMetadata?.displayVersion ?? "未打包") / \(saver.installedMetadata?.displayVersion ?? "未安装")")
                if !saver.lastActionMessage.isEmpty {
                    Text(saver.lastActionMessage).font(.system(size: 11.5)).foregroundStyle(.blue)
                }
                HStack(spacing: 10) {
                    PanelAction(title: saver.installedPath == nil ? "安装到用户屏保目录" : "更新已安装副本",
                                symbol: "square.and.arrow.down", tint: .blue) {
                        _ = saver.installOrUpdate()
                    }
                    PanelAction(title: "设置屏保", symbol: "arrow.up.right") {
                        saver.openSystemScreenSaverSettings()
                    }
                    PanelAction(title: "在 Finder 显示", symbol: "folder") {
                        if saver.installedPath != nil { saver.revealInstalledSaver() }
                        else { saver.revealBundledSaver() }
                    }
                    if saver.canRollbackInstall {
                        PanelAction(title: "撤回安装", symbol: "arrow.uturn.backward", tint: .red) {
                            _ = saver.rollbackLastInstall()
                        }
                    }
                }
            }
            .padding(18)
            .insetPanel(tint: saverBadgeColor)

            SaverTimingView()
            HStack(spacing: 10) {
                PanelAction(title: "启动系统屏保", symbol: "sparkles.tv", tint: .indigo) {
                    _ = saver.startScreenSaver()
                }
                PanelAction(title: "立即锁屏指引（⌃⌘Q）", symbol: "lock.fill", tint: .orange) {
                    showLockGuide.toggle()
                }
            }
            if showLockGuide {
                Text(ScreenSaverManager.lockGuidanceMessage)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .insetPanel(tint: .orange, radius: 12)
            }
        }
    }

    // MARK: - 4. 程序坞装饰

    private var dockPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                studioSwitch("启用程序坞装饰总开关", $config.enabled)
                studioSwitch("冬日飘雪", $config.snowEnabled)
                studioSwitch("冬日装饰小景", $config.propsEnabled)
                studioSwitch("鼠标互动", $config.interactEnabled)
                PanelDivider()
                GlassCapsuleSlider(label: "雪量", labelWidth: 64, value: $config.snowLevel, range: 0...100,
                                   startTint: CardPalette.iceBlueLight, endTint: CardPalette.iceBlue,
                                   readout: "\(Int(config.snowLevel.rounded()))%", centered: false,
                                   snapZeroRadius: 0, isDisabled: !config.snowEnabled)
                GlassCapsuleSlider(label: "暖灯", labelWidth: 64, value: $config.lightLevel, range: 0...100,
                                   startTint: CardPalette.honeyGoldLight, endTint: CardPalette.honeyGold,
                                   readout: "\(Int(config.lightLevel.rounded()))%", centered: false,
                                   snapZeroRadius: 0, isDisabled: !config.propsEnabled)
                GlassCapsuleSlider(label: "风向", labelWidth: 64, value: $config.windLevel, range: -100...100,
                                   startTint: CardPalette.indigoLight, endTint: CardPalette.indigo,
                                   readout: windLabel, centered: true, snapZeroRadius: 8, isDisabled: !config.snowEnabled)
                GlassCapsuleSlider(label: "顶沿厚度", labelWidth: 64, value: $config.winter.ledgeDepth, range: 0...100,
                                   startTint: CardPalette.iceBlueLight, endTint: CardPalette.iceBlue,
                                   readout: "\(Int(config.winter.ledgeDepth.rounded()))%", centered: false,
                                   snapZeroRadius: 0, isDisabled: false)
                PanelDivider()
                HStack(spacing: 10) {
                    PanelAction(title: "摇一摇抖雪", symbol: "sparkles", tint: .purple, active: config.canShakeNow) {
                        config.onShakeRequested?()
                    }
                    PanelAction(title: "螺旋飞雪", symbol: "hurricane", tint: .blue, active: config.canSpiralNow) {
                        config.onSpiralRequested?()
                    }
                    PanelAction(title: "打开程序坞设置", symbol: "arrow.up.right") {
                        SystemPane.dock.open()
                    }
                }
            }
            .padding(18)
            .insetPanel()

            VStack(alignment: .leading, spacing: 10) {
                Text("位置与避让微调（只移动装饰）").font(.system(size: 14, weight: .semibold))
                GlassCapsuleSlider(label: "宽度微调", labelWidth: 64, value: $config.manualWidthOffset, range: -220...220,
                                   startTint: CardPalette.indigoLight, endTint: CardPalette.switchBlueBottom,
                                   readout: "\(Int(config.manualWidthOffset.rounded())) pt", centered: true,
                                   snapZeroRadius: 4, isDisabled: false)
                GlassCapsuleSlider(label: "垂直微调", labelWidth: 64, value: $config.manualYOffset, range: -24...24,
                                   startTint: CardPalette.indigoLight, endTint: CardPalette.switchBlueBottom,
                                   readout: "\(Int(config.manualYOffset.rounded())) pt", centered: true,
                                   snapZeroRadius: 1, isDisabled: false)
                HStack {
                    GlassCheckbox(title: "定位参考框", isOn: $config.showDebugFrame, reduceMotion: reduceMotion)
                    Spacer()
                    Button("重置微调") { config.resetOffsets() }.buttonStyle(.link)
                    if !config.isUsingAccessibility {
                        Button("启用辅助功能自动定位") { SystemPane.accessibility.open() }.buttonStyle(.link)
                    }
                }
            }
            .padding(18)
            .insetPanel()
        }
    }

    // MARK: - 5. 桌面伙伴

    private var companionsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text("当前主角").font(.system(size: 14, weight: .semibold))
                Picker("主角", selection: $config.winter.hero) {
                    ForEach(Hero.allCases, id: \.self) { hero in
                        Text(hero.title).tag(hero)
                    }
                }.pickerStyle(.segmented)
                PanelDivider()
                GlassCapsuleSlider(label: "主角大小", labelWidth: 64, value: $config.winter.heroSize, range: 75...125,
                                   startTint: CardPalette.iceBlueLight, endTint: CardPalette.iceBlue,
                                   readout: "\(Int(config.winter.heroSize.rounded()))%", centered: false,
                                   snapZeroRadius: 0, isDisabled: config.winter.hero == .off)
                GlassCapsuleSlider(label: "活跃程度", labelWidth: 64, value: $config.winter.activity, range: 0...100,
                                   startTint: CardPalette.indigoLight, endTint: CardPalette.indigo,
                                   readout: "\(Int(config.winter.activity.rounded()))%", centered: false,
                                   snapZeroRadius: 0, isDisabled: config.winter.hero == .off)
                GlassCapsuleSlider(label: "来访频率", labelWidth: 64, value: $config.winter.visitRate, range: 0...100,
                                   startTint: CardPalette.honeyGoldLight, endTint: CardPalette.honeyGold,
                                   readout: "\(Int(config.winter.visitRate.rounded()))%", centered: false,
                                   snapZeroRadius: 0, isDisabled: config.winter.companions.isEmpty)
                PanelAction(title: "试试互动", symbol: "play.fill", tint: .pink,
                            active: config.isEffectivelyActive && !reduceMotion) {
                    _ = config.onTryInteraction?()
                }
            }
            .padding(18)
            .insetPanel()
        }
    }

    // MARK: - 6. 音乐

    private var musicPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                studioSwitch("连接 Apple 音乐", $paper.connected)
                PanelDivider()
                statusRow("连接状态", paper.track.status)
                statusRow("当前曲目", paper.track.title.isEmpty ? "暂无播放曲目" : "\(paper.track.title) · \(paper.track.artist)")
                if paper.track.duration > 0 {
                    ProgressView(value: min(paper.track.duration, max(0, paper.track.position)),
                                 total: max(1, paper.track.duration))
                }
                HStack(spacing: 10) {
                    PanelAction(title: "打开音乐", symbol: "music.note") {
                        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") {
                            NSWorkspace.shared.open(u)
                        }
                    }
                    PanelAction(title: "上一首", symbol: "backward.fill", active: paper.connected) {
                        paper.request(.previous)
                    }
                    PanelAction(title: paper.track.playing ? "暂停" : "播放",
                                symbol: paper.track.playing ? "pause.fill" : "play.fill",
                                tint: .purple, active: paper.connected) {
                        paper.request(.toggle)
                    }
                    PanelAction(title: "下一首", symbol: "forward.fill", active: paper.connected) {
                        paper.request(.next)
                    }
                }
                Text("若拒绝了自动化授权，请前往「系统设置 → 隐私与安全性 → 自动化」允许 DockPaper 控制音乐，然后重新开关上方连接。音乐未运行时不会发出轮询请求。").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .padding(18)
            .insetPanel()
        }
    }

    // MARK: - 7. 素材库

    private var libraryPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(ThemeCatalog.all) { entry in
                    let isActiveDesktop = themeStore.preferences.desktopTheme == entry.id
                    let isFav = themeStore.isFavorite(entry.id)
                    VStack(alignment: .leading, spacing: 10) {
                        themeSwatch(isPurple: entry.isPurpleDesktop)
                            .frame(height: 116)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        HStack {
                            Text(entry.displayName).font(.system(size: 16, weight: .bold))
                            statusPill("v\(entry.version)", tint: .secondary)
                            Spacer()
                            Button {
                                themeStore.toggleFavorite(entry.id)
                            } label: {
                                Image(systemName: isFav ? "heart.fill" : "heart")
                                    .foregroundStyle(isFav ? Color.pink : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isFav ? "取消收藏 \(entry.displayName)" : "收藏 \(entry.displayName)")
                        }
                        Text(entry.pairingLabel).font(.system(size: 12, weight: .medium)).foregroundStyle(.blue)
                        Text(entry.compatibilityLabel).font(.system(size: 11)).foregroundStyle(.secondary)
                        Text(entry.description).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(3)
                        HStack(spacing: 8) {
                            PanelAction(title: "仅预览", symbol: "eye") {
                                previewTheme = entry.id
                            }
                            PanelAction(title: isActiveDesktop ? "桌面使用中" : "应用桌面",
                                        symbol: isActiveDesktop ? "checkmark" : "photo",
                                        tint: .blue, active: !isActiveDesktop) {
                                paper.applyDesktopTheme(entry.id)
                            }
                        }
                    }
                    .padding(14)
                    .insetPanel(tint: isActiveDesktop ? .blue : .clear)
                }
            }

            if let previewTheme {
                let entry = ThemeCatalog.entry(for: previewTheme)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("预览：\(entry.displayName)（未修改系统或当前桌面）").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Button("关闭预览") { self.previewTheme = nil }.buttonStyle(.link)
                    }
                    Text("主题 ID：\(entry.id.rawValue) · \(entry.pairingLabel) · \(entry.compatibilityLabel)")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                .padding(14)
                .insetPanel(tint: .cyan)
            }

            HStack {
                PanelAction(title: "重置桌面配对（初雪）", symbol: "arrow.counterclockwise") {
                    paper.restoreDefaultTheme()
                }
            }
        }
    }

    // MARK: - 8. 性能

    private var performancePage: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                studioSwitch("应用内省电模式（普通 15 帧 / 互动 30 帧）", $config.lowPowerMode)
                PanelDivider()
                statusRow("当前供电", paper.power.powerSourceTitle)
                statusRow("热状态", paper.power.thermalTitle)
                statusRow("系统低电量模式", ProcessInfo.processInfo.isLowPowerModeEnabled ? "已开启（自动暂停动画）" : "未开启")
                statusRow("减少动态效果", reduceMotion ? "已开启（暂停部分动画）" : "未开启")
                statusRow("音乐轮询策略", config.allEffectsPaused ? "动态效果已暂停 · 0 次" : paper.connected ? (paper.track.playing ? "播放中 · 每 2 秒" : "已暂停 · 每 6 秒") : "未连接 · 0 次")
                Text("说明：当前仅在 Apple M5 Pro（macOS 26.6）完成真机运行核验；Intel（x86_64）与无风扇 MacBook Air 实机耗电待补测。").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .padding(18)
            .insetPanel(tint: .green)
        }
    }

    // MARK: - 9. 通用

    private var generalPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("界面外观").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("界面外观", selection: $config.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                PanelDivider()
                studioSwitch("开机自启", Binding(
                    get: { config.launchAtLogin },
                    set: { config.toggleLaunchAtLogin($0) }
                ))
                if let warning = config.loginItemStatus.label {
                    HStack {
                        Text(warning).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        Button("打开登录项设置") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(.link)
                    }
                }
                PanelDivider()
                HStack {
                    Text("退出时的行为").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Picker("退出时的行为", selection: $config.quitBehavior) {
                        ForEach(QuitBehavior.allCases, id: \.self) { option in
                            Text(option.title).tag(option)
                        }
                    }.labelsHidden().fixedSize()
                }
                Text(config.quitBehavior.detail)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PanelDivider()
                statusRow("运行模式", "菜单栏常驻（LSUIElement）· 点击穿透覆盖层")
                statusRow("辅助功能定位", config.isUsingAccessibility ? "已授权（自动）" : "未授权（估算）")
                statusRow("系统基线", "已验证 macOS 26.6 · macOS 27 适配列为二期")
                if confirmReset {
                    HStack(spacing: 10) {
                        PanelAction(title: "取消", symbol: "xmark") { confirmReset = false }
                        PanelAction(title: "确认恢复默认效果", symbol: "arrow.counterclockwise", tint: .red) {
                            config.resetEffects()
                            confirmReset = false
                        }
                    }
                } else {
                    PanelAction(title: "恢复默认效果设置", symbol: "arrow.counterclockwise") {
                        confirmReset = true
                    }
                }
            }
            .padding(18)
            .insetPanel()
        }
    }

    // MARK: - Reusable Studio Helpers

    private func previewCard(
        title: String,
        subtitle: String,
        badgeTint: Color,
        isPurple: Bool,
        isSaverPreview: Bool,
        hint: String,
        primaryActionTitle: String,
        primarySymbol: String,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if isSaverPreview {
                        saverVisualSurface(isActive: playingSaverInline || hoveringSaverCard)
                    } else {
                        themeSwatch(isPurple: isPurple)
                    }
                }
                .frame(height: 158)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                HStack {
                    Text(hint)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.40), in: Capsule())
                    Spacer()
                }
                .padding(10)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onHover { hovering in
                if isSaverPreview { hoveringSaverCard = hovering }
            }
            .onTapGesture {
                if isSaverPreview { playingSaverInline.toggle() }
            }
            HStack {
                Text(title).font(.system(size: 14, weight: .bold))
                Spacer()
                statusPill(subtitle, tint: badgeTint)
            }
            PanelAction(title: primaryActionTitle, symbol: primarySymbol, tint: badgeTint, action: action)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .insetPanel()
    }

    private func saverVisualSurface(isActive: Bool) -> some View {
        ZStack {
            if let img = Self.saverPreviewImage() {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                themeSwatch(isPurple: false)
            }
            if isActive, let videoURL = Self.saverVideoURL() {
                InlineVideoPreview(url: videoURL, isPlaying: true)
                    .transition(.opacity)
            }
        }
    }

    private static func saverVideoURL() -> URL? {
        if let url = Bundle.main.url(
            forResource: "Lock",
            withExtension: "mp4",
            subdirectory: "SnowKitten.saver/Contents/Resources"
        ) {
            return url
        }
        let local = FileManager.default.currentDirectoryPath + "/Wallpaper/Lock.mp4"
        return FileManager.default.fileExists(atPath: local) ? URL(fileURLWithPath: local) : nil
    }

    private func themeSwatch(isPurple: Bool) -> some View {
        Group {
            if let img = Self.desktopMistImage() {
                ZStack {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                    if isPurple {
                        LinearGradient(
                            colors: [Color(red: 0.46, green: 0.28, blue: 1.0).opacity(0.42),
                                     Color(red: 0.03, green: 0.11, blue: 0.27).opacity(0.48)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
            } else {
                LinearGradient(
                    colors: isPurple
                        ? [Color(red: 0.14, green: 0.27, blue: 0.46), Color(red: 0.46, green: 0.28, blue: 1.0), Color(red: 0.56, green: 0.66, blue: 1.0)]
                        : [Color(red: 0.22, green: 0.40, blue: 0.57), Color(red: 0.51, green: 0.71, blue: 0.87), Color(red: 0.79, green: 0.91, blue: 0.98)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay(alignment: .center) {
                    Image(systemName: isPurple ? "sparkles" : "snowflake")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
        }
    }

    private static func saverPreviewImage() -> NSImage? {
        if let url = Bundle.main.url(
            forResource: "LockStill",
            withExtension: "png",
            subdirectory: "SnowKitten.saver/Contents/Resources"
        ), let img = NSImage(contentsOf: url) {
            return img
        }
        let local = FileManager.default.currentDirectoryPath + "/Saver/LockStill.png"
        return NSImage(contentsOfFile: local)
    }

    private static func desktopMistImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "mist", withExtension: "png", subdirectory: "Wallpaper"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        let local = FileManager.default.currentDirectoryPath + "/Wallpaper/mist.png"
        return NSImage(contentsOfFile: local)
    }

    private func studioSwitch(_ label: String, _ binding: Binding<Bool>) -> some View {
        HStack {
            Text(label).font(.system(size: 13, weight: .medium))
            Spacer()
            GlassCapsuleSwitch(isOn: binding, reduceMotion: reduceMotion, reduceTransparency: reduceTransparency)
                .accessibilityLabel(label)
        }
    }

    private func statusRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(.system(size: 12)).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.trailing)
        }
    }

    private func statusPill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private var windLabel: String {
        let wind = Int(config.windLevel.rounded())
        return wind == 0 ? "无风" : "\(wind < 0 ? "左" : "右") \(abs(wind))%"
    }
}
