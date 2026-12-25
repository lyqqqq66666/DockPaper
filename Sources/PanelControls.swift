import AppKit
import SwiftUI

enum CardPalette {
    static let switchBlueTop = Color(red: 0x3A / 255.0, green: 0x94 / 255.0, blue: 0xFF / 255.0)
    static let switchBlueBottom = Color(red: 0x1D / 255.0, green: 0x78 / 255.0, blue: 0xF2 / 255.0)

    static let iceBlueLight = Color(red: 0x7D / 255.0, green: 0xCA / 255.0, blue: 0xFA / 255.0)
    static let iceBlue = Color(red: 0x42 / 255.0, green: 0x9B / 255.0, blue: 0xDA / 255.0)

    static let berryPink = Color(red: 0xD4 / 255.0, green: 0x63 / 255.0, blue: 0x82 / 255.0)
    static let creamOrange = Color(red: 0xEE / 255.0, green: 0x9B / 255.0, blue: 0x4D / 255.0)

    static let pineGreen = Color(red: 0x33 / 255.0, green: 0x81 / 255.0, blue: 0x6F / 255.0)

    static let honeyGoldLight = Color(red: 0xF8 / 255.0, green: 0xD7 / 255.0, blue: 0x7E / 255.0)
    static let honeyGold = Color(red: 0xE1 / 255.0, green: 0xA0 / 255.0, blue: 0x32 / 255.0)

    static let indigoLight = Color(red: 0x92 / 255.0, green: 0xA2 / 255.0, blue: 0xF2 / 255.0)
    static let indigo = Color(red: 0x69 / 255.0, green: 0x7A / 255.0, blue: 0xCD / 255.0)
}

enum ControlCardMetrics {
    static let panelWidth: CGFloat = 324
    static let outerPadding: CGFloat = 16
    static let cornerRadius: CGFloat = 30
    static let tileCornerRadius: CGFloat = 14
    static let sectionSpacing: CGFloat = 12
    static let tileSpacing: CGFloat = 8
    static let tileHeight: CGFloat = 58
}

// MARK: - Custom Luminous Capsule Switch

struct GlassCapsuleSwitch: View {
    @Binding var isOn: Bool
    let reduceMotion: Bool
    let reduceTransparency: Bool
    @Environment(\.colorScheme) private var colorScheme

    private let width: CGFloat = 40
    private let height: CGFloat = 22
    private let knobSize: CGFloat = 18

    var body: some View {
        Button {
            if reduceMotion {
                isOn.toggle()
            } else {
                withAnimation(.easeOut(duration: 0.16)) {
                    isOn.toggle()
                }
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule(style: .continuous)
                    .fill(trackGradient)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(trackStroke, lineWidth: 0.65)
                    )
                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.20), radius: 2, x: 0, y: 1)
                    .padding(2)
            }
            .frame(width: width, height: height)
        }
        .buttonStyle(.plain)
        .focusable()
        .accessibilityValue(isOn ? "已开启" : "已关闭")
        .accessibilityAddTraits(.isButton)
    }

    private var trackGradient: LinearGradient {
        if isOn {
            return LinearGradient(
                colors: [CardPalette.switchBlueTop, CardPalette.switchBlueBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        let off = reduceTransparency
            ? (colorScheme == .dark ? Color.white.opacity(0.26) : Color.black.opacity(0.20))
            : (colorScheme == .dark ? Color.white.opacity(0.20) : Color.black.opacity(0.14))
        return LinearGradient(colors: [off, off], startPoint: .top, endPoint: .bottom)
    }

    private var trackStroke: Color {
        if isOn {
            return Color.white.opacity(0.25)
        }
        return colorScheme == .dark ? Color.white.opacity(0.14) : Color.white.opacity(0.38)
    }
}

// MARK: - Custom Vibrant Vector Checkbox (never turns gray in non-activating panels)

struct GlassCheckbox: View {
    let title: String
    @Binding var isOn: Bool
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            if reduceMotion {
                isOn.toggle()
            } else {
                withAnimation(.easeOut(duration: 0.14)) {
                    isOn.toggle()
                }
            }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(boxFill)
                        .frame(width: 14.5, height: 14.5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(boxBorder, lineWidth: 0.85)
                        )

                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                }

                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(.primary.opacity(0.88))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "已勾选" : "未勾选")
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : [.isButton])
    }

    private var boxFill: LinearGradient {
        if isOn {
            return LinearGradient(
                colors: [CardPalette.switchBlueTop, CardPalette.switchBlueBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        let empty = colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.45)
        return LinearGradient(colors: [empty, empty], startPoint: .top, endPoint: .bottom)
    }

    private var boxBorder: Color {
        if isOn {
            return Color.white.opacity(0.24)
        }
        return colorScheme == .dark ? Color.white.opacity(0.28) : Color.black.opacity(0.24)
    }
}

// MARK: - Semantic Luminous Capsule Slider (supports centered fill, zero snap & arrow keys)

struct GlassCapsuleSlider: View {
    let label: String
    var labelWidth: CGFloat = 34
    @Binding var value: Double
    let range: ClosedRange<Double>
    let startTint: Color
    let endTint: Color
    let readout: String
    var accessibleReadout: String? = nil
    let centered: Bool
    let snapZeroRadius: Double
    let isDisabled: Bool
    var onDragCompleted: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private let trackHeight: CGFloat = 6.5
    private let thumbSize: CGFloat = 16.5

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isDisabled ? Color.secondary.opacity(0.50) : Color.primary.opacity(0.88))
                .frame(width: labelWidth, alignment: .leading)

            GeometryReader { proxy in
                let totalWidth = max(thumbSize, proxy.size.width)
                let usableWidth = max(1, totalWidth - thumbSize)
                let normalized = normalizedValue(value)
                let thumbCenterX = thumbSize * 0.5 + normalized * usableWidth

                ZStack(alignment: .leading) {
                    // Base recessed track
                    Capsule(style: .continuous)
                        .fill(trackBackground)
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(trackBorder, lineWidth: 0.5)
                        )
                        .frame(height: trackHeight)

                    // Luminous gradient fill
                    if centered {
                        let centerX = totalWidth * 0.5
                        let fillStart = thumbCenterX >= centerX ? centerX : thumbCenterX
                        let fillWidth = abs(thumbCenterX - centerX)
                        if fillWidth > 0.5 {
                            UnevenRoundedRectangle(
                                topLeadingRadius: thumbCenterX >= centerX ? 0 : trackHeight * 0.5,
                                bottomLeadingRadius: thumbCenterX >= centerX ? 0 : trackHeight * 0.5,
                                bottomTrailingRadius: thumbCenterX >= centerX ? trackHeight * 0.5 : 0,
                                topTrailingRadius: thumbCenterX >= centerX ? trackHeight * 0.5 : 0,
                                style: .continuous
                            )
                            .fill(activeFillGradient)
                            .frame(width: fillWidth, height: trackHeight)
                            .offset(x: fillStart)
                        }

                        // Crisp center origin tick mark flush with fill edge
                        Capsule(style: .continuous)
                            .fill(Color.white.opacity(colorScheme == .dark ? 0.72 : 0.94))
                            .frame(width: 1.8, height: trackHeight + 1.5)
                            .shadow(color: .black.opacity(0.12), radius: 0.6, x: 0, y: 0)
                            .offset(x: centerX - 0.9)
                    } else {
                        Capsule(style: .continuous)
                            .fill(activeFillGradient)
                            .frame(width: max(trackHeight, thumbCenterX), height: trackHeight)
                    }

                    // Tactile white thumb
                    Circle()
                        .fill(isDisabled ? disabledThumbColor : Color.white)
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay(
                            Circle()
                                .strokeBorder(thumbBorderColor, lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(isDisabled ? 0.06 : 0.18), radius: 2.2, x: 0, y: 1)
                        .offset(x: thumbCenterX - thumbSize * 0.5)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            guard !isDisabled else { return }
                            let fraction = max(0, min(1, (gesture.location.x - thumbSize * 0.5) / usableWidth))
                            var nextValue = (range.lowerBound + Double(fraction) * (range.upperBound - range.lowerBound)).rounded()
                            if snapZeroRadius > 0 && abs(nextValue) <= snapZeroRadius {
                                nextValue = 0
                            }
                            if nextValue != value {
                                value = nextValue
                            }
                        }
                        .onEnded { _ in
                            onDragCompleted?()
                        }
                )
            }
            .frame(height: 22)

            Text(readout)
                .font(.system(size: 12, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(isDisabled ? Color.secondary.opacity(0.48) : Color.primary.opacity(0.75))
                .frame(width: 46, alignment: .trailing)
                .lineLimit(1)
                .minimumScaleFactor(0.84)
        }
        .frame(height: 30)
        .disabled(isDisabled)
        .focusable(!isDisabled)
        .onMoveCommand { direction in
            guard !isDisabled else { return }
            switch direction {
            case .left:
                stepValue(by: -1)
            case .right:
                stepValue(by: 1)
            default:
                break
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(accessibleReadout ?? readout)
        .accessibilityAdjustableAction { direction in
            guard !isDisabled else { return }
            switch direction {
            case .increment:
                stepValue(by: 1)
            case .decrement:
                stepValue(by: -1)
            @unknown default:
                break
            }
        }
    }

    private func stepValue(by sign: Double) {
        let span = range.upperBound - range.lowerBound
        let step = span > 200 ? 5.0 : 1.0
        var next = max(range.lowerBound, min(range.upperBound, value + sign * step))
        // Drag snapping must never swallow keyboard or VoiceOver steps away from zero.
        if centered && next * value < 0 {
            next = 0
        }
        value = next
        onDragCompleted?()
    }

    private func normalizedValue(_ val: Double) -> CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        let clamped = max(range.lowerBound, min(range.upperBound, val))
        return CGFloat((clamped - range.lowerBound) / span)
    }

    private var trackBackground: Color {
        if reduceTransparency {
            return colorScheme == .dark ? Color.white.opacity(0.20) : Color.black.opacity(0.13)
        }
        return colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.11)
    }

    private var trackBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.08) : Color.white.opacity(0.32)
    }

    private var activeFillGradient: LinearGradient {
        if isDisabled {
            let muted = Color.secondary.opacity(0.28)
            return LinearGradient(colors: [muted, muted], startPoint: .leading, endPoint: .trailing)
        }
        return LinearGradient(
            colors: [startTint, endTint],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private var disabledThumbColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.50) : Color.white.opacity(0.86)
    }

    private var thumbBorderColor: Color {
        if isDisabled {
            return Color.black.opacity(0.06)
        }
        return colorScheme == .dark ? Color.black.opacity(0.20) : Color.black.opacity(0.10)
    }
}

// MARK: - Tactile Press Feedback (120ms ease-out scale 0.975 per emil-design-eng)

struct TactilePressButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.975 : 1.0)
            .opacity(configuration.isPressed ? 0.93 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// The panel owns the native glass material. A single light-catching rim is enough
// for grouped content. Only independent actions need their own interactive lens.
struct PanelSurface<S: InsettableShape>: View {
    var shape: S
    var tint: Color = .clear
    var hovered = false
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let dark = appearance == .dark
        let strength = (dark ? 0.10 : 0.32) + (hovered ? 0.11 : 0)
        shape.fill(.white.opacity(opaque ? (dark ? 0.10 : 0.80) : strength))
            .overlay(shape.fill(tint.opacity(dark ? 0.20 : 0.105)))
            .overlay(shape.strokeBorder(LinearGradient(
                colors: [.white.opacity(dark ? 0.36 : 0.95), .white.opacity(dark ? 0.1 : 0.50),
                         .white.opacity(dark ? 0.20 : 0.76)],
                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75))
    }
}

extension View {
    func insetPanel(tint: Color = .clear, hovered: Bool = false, radius: CGFloat = 16) -> some View {
        background(PanelSurface(shape: RoundedRectangle(cornerRadius: radius, style: .continuous),
                                tint: tint, hovered: hovered))
            .contentShape(.focusEffect, RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    func panelNote() -> some View {
        font(.system(size: 11))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }
}

struct PanelDivider: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Rectangle().fill(.white.opacity(scheme == .dark ? 0.16 : 0.76)).frame(height: 0.7)
    }
}

struct PanelArt: View {
    let name: String
    let symbol: String
    var tint: Color = .blue
    var body: some View {
        Group {
            if !name.isEmpty, let img = SpriteManifest.image(named: name) {
                Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: symbol)
                    .resizable().scaledToFit()
                    .foregroundStyle(tint.gradient)
                    .padding(5)
            }
        }
        .shadow(color: .black.opacity(0.12), radius: 1.8, y: 1)
        .accessibilityHidden(true)
    }
}

struct PanelAction: View {
    let title: String
    let symbol: String
    var tint: Color = .secondary
    var active = true
    var hint = ""
    let action: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var quiet
    @State private var highlighted = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                    .foregroundStyle(tint.gradient)
                Text(title).font(.system(size: 12.5, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 34)
            .contentShape(Capsule())
            .background {
                if #available(macOS 26.0, *), !opaque {
                    Capsule().fill(.white.opacity(highlighted ? 0.24 : 0.08))
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .overlay(Capsule().strokeBorder(.white.opacity(0.42), lineWidth: 0.65))
                } else {
                    PanelSurface(shape: Capsule(), hovered: highlighted)
                }
            }
        }
        .buttonStyle(TactilePressButtonStyle(reduceMotion: quiet))
        .disabled(!active)
        .focusable(active)
        .contentShape(.focusEffect, Capsule())
        .opacity(active ? 1 : 0.5)
        .onHover { highlighted = $0 && active }
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .help(hint.isEmpty ? title : hint)
    }
}

struct PanelTile: View {
    let name: String
    let symbol: String
    let title: String
    let summary: String
    let tint: Color
    var available = true
    var disclosure = true
    var spokenSummary: String?
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var quiet

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                PanelArt(name: name, symbol: symbol, tint: tint)
                    .frame(width: 36, height: 36)
                    .saturation(available ? 1 : 0.1)
                    .opacity(available ? 1 : 0.60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 12.5, weight: .semibold))
                    Text(summary).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.83)
                .frame(maxWidth: .infinity, alignment: .leading)
                if disclosure {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: ControlCardMetrics.tileHeight)
            .contentShape(Rectangle())
            .insetPanel(tint: available ? tint : .clear, hovered: hovered, radius: ControlCardMetrics.tileCornerRadius)
        }
        .buttonStyle(TactilePressButtonStyle(reduceMotion: quiet))
        .focusable()
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(spokenSummary ?? summary)
        .accessibilityHint(disclosure ? "打开设置" : "切换飘雪")
    }
}

enum SliderTint {
    case snow, gold, lilac

    var light: Color {
        switch self {
        case .snow: CardPalette.iceBlueLight
        case .gold: CardPalette.honeyGoldLight
        case .lilac: CardPalette.indigoLight
        }
    }
    var deep: Color {
        switch self {
        case .snow: CardPalette.iceBlue
        case .gold: CardPalette.honeyGold
        case .lilac: CardPalette.indigo
        }
    }
}

extension ControlPanelView {
    func percentage(_ label: String, _ value: Binding<Double>, _ tint: SliderTint = .snow,
                    scale: Bool = false, width: CGFloat = 54, disabled: Bool = false) -> some View {
        GlassCapsuleSlider(label: label, labelWidth: width, value: value,
                           range: scale ? 75...125 : 0...100,
                           startTint: tint.light, endTint: tint.deep,
                           readout: "\(Int(value.wrappedValue.rounded()))%", centered: false,
                           snapZeroRadius: 0, isDisabled: disabled,
                           onDragCompleted: { config.flushDefaultsNow() })
    }

    func panelSwitch(_ label: String, _ value: Binding<Bool>) -> some View {
        GlassCapsuleSwitch(isOn: value, reduceMotion: reduceMotion, reduceTransparency: reduceTransparency)
            .accessibilityLabel(label)
    }

    func labeledSwitch(_ label: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(label).font(.system(size: 13, weight: .semibold))
            Spacer()
            panelSwitch(label, value)
        }
        .frame(minHeight: 28)
    }
}
