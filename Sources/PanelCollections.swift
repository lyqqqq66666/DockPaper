import SwiftUI

private struct SelectionDot: View {
    let selected: Bool

    var body: some View {
        ZStack {
            Circle().fill(selected ? Color.blue : .secondary.opacity(0.4))
            Circle().strokeBorder(.white.opacity(0.92), lineWidth: selected ? 1 : 2)
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            }
        }.frame(width: 17, height: 17)
    }
}

private struct ChoiceGrid<Item: Hashable>: View {
    let items: [Item]
    @Binding var selected: Set<Item>
    let title: KeyPath<Item, String>
    let artwork: KeyPath<Item, String>
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var hover: Item?

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 11) {
            ForEach(items, id: \.self) { item in
                let checked = selected.contains(item)
                let label = item[keyPath: title]
                Button {
                    if checked { selected.remove(item) }
                    else { selected.insert(item) }
                } label: {
                    VStack(spacing: 4) {
                        PanelArt(name: item[keyPath: artwork], symbol: "snowflake")
                            .frame(width: 52, height: 52)
                            .padding(5)
                            .background(PanelSurface(shape: Circle(), tint: .blue, hovered: hover == item))
                            .overlay(alignment: .bottomTrailing) { SelectionDot(selected: checked) }
                        Text(label).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(TactilePressButtonStyle(reduceMotion: quiet)).focusable()
                .onHover { hover = $0 ? item : nil }
                .accessibilityLabel(label)
                .accessibilityValue(checked ? "已选择" : "未选择")
                .accessibilityAddTraits(checked ? .isSelected : [])
            }
        }
    }
}

private struct HeroTile: View {
    let hero: Hero
    @Binding var selected: Hero
    @State private var hovered = false
    @State private var blinking = false
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        let active = selected == hero
        let unavailable = hero != .off && PetArtwork.image(hero, pose: "peek") == nil
        Button {
            selected = hero
        } label: {
            VStack(spacing: 6) {
                Group {
                    if let image = PetArtwork.image(hero, pose: blinking ? "blink" : "peek")
                        ?? PetArtwork.image(hero, pose: "peek") {
                        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                            .scaleEffect(hovered && !quiet ? 1.04 : 1)
                            .animation(quiet ? nil : .easeOut(duration: 0.2), value: hovered)
                    } else {
                        Image(systemName: unavailable ? "photo" : "nosign")
                            .font(.system(size: 54, weight: .light)).foregroundStyle(.secondary)
                    }
                }.frame(width: 112, height: 94)
                Text(unavailable ? "素材暂不可用" : hero.title).font(.system(size: 12.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 140)
            .contentShape(Rectangle())
            .insetPanel(tint: active ? .blue : .clear, hovered: hovered)
            .overlay {
                if active {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.blue, lineWidth: 1.4)
                        .overlay(alignment: .topTrailing) { SelectionDot(selected: true).padding(7) }
                }
            }
        }
        .disabled(unavailable)
        .buttonStyle(TactilePressButtonStyle(reduceMotion: quiet)).focusable(!unavailable)
        .accessibilityLabel(hero.title)
        .accessibilityValue(active ? "使用中" : unavailable ? "素材暂不可用" : "未选择")
        .accessibilityAddTraits(active ? .isSelected : [])
        .onHover { hovered = $0 }
        .task(id: hovered && !quiet) {
            blinking = false
            guard hovered, !quiet, hero != .off else { return }
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            blinking = true
            try? await Task.sleep(for: .milliseconds(160))
            blinking = false
        }
    }
}

struct LibraryPane: View {
    @ObservedObject var config: AppConfig
    private enum Category: String, CaseIterable {
        case hero = "主角", companion = "伙伴", decoration = "装饰"
    }
    @State private var category: Category = .hero

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 2) {
                ForEach(Category.allCases, id: \.self) { tab in
                    let current = category == tab
                    Button { category = tab } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(current ? Color.blue : .primary)
                            .frame(maxWidth: .infinity, minHeight: 27)
                            .contentShape(Capsule())
                            .background {
                                if current {
                                    PanelSurface(shape: Capsule(), hovered: true)
                                        .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain).focusable()
                    .contentShape(.focusEffect, Capsule())
                    .accessibilityAddTraits(current ? .isSelected : [])
                }
            }
            .padding(3)
            .background(PanelSurface(shape: Capsule(), tint: .indigo))
            switch category {
            case .hero:
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                    ForEach(Hero.allCases, id: \.self) { HeroTile(hero: $0, selected: $config.winter.hero) }
                }
                Text("更换主角，保留伙伴与装饰").panelNote()
            case .companion:
                ChoiceGrid(items: Companion.allCases, selected: $config.winter.companions,
                           title: \.title, artwork: \.imageName)
                Text(config.winter.companions.isEmpty ? "选择小伙伴后即可来访" : (config.winter.visitRate == 0 ? "已暂停来访，请在我的伙伴调整互动频率" : "已选伙伴轮流出场")).panelNote()
            case .decoration:
                ChoiceGrid(items: Decoration.allCases, selected: $config.winter.decorations,
                           title: \.title, artwork: \.imageName)
                Text(config.propsEnabled ? "空间不足时自动收起，选择会保留" : "装饰已关闭，选择会保留").panelNote()
            }
        }
    }
}

extension ControlPanelView {
    var partners: some View {
        let hero = config.winter.hero
        return VStack(spacing: 12) {
            Button {
                layoutState.page = .library
            } label: {
                HStack(spacing: 20) {
                    PanelArt(name: hero == .off ? "" : hero.imageName, symbol: "pawprint.fill", tint: .secondary)
                        .frame(width: 105, height: 78)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(hero == .off ? "未使用主角" : hero.title).font(.system(size: 15, weight: .bold))
                        HStack(spacing: 5) {
                            Text(hero == .off ? "选择主角" : "更换主角")
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.blue)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(PanelSurface(shape: Capsule()))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 96)
                .contentShape(Rectangle()).insetPanel(tint: .pink)
            }
            .buttonStyle(TactilePressButtonStyle(reduceMotion: reduceMotion))
            .focusable().focused($focus, equals: .library)
            if hero != .off {
                VStack(spacing: 2) {
                    percentage("主角大小", $config.winter.heroSize, scale: true)
                    percentage("活跃程度", $config.winter.activity, .lilac)
                }
            }
            PanelDivider()
            HStack {
                Text("小伙伴").font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(config.winter.companions.isEmpty ? "未选择" : (config.winter.visitRate == 0 ? "已暂停来访" : "轮流出场")).foregroundStyle(.secondary)
                    .font(.system(size: 11.5))
            }
            ChoiceGrid(items: Companion.allCases, selected: $config.winter.companions,
                       title: \.title, artwork: \.imageName)
            percentage("互动频率", $config.winter.visitRate)
            HStack(spacing: 8) {
                PanelAction(title: tryInteractionTitle, symbol: "play.fill", tint: .blue,
                            active: config.canShakeNow && hero != .off && !config.winter.companions.isEmpty,
                            hint: tryInteractionHint) {
                    previewFailed = config.onTryInteraction?() != true
                }
                restorePartners
            }
            if !config.isEffectivelyActive {
                Text(config.statusMessage).panelNote()
            } else if reduceMotion {
                Text("减少动态效果已开启，互动预览暂停").panelNote()
            } else if hero == .off || config.winter.companions.isEmpty {
                Text("选择主角和至少一位小伙伴即可预览").panelNote()
            } else if previewFailed {
                Text("暂时无法播放，请检查程序坞是否可见").panelNote()
            } else {
                Text(tryInteractionHint).panelNote()
            }
        }
        .onDisappear { previewFailed = false }
        .onChange(of: config.winter) { _, updated in
            let base = WinterSettings()
            if updated.hero != base.hero || updated.companions != base.companions ||
                updated.heroSize != base.heroSize || updated.activity != base.activity ||
                updated.visitRate != base.visitRate { undoCompanions = nil }
        }
    }

    private var tryInteractionTitle: String {
        switch config.winter.hero {
        case .cat: "试试互动"
        case .shiba: "试试柴犬互动"
        case .rabbit: "试试白兔互动"
        case .off: "试试互动"
        }
    }

    private var tryInteractionHint: String {
        let w = config.winter
        let cast = Companion.allCases.filter { w.companions.contains($0) }
        guard let first = cast.first, w.hero != .off else { return "请选择主角和小伙伴" }
        if cast.count > 1 { return "每次预览一位已选伙伴，再点可换下一位" }
        return "\(w.hero.shortName)和\(first.title) · " + first.playTitle(for: w.hero)
    }

    private var restorePartners: some View {
        PanelAction(title: undoCompanions == nil ? "恢复推荐搭配" : "撤销恢复", symbol: "arrow.uturn.backward") {
            if let previous = undoCompanions {
                // This snapshot is only valid until the user edits or leaves this pane.
                config.winter = previous
                undoCompanions = nil
            } else {
                undoCompanions = config.winter
                config.resetCompanions()
            }
        }
    }

    var decorations: some View {
        VStack(spacing: 10) {
            labeledSwitch("装饰元素", $config.propsEnabled)
            PanelDivider()
            ChoiceGrid(items: Decoration.allCases, selected: $config.winter.decorations,
                       title: \.title, artwork: \.imageName)
            PanelDivider()
            VStack(spacing: 0) {
                percentage("装饰大小", $config.winter.decorationSize, scale: true)
                percentage("灯光节奏", $config.winter.lightRhythm, .gold)
                percentage("薄雪厚度", $config.winter.frostDepth,
                           disabled: !config.winter.decorations.contains(.frost))
            }
            labeledSwitch("底边雪纹", $config.winter.ripple)
                .disabled(!config.frostEnabled || reduceMotion)
            Text(decorationsGapNote).panelNote()
            HStack(spacing: 8) {
                PanelAction(title: "打开程序坞设置", symbol: "dock.rectangle") {
                    SystemPane.dock.open()
                }
                PanelAction(title: "恢复默认装饰", symbol: "arrow.counterclockwise") { config.resetDecorations() }
            }
        }
    }

    private var decorationsGapNote: String {
        guard config.propsEnabled else { return "装饰已关闭，选择会保留" }
        guard !config.env.isDockUncertain else { return "空间不足时自动收起，选择会保留" }
        let gap = max(0, Int(config.env.rightGap))
        if gap < 112 {
            return "右侧约 \(gap) pt · 再空 \(112 - gap) pt 解锁雪橇，\(220 - gap) pt 解锁木屋"
        } else if gap < 220 {
            return "右侧约 \(gap) pt · 再空 \(220 - gap) pt 显示木屋与围栏"
        }
        return "两侧约 \(gap) pt · 右侧可容纳木屋与围栏"
    }
}
