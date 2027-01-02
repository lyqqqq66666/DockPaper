import AppKit
import SwiftUI
import ServiceManagement

enum PanelPage: String, CaseIterable {
    case home = "DockPaper"
    case companions = "我的伙伴"
    case library = "素材库"
    case decorations = "冬日装饰"
    case interactions = "互动效果"
    case wallpaper = "壁纸与音乐"
    case more = "更多设置"

    var parent: PanelPage { self == .library ? .companions : .home }
}

@MainActor
final class PanelLayoutState: ObservableObject {
    @Published var page: PanelPage = .home
    @Published var maxMiddleHeight: CGFloat?
    @Published var usesKeyboard = false
    var middleContentHeight: CGFloat = 0
    var onMeasuredHeightChanged: (() -> Void)?
    var naturalTotalHeight: CGFloat {
        middleContentHeight + ControlCardMetrics.outerPadding * 2 +
            ControlCardMetrics.sectionSpacing + Self.headerHeight
    }
    static let headerHeight: CGFloat = 36

    func measure(_ height: CGFloat) {
        guard height > 1, abs(height - middleContentHeight) > 0.5 else { return }
        middleContentHeight = height
        onMeasuredHeightChanged?()
    }
}

struct ControlPanelView: View {
    @ObservedObject var config = AppConfig.shared
    @ObservedObject var layoutState: PanelLayoutState
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @FocusState var focus: PanelPage?
    @State var expanded: PanelSection? = .snow
    @State var pauseMinutes = 60
    @State var previewFailed = false
    @State var undoCompanions: WinterSettings?

    var body: some View {
        VStack(spacing: ControlCardMetrics.sectionSpacing) {
            header.frame(height: PanelLayoutState.headerHeight)
            if let limit = layoutState.maxMiddleHeight {
                ScrollView { content.padding(.horizontal, 4) }
                    .padding(.horizontal, -4).frame(height: limit)
            } else {
                content
            }
        }
        .padding(ControlCardMetrics.outerPadding)
        .frame(width: ControlCardMetrics.panelWidth)
        .background {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                LinearGradient(colors: [.cyan.opacity(0.07), .indigo.opacity(0.035), .blue.opacity(0.07)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ControlCardMetrics.cornerRadius, style: .continuous))
        .focusEffectDisabled(!layoutState.usesKeyboard)
        .onChange(of: layoutState.page) { old, new in
            undoCompanions = nil
            expanded = .snow
            if config.showDebugFrame { config.showDebugFrame = false }
            if layoutState.usesKeyboard { focus = old.parent == new ? old : .home }
        }
    }

    private var content: some View {
        Group {
            switch layoutState.page {
            case .home: home
            case .companions: partners
            case .library: LibraryPane(config: config)
            case .decorations: decorations
            case .interactions: interactions
            case .wallpaper: PaperSettings()
            case .more: more
            }
        }
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            layoutState.measure(height)
        }
    }

    @ViewBuilder private var header: some View {
        if layoutState.page == .home {
            HStack(spacing: 10) {
                Image(systemName: "pawprint.fill").font(.system(size: 19, weight: .semibold))
                    .frame(width: 24).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("DockPaper").font(.system(size: 14.5, weight: .bold))
                    HStack(spacing: 5) {
                        Text(config.statusMessage).foregroundStyle(.secondary)
                        if config.allEffectsPaused {
                            Button("恢复效果") { config.allEffectsPaused = false }
                                .buttonStyle(.plain).foregroundStyle(.blue)
                        } else if config.pausedUntil != nil {
                            Button("立即恢复") { config.pausedUntil = nil }
                                .buttonStyle(.plain).foregroundStyle(.blue)
                        }
                    }
                    .lineLimit(1).minimumScaleFactor(0.84).font(.system(size: 11.5))
                }
                Spacer(minLength: 0)
                Button {
                    StudioWindowController.shared.show()
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusable()
                .help("打开 DockPaper 管理窗口")
                .accessibilityLabel("打开 DockPaper 管理窗口")
                panelSwitch("程序坞装饰总开关", $config.enabled)
            }
        } else {
            Text(layoutState.page.rawValue)
                .font(.system(size: 15, weight: .bold))
                .frame(maxWidth: .infinity)
                .overlay(alignment: .leading) {
                    Button {
                        layoutState.page = layoutState.page.parent
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                            Text("返回")
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .frame(height: 30)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).focusable().focused($focus, equals: .home)
                }
        }
    }

    private var home: some View {
        VStack(spacing: 12) {
            homeTiles
            VStack(spacing: 4) {
                percentage("雪量", $config.snowLevel, width: 30, disabled: !config.snowEnabled)
                percentage("暖灯", $config.lightLevel, .gold, width: 30, disabled: !config.propsEnabled)
                GlassCapsuleSlider(label: "风向", labelWidth: 30, value: $config.windLevel,
                    range: -100...100, startTint: CardPalette.indigoLight, endTint: CardPalette.indigo,
                    readout: windLabel, centered: true, snapZeroRadius: 8,
                    isDisabled: !config.snowEnabled, onDragCompleted: { config.flushDefaultsNow() })
            }
            HStack(spacing: 8) {
                PanelAction(title: "摇一摇抖雪", symbol: "sparkles", tint: .purple,
                            active: config.canShakeNow, hint: actionHint) { config.onShakeRequested?() }
                PanelAction(title: "螺旋飞雪", symbol: "hurricane", tint: .blue,
                            active: config.canSpiralNow, hint: actionHint) { config.onSpiralRequested?() }
            }
            if !actionHint.isEmpty { Text(actionHint).panelNote() }
            Button {
                layoutState.page = .wallpaper
            } label: {
                HStack(spacing: 7) {
                    Label("壁纸与音乐", systemImage: "music.note.house")
                    Spacer()
                    DesktopSummary()
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }.padding(.horizontal, 4).frame(height: 26).contentShape(Rectangle())
            }.buttonStyle(.plain).focusable().focused($focus, equals: .wallpaper)
            Button {
                layoutState.page = .more
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "gearshape").font(.system(size: 15)).foregroundStyle(.secondary)
                    Text("更多设置").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4).frame(height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable().focused($focus, equals: .more)
            UpdateStrip(updates: config.updates)
            PanelDivider()
            if let warning = config.loginItemStatus.label {
                Text(warning).panelNote()
                Button("打开登录项设置") { SMAppService.openSystemSettingsLoginItems() }
                    .buttonStyle(.link).font(.system(size: 12))
            }
            HStack(spacing: 16) {
                GlassCheckbox(title: "开机自启", isOn: Binding(get: { config.launchAtLogin },
                    set: { config.toggleLaunchAtLogin($0) }), reduceMotion: reduceMotion)
                GlassCheckbox(title: "省电", isOn: $config.lowPowerMode, reduceMotion: reduceMotion)
                Spacer()
                Button("退出") { config.onQuitRequested?() }
                    .font(.system(size: 12, weight: .medium)).accessibilityLabel("退出 DockPaper")
                    .buttonStyle(.plain).focusable()
            }.frame(height: 21)
        }
    }

    private var homeTiles: some View {
        let winter = config.winter
        let count = winter.companions.count
        let summary = count == 0 ? winter.hero.shortName :
            (winter.hero == .off ? "\(count) 位伙伴" : "\(winter.hero.shortName) + \(count) 位")
        let responds = config.interactEnabled &&
            (winter.sweep || winter.shake || winter.spiral || winter.scatter || winter.respond)
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                PanelTile(name: SpriteManifest.tileSnow, symbol: "snowflake", title: "冬日飘雪",
                          summary: config.snowEnabled ? "已开启" : "已关闭",
                          tint: .blue, available: config.snowEnabled, disclosure: false) {
                    config.snowEnabled.toggle()
                }
                PanelTile(name: winter.hero == .off ? "" : winter.hero.imageName,
                          symbol: "pawprint.fill", title: "我的伙伴", summary: summary,
                          tint: .pink, spokenSummary: "\(winter.hero.title)，已选 \(count) 位伙伴，轮流出场") {
                    layoutState.page = .companions
                }.focused($focus, equals: .companions)
            }
            HStack(spacing: 8) {
                PanelTile(name: SpriteManifest.tileProps, symbol: "tree", title: "冬日装饰",
                          summary: decorationSummary, tint: .mint, available: config.propsEnabled) {
                    layoutState.page = .decorations
                }.focused($focus, equals: .decorations)
                PanelTile(name: SpriteManifest.tileInteract, symbol: "wind", title: "互动效果",
                          summary: responds ? interactionSummary : (config.interactEnabled ? "未选效果" : "鼠标互动已关"),
                          tint: .purple, available: responds) {
                    layoutState.page = .interactions
                }.focused($focus, equals: .interactions)
            }
        }
    }

    private var actionHint: String {
        if !config.isEffectivelyActive { return config.statusMessage }
        return reduceMotion ? "减少动态效果已开启，暂停抖雪与旋风" : ""
    }

    private var interactionSummary: String {
        let w = config.winter
        if w.sweep && w.spiral { return "扫雪与旋风" }
        if w.sweep && w.shake { return "扫雪与抖雪" }
        return "已开启"
    }

    private var decorationSummary: String {
        guard config.propsEnabled else { return "已关闭" }
        let available: [Decoration] = [.pine, .gift, .lights, .frost, .sled, .house, .lamp, .fence]
        let selected = config.winter.decorations
        guard !selected.isEmpty else { return "未选择" }
        let gap = config.env.isDockUncertain ? 0 : config.env.rightGap
        let visible = available.filter { item in
            guard selected.contains(item) else { return false }
            switch item {
            case .house, .fence: return gap >= 220
            case .sled: return gap >= 112
            case .lamp: return gap > 140
            case .lights: return config.lightLevel > 0
            case .frost: return config.frostEnabled
            case .pine, .gift: return true
            }
        }
        return visible.isEmpty ? "已选 \(selected.count) 项" : visible.prefix(2).map(\.title).joined(separator: "与")
    }

    private var windLabel: String {
        let wind = Int(config.windLevel.rounded())
        return wind == 0 ? "无风" : "\(wind < 0 ? "左" : "右") \(abs(wind))%"
    }
}

/// Keep track progress notifications local to the summary instead of redrawing the whole card.
private struct DesktopSummary: View {
    @ObservedObject private var paper = PaperModel.shared
    @ObservedObject private var themeStore = ThemeStore.shared

    var body: some View {
        let background = paper.enabled ? themeStore.desktopEntry.displayName : "系统墙纸"
        Text(paper.playerEnabled ? background + " · " + paper.playerStatus : background)
    }
}
