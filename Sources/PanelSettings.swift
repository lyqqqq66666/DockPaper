import AppKit
import SwiftUI

enum SystemPane: String, CaseIterable {
    case dock = "com.apple.Desktop-Settings.extension"
    case wallpaper = "com.apple.Wallpaper-Settings.extension"
    case accessibility = "com.apple.preference.security?Privacy_Accessibility"

    var url: URL { URL(string: "x-apple.systempreferences:" + rawValue)! }

    @MainActor func open() {
        if !NSWorkspace.shared.open(url),
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
    }
}

enum PanelSection { case snow, dock, power, pause, about, reset }

extension ControlPanelView {
    var interactions: some View {
        VStack(spacing: 9) {
            labeledSwitch("鼠标互动", $config.interactEnabled)
            PanelDivider()
            VStack(spacing: 0) {
                gesture("滑动扫雪", "沿雪面横扫", "cloud.snow.fill", .cyan, $config.winter.sweep)
                PanelDivider()
                gesture("摇一摇抖雪", "在雪沿快速左右摇动", "sparkles", .purple, $config.winter.shake)
                PanelDivider()
                gesture("螺旋飞雪", "在雪面上方画圈", "hurricane", .blue, $config.winter.spiral)
                PanelDivider()
                gesture("指针扰雪", "雪花随指针飘动", "wind.snow", .indigo, $config.winter.scatter)
                PanelDivider()
                gesture("伙伴回应", "靠近时抬头或转身", "pawprint.fill", .orange, $config.winter.respond)
            }
            .disabled(!config.interactEnabled)
            .opacity(config.interactEnabled ? 1 : 0.55)
            PanelDivider()
            VStack(spacing: 0) {
                percentage("互动强度", $config.winter.strength, width: 65)
                percentage("手势灵敏度", $config.winter.sensitivity, .lilac, width: 65, disabled: !config.interactEnabled)
            }
            Text(actionHintForGestures).panelNote()
        }
    }

    private var actionHintForGestures: String {
        if reduceMotion { return "减少动态效果已开启，部分动作暂停" }
        return "首页按钮可单独触发抖雪和螺旋"
    }

    private func gesture(_ title: String, _ hint: String, _ icon: String, _ tint: Color,
                         _ binding: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 23, weight: .medium))
                .symbolRenderingMode(.hierarchical).foregroundStyle(tint.gradient)
                .frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(hint).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            panelSwitch(title, binding).accessibilityHint(hint)
        }.frame(height: 47)
    }

    var more: some View {
        VStack(spacing: 13) {
            VStack(spacing: 0) {
                section(.snow, "飘雪与积雪", "snowflake", .cyan)
                if expanded == .snow {
                    PanelDivider()
                    VStack(spacing: 2) {
                        percentage("雪花大小", $config.winter.flakeSize, scale: true)
                        percentage("飘落速度", $config.winter.fallSpeed, .lilac)
                        percentage("顶沿厚度", $config.winter.ledgeDepth)
                    }.padding(.vertical, 6)
                    PanelDivider()
                    labeledSwitch("雪花闪烁", $config.winter.twinkle).padding(.vertical, 7)
                }
            }
            .padding(.horizontal, 12).insetPanel()
            VStack(spacing: 0) {
                section(.dock, "程序坞与定位", "dock.rectangle", .blue, config.isUsingAccessibility ? "自动" : "估算")
                if expanded == .dock { calibration }
                PanelDivider()
                section(.power, "节能与性能", "leaf.fill", .green, config.lowPowerMode ? "省电" : "标准")
                if expanded == .power {
                    VStack(spacing: 8) {
                        labeledSwitch("省电", $config.lowPowerMode)
                        Text("省电时程序坞最高 30 帧，壁纸最高 24 帧。程序坞隐藏或系统低电量时自动暂停。").panelNote()
                    }.padding(.bottom, 12)
                }
                PanelDivider()
                section(.pause, "暂停装饰", "pause.circle.fill", .purple,
                        config.pausedUntil != nil ? "已暂停" : pauseLabel)
                if expanded == .pause { pauseOptions }
                PanelDivider()
                section(.about, "关于 DockPaper", "info.circle.fill", .blue)
                if expanded == .about { about }
            }
            .padding(.horizontal, 12).insetPanel()

            if expanded == .reset {
                VStack(spacing: 9) {
                    Text("恢复所有效果的默认值？开机自启、省电和位置微调将保留。").panelNote()
                    HStack {
                        PanelAction(title: "取消", symbol: "xmark") { expanded = nil }
                        PanelAction(title: "确认恢复", symbol: "arrow.counterclockwise", tint: .red) {
                            config.resetEffects()
                            expanded = nil
                        }
                    }
                }
            } else {
                PanelAction(title: "恢复默认设置", symbol: "arrow.counterclockwise") { expanded = .reset }
            }
        }
        .onChange(of: expanded) { _, value in
            if value != .dock && config.showDebugFrame { config.showDebugFrame = false }
        }
    }

    private func section(_ section: PanelSection, _ label: String, _ symbol: String, _ tint: Color,
                         _ value: String = "") -> some View {
        let isOpen = expanded == section
        return Button {
            expanded = isOpen ? nil : section
        } label: {
            HStack(spacing: 9) {
                if section == .snow {
                    PanelArt(name: SpriteManifest.tileSnow, symbol: symbol)
                        .frame(width: 25, height: 25)
                } else {
                    Image(systemName: symbol).foregroundStyle(tint.gradient)
                        .font(.system(size: 18, weight: .semibold)).frame(width: 24)
                }
                Text(label).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 4)
                Text(value).font(.system(size: 11.5)).foregroundStyle(.secondary)
                Image(systemName: isOpen ? "chevron.down" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            }
            .frame(height: 42).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable()
        .accessibilityLabel(label)
        .accessibilityValue(value + (isOpen ? " 已展开" : " 已收起"))
    }

    private var calibration: some View {
        VStack(spacing: 5) {
            PanelAction(title: "打开桌面与程序坞设置", symbol: "arrow.up.right") {
                SystemPane.dock.open()
            }
            Text("以下微调只移动装饰。").panelNote()
            offsetSlider("宽度", $config.manualWidthOffset, 220)
            offsetSlider("垂直", $config.manualYOffset, 24)
            HStack {
                GlassCheckbox(title: "显示定位辅助线", isOn: $config.showDebugFrame, reduceMotion: reduceMotion)
                Spacer()
                Button("重置微调") { config.resetOffsets() }.buttonStyle(.link)
            }
            if !config.isUsingAccessibility {
                Button("启用辅助功能以自动定位") {
                    SystemPane.accessibility.open()
                }.buttonStyle(.link)
            }
        }.padding(.bottom, 13)
    }

    private func offsetSlider(_ label: String, _ offset: Binding<Double>, _ limit: Double) -> some View {
        GlassCapsuleSlider(label: label, value: offset, range: -limit...limit,
            startTint: CardPalette.indigoLight, endTint: CardPalette.switchBlueBottom,
            readout: "\(Int(offset.wrappedValue.rounded())) pt", centered: true,
            snapZeroRadius: limit > 100 ? 4 : 1, isDisabled: false,
            onDragCompleted: { config.flushDefaultsNow() })
    }

    private var pauseLabel: String { pauseMinutes == 30 ? "30 分钟" : "\(pauseMinutes / 60) 小时" }

    private var pauseOptions: some View {
        VStack(spacing: 10) {
            if config.pausedUntil == nil {
                Picker("暂停时长", selection: $pauseMinutes) {
                    Text("30 分钟").tag(30)
                    Text("1 小时").tag(60)
                    Text("2 小时").tag(120)
                }.labelsHidden().pickerStyle(.segmented)
                PanelAction(title: "暂停 " + pauseLabel, symbol: "pause.fill", active: config.enabled) {
                    config.pausedUntil = Date().addingTimeInterval(TimeInterval(pauseMinutes * 60))
                }
            } else {
                PanelAction(title: "立即恢复", symbol: "play.fill") { config.pausedUntil = nil }
            }
        }.padding(.bottom, 12)
    }

    private var about: some View {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return VStack(spacing: 8) {
            Text(version.map { "DockPaper " + $0 } ?? "DockPaper").panelNote()
            PanelAction(title: config.updates.configured ? "检查更新" : "此构建未配置更新服务",
                        symbol: "arrow.triangle.2.circlepath", tint: .blue, active: config.updates.configured) {
                config.updates.showDetails()
                config.updates.check()
            }
            HStack(spacing: 12) {
                ForEach(["项目主页", "反馈问题"], id: \.self) { label in
                    let path = label == "项目主页" ? "" : "/issues"
                    if let url = URL(string: "https://github.com/lyqqqq66666/DockPaper" + path) {
                        Link(label, destination: url)
                    }
                }
            }.font(.system(size: 12))
        }.padding(.bottom, 12)
    }
}
