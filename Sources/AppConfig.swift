import AppKit
import Combine
import ServiceManagement

/// Reserved metadata protocol for future V2 multi-theme expansion.
protocol DockThemeMetadata {
    var id: String { get }
    var displayName: String { get }
    var accentColorHex: String { get }
}

struct WinterBerryCatTheme: DockThemeMetadata {
    let id = "winter-berry-cat"
    let displayName = "冬日小镇"
    let accentColorHex = "#D46382"
}

/// Three-layer state model per handoff spec (Section 05):
/// 1) User intent (persisted)  2) Environment facts (transient)  3) Effective runtime output
enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum RuntimeState: Equatable {
    case disabled
    case allPaused
    case paused(until: Date)
    case systemSuspended(reason: String) // sleep, screen sleep, session inactive, system low power
    case unsupportedOrientation(DockOrientation)
    case occluded(reason: String)        // fullscreen app or Dock auto-hidden
    case activeLimited(reason: String)   // narrow gap / missing sprites / estimate mode
    case active
}

enum SideLayoutTier: String, Equatable {
    case full     // g >= 112 pt (hysteresis drop < 100 pt)
    case compact  // 56 <= g < 112 pt (hysteresis recover >= 68 pt)
    case onLedge  // g < 56 pt, or untrusted/uncertain estimate
}

struct EnvironmentSnapshot: Equatable {
    var orientation: DockOrientation = .bottom
    var isDockHidden: Bool = false
    var isUsingAccessibility: Bool = false
    var isFullscreen: Bool = false
    var isSystemSleeping: Bool = false
    var isScreenSleeping: Bool = false
    var isSessionInactive: Bool = false
    var isSystemLowPower: Bool = false
    var thermalState: ProcessInfo.ThermalState = .nominal
    var isOnBattery: Bool = false
    var isNarrowGap: Bool = false
    var layoutTier: SideLayoutTier = .onLedge
    var isDockUncertain: Bool = false
    var isActiveWindowNearDock: Bool = false
    /// Frontmost window's X bounds at the ledge, in local scene points.
    var occludedSceneX: ClosedRange<CGFloat>?
    var leftGap: CGFloat = 0
    var rightGap: CGFloat = 0
    var hasCatSprites: Bool = false
    var hasPropSprites: Bool = false
    var isMagnificationActive: Bool = false

    var systemSuspended: Bool {
        isSystemSleeping || isScreenSleeping || isSessionInactive || isSystemLowPower
    }

    var desktopSuspended: Bool {
        // A side Dock uses a hidden placeholder for the unsupported snow layout.
        systemSuspended || isFullscreen || (orientation == .bottom && isDockHidden)
    }

    var updatesSuspended: Bool { systemSuspended || power.shouldThrottleForHeat }

    var power: PowerSnapshot {
        PowerSnapshot(thermalState: thermalState, isOnBattery: isOnBattery, isSystemLowPower: isSystemLowPower)
    }
}

/// Shared constants for the 12 production 2.5D PNG sprites (Section 07).
/// Branch A and Branch B read availability via SpriteManifest.
@MainActor
enum SpriteManifest {
    static let catPeek = "cat-peek"
    static let catBlink = "cat-blink"
    static let catWalkFrames = ["cat-walk-01", "cat-walk-02", "cat-walk-03", "cat-walk-04"]
    static let catSleep = "cat-sleep"
    static let pine = "pine"
    static let snowman = "snowman"
    static let gift = "gift"
    static let yarn = "yarn"
    static let paw = "paw"
    static let visitorBird = "visitor-bird"
    static let visitorPenguin = "visitor-penguin"
    static let visitorSprite = "visitor-sprite"

    // Bespoke 3D painted panel tile illustrations
    static let tileSnow = "tile-snow"
    static let tileCat = "tile-cat"
    static let tileProps = "tile-props"
    static let tileInteract = "tile-interact"

    private static var cache: [String: NSImage] = [:]
    private static var missingNames: Set<String> = []

    static func image(named name: String) -> NSImage? {
        if let cached = cache[name] { return cached }
        if missingNames.contains(name) { return nil }

        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            cache[name] = img
            return img
        }
        // Fallback for local CLI preview & unit tests running from project root
        let localPath = FileManager.default.currentDirectoryPath + "/assets/\(name).png"
        if FileManager.default.fileExists(atPath: localPath),
           let img = NSImage(contentsOfFile: localPath) {
            cache[name] = img
            return img
        }
        missingNames.insert(name)
        return nil
    }

    static var hasCatSprites: Bool {
        image(named: catPeek) != nil
    }

    static var hasPropSprites: Bool {
        image(named: pine) != nil && image(named: gift) != nil && image(named: yarn) != nil
    }
}

enum LoginItemStatus: Equatable {
    case enabled
    case requiresApproval
    case disabled
    case failed(String)

    var label: String? {
        switch self {
        case .enabled, .disabled: return nil
        case .requiresApproval: return "需在系统设置中批准登录项"
        case .failed(let msg): return msg
        }
    }
}

@MainActor
final class AppConfig: ObservableObject {
    static let shared = AppConfig()

    private let defaults = UserDefaults.standard
    private(set) lazy var updates = UpdateCoordinator()
    private var saveWorkItem: DispatchWorkItem?
    let activeTheme: DockThemeMetadata = WinterBerryCatTheme()

    // MARK: - Layer 1: User Intent (Persisted)

    @Published var enabled: Bool {
        didSet { scheduleSave(); onIntentOrStateChange?() }
    }
    @Published var snowEnabled: Bool {
        didSet {
            scheduleSave()
            onSceneParamChange?()
        }
    }
    @Published var winter: WinterSettings {
        didSet {
            guard winter != oldValue else { return }
            scheduleSave()
            onSceneParamChange?()
        }
    }
    var catEnabled: Bool {
        get { winter.hero != .off }
        set { winter.hero = newValue ? .cat : .off }
    }
    var visitorsEnabled: Bool {
        get { !winter.companions.isEmpty && winter.visitRate > 0 }
        set { winter.companions = newValue ? Set(Companion.allCases) : [] }
    }
    var frostEnabled: Bool {
        propsEnabled && winter.decorations.contains(.frost) && winter.frostDepth > 0
    }
    @Published var propsEnabled: Bool {
        didSet {
            scheduleSave()
            onSceneParamChange?()
        }
    }
    @Published var interactEnabled: Bool {
        didSet {
            scheduleSave()
            onSceneParamChange?()
        }
    }
    @Published var snowLevel: Double {
        didSet {
            scheduleSave()
            onSceneParamChange?()
        }
    }
    @Published var lightLevel: Double {
        didSet {
            scheduleSave()
            onSceneParamChange?()
        }
    }
    /// -100...100, snaps gently near 0 in UI
    @Published var windLevel: Double {
        didSet {
            scheduleSave()
            onSceneParamChange?()
        }
    }
    /// User preference for capping FPS to 30fps (distinct from system Low Power Mode suspension)
    @Published var lowPowerMode: Bool {
        didSet {
            if oldValue != lowPowerMode { onEnergyChange?() }
            scheduleSave()
            onIntentOrStateChange?()
        }
    }
    @Published var appearanceMode: AppearanceMode {
        didSet {
            scheduleSave()
            applyAppearance()
        }
    }
    /// Default OFF per handoff spec; lives inside the collapsible calibration section
    @Published var showDebugFrame: Bool {
        didSet {
            onSceneParamChange?()
        }
    }

    // Separate manual offsets for Auto (AX) vs Estimate (no permission) modes
    @Published var autoWidthOffset: Double {
        didSet { scheduleSave(); onGeometryOffsetChange?() }
    }
    @Published var autoYOffset: Double {
        didSet { scheduleSave(); onGeometryOffsetChange?() }
    }
    @Published var estimateWidthOffset: Double {
        didSet { scheduleSave(); onGeometryOffsetChange?() }
    }
    @Published var estimateYOffset: Double {
        didSet { scheduleSave(); onGeometryOffsetChange?() }
    }

    var manualWidthOffset: Double {
        get { env.isUsingAccessibility ? autoWidthOffset : estimateWidthOffset }
        set {
            if env.isUsingAccessibility { autoWidthOffset = newValue }
            else { estimateWidthOffset = newValue }
        }
    }

    var manualYOffset: Double {
        get { env.isUsingAccessibility ? autoYOffset : estimateYOffset }
        set {
            if env.isUsingAccessibility { autoYOffset = newValue }
            else { estimateYOffset = newValue }
        }
    }

    @Published var launchAtLogin: Bool = false
    @Published var loginItemStatus: LoginItemStatus = .disabled

    @Published var quitBehavior = QuitBehavior.load(from: .standard) {
        didSet { defaults.set(quitBehavior.rawValue, forKey: QuitBehavior.key) }
    }

    // Session-only override; the separate Dock timer keeps its deadline.
    @Published var allEffectsPaused = false {
        didSet {
            guard allEffectsPaused != oldValue else { return }
            recomputeRuntimeState()
            onIntentOrStateChange?()
            onEffectsPauseChange?()
        }
    }
    var onEffectsPauseChange: (() -> Void)?
    var onEnergyChange: (() -> Void)?

    // Transient pause timer intent
    @Published var pausedUntil: Date? {
        didSet { onIntentOrStateChange?() }
    }

    // Transient UI disclosure state
    @Published var showCalibrationPanel: Bool = false

    // MARK: - Layer 2: Environment Facts

    @Published private(set) var env = EnvironmentSnapshot()

    // MARK: - Layer 3: Effective Runtime Output (Derived)

    @Published private(set) var runtimeState: RuntimeState = .active
    @Published private(set) var statusMessage: String = "冬日小镇"

    // Convenient derived flags read by UI & Scene
    var isUsingAccessibility: Bool { env.isUsingAccessibility }
    var isNarrowGap: Bool { env.isNarrowGap }
    var layoutTier: SideLayoutTier { env.layoutTier }
    var dockOrientationUnsupported: Bool { env.orientation != .bottom }
    var areSidePropsVisible: Bool {
        isEffectivelyActive && propsEnabled && env.hasPropSprites && (layoutTier != .onLedge || snowEnabled)
    }
    var canShakeNow: Bool {
        isEffectivelyActive && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    var canSpiralNow: Bool { canShakeNow }
    var isEffectivelyActive: Bool {
        switch runtimeState {
        case .active, .activeLimited:
            return true
        case .disabled, .allPaused, .paused, .systemSuspended, .unsupportedOrientation, .occluded:
            return false
        }
    }

    // Callbacks (wired by AppDelegate / DockOverlayController)
    var onIntentOrStateChange: (() -> Void)?
    var onSceneParamChange: (() -> Void)?
    var onGeometryOffsetChange: (() -> Void)?
    var onTryInteraction: (() -> Bool)?
    var onSpiralRequested: (() -> Void)?
    var onShakeRequested: (() -> Void)?
    var onQuitRequested: (() -> Void)?
    var onPanelHeightChanged: (() -> Void)?

    private init() {
        let ud = UserDefaults.standard
        func bool(_ key: String, default fallback: Bool) -> Bool {
            ud.object(forKey: key) != nil ? ud.bool(forKey: key) : fallback
        }
        func double(_ key: String, default fallback: Double) -> Double {
            ud.object(forKey: key) != nil ? ud.double(forKey: key) : fallback
        }

        self.enabled = bool("dp.enabled", default: true)
        self.snowEnabled = bool("dp.snowEnabled", default: true)
        self.winter = WinterSettings.load(from: ud)
        self.propsEnabled = bool("dp.propsEnabled", default: true)
        self.interactEnabled = bool("dp.interactEnabled", default: true)
        self.snowLevel = double("dp.snowLevel", default: 65)
        self.lightLevel = double("dp.lightLevel", default: 55)
        self.windLevel = double("dp.windLevel", default: 30)
        self.lowPowerMode = bool("dp.lowPowerMode", default: true)
        self.appearanceMode = AppearanceMode(rawValue: ud.string(forKey: "dp.appearanceMode") ?? "") ?? .system
        self.showDebugFrame = false
        self.autoWidthOffset = double("dp.autoWidthOffset", default: 0)
        self.autoYOffset = double("dp.autoYOffset", default: 0)
        self.estimateWidthOffset = double("dp.estimateWidthOffset", default: double("dp.manualWidthOffset", default: 0))
        self.estimateYOffset = double("dp.estimateYOffset", default: double("dp.manualYOffset", default: 0))

        self.env.hasCatSprites = SpriteManifest.hasCatSprites
        self.env.hasPropSprites = SpriteManifest.hasPropSprites
        self.env.isSystemLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        self.env.thermalState = ProcessInfo.processInfo.thermalState
        self.env.isOnBattery = PowerMonitor.readIsOnBattery()
        refreshLoginItemStatus()
        recomputeRuntimeState()
    }

    func updateEnvironment(_ mutate: (inout EnvironmentSnapshot) -> Void) {
        var next = env
        mutate(&next)
        next.hasCatSprites = SpriteManifest.hasCatSprites
        next.hasPropSprites = SpriteManifest.hasPropSprites
        guard next != env else { return }
        let energyChanged = env.desktopSuspended != next.desktopSuspended || env.power != next.power
        let updatePolicyChanged = env.updatesSuspended != next.updatesSuspended
        env = next
        if updatePolicyChanged { updates.environmentChanged(next) }
        recomputeRuntimeState()
        if energyChanged { onEnergyChange?() }
    }

    func refreshRuntimeState() {
        recomputeRuntimeState()
    }

    /// Strict precedence per handoff spec:
    /// allPaused -> disabled -> paused -> sleep/lowPower -> unsupportedOrientation -> fullscreen/hidden -> limited -> active
    private func recomputeRuntimeState() {
        let nextState: RuntimeState
        let nextMessage: String

        if allEffectsPaused {
            nextState = .allPaused
            nextMessage = "动态效果已暂停"
        } else if !enabled {
            nextState = .disabled
            nextMessage = "已关闭"
        } else if let until = pausedUntil, until > Date() {
            let minutes = max(1, Int(ceil(until.timeIntervalSinceNow / 60.0)))
            nextState = .paused(until: until)
            nextMessage = "已暂停 · 还剩 \(minutes) 分钟"
        } else if env.isSystemSleeping {
            nextState = .systemSuspended(reason: "系统睡眠")
            nextMessage = "系统睡眠中"
        } else if env.isScreenSleeping {
            nextState = .systemSuspended(reason: "屏幕休眠")
            nextMessage = "屏幕休眠中"
        } else if env.isSessionInactive {
            nextState = .systemSuspended(reason: "会话已切离")
            nextMessage = "已切离会话"
        } else if env.isSystemLowPower {
            nextState = .systemSuspended(reason: "系统低电量模式")
            nextMessage = "低电量已暂停"
        } else if env.orientation != .bottom {
            nextState = .unsupportedOrientation(env.orientation)
            nextMessage = "暂仅支持底部程序坞"
        } else if env.isFullscreen {
            nextState = .occluded(reason: "全屏应用中")
            nextMessage = "全屏已暂停"
        } else if env.isDockHidden {
            nextState = .occluded(reason: "程序坞已隐藏")
            nextMessage = "等待程序坞出现"
        } else if env.isDockUncertain || !env.isUsingAccessibility {
            nextState = .activeLimited(reason: env.isUsingAccessibility ? "位置待确认" : "正在估算位置")
            nextMessage = activeTheme.displayName
        } else {
            nextState = .active
            nextMessage = activeTheme.displayName
        }

        if nextState != runtimeState {
            runtimeState = nextState
        }
        if nextMessage != statusMessage {
            statusMessage = nextMessage
        }
    }

    func resetCompanions() {
        let base = WinterSettings()
        var next = winter
        next.hero = base.hero
        next.companions = base.companions
        next.heroSize = base.heroSize
        next.visitRate = base.visitRate
        next.activity = base.activity
        winter = next
    }

    func resetDecorations() {
        let base = WinterSettings()
        var next = winter
        next.decorations = base.decorations
        next.decorationSize = base.decorationSize
        next.lightRhythm = base.lightRhythm
        next.frostDepth = base.frostDepth
        next.ripple = base.ripple
        winter = next
        propsEnabled = true
    }

    func resetEffects() {
        winter = WinterSettings()
        snowEnabled = true
        propsEnabled = true
        interactEnabled = true
        snowLevel = 65
        lightLevel = 55
        windLevel = 30
    }

    func resetOffsets() {
        manualWidthOffset = 0
        manualYOffset = 0
    }

    func toggleLaunchAtLogin(_ wantEnabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if wantEnabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                refreshLoginItemStatus()
                loginItemStatus = .failed("登录项设置失败：\(error.localizedDescription)")
                return
            }
            refreshLoginItemStatus()
        } else {
            loginItemStatus = .failed("当前系统不支持登录项注册")
            launchAtLogin = false
        }
    }

    func refreshLoginItemStatus() {
        if #available(macOS 13.0, *) {
            switch SMAppService.mainApp.status {
            case .enabled:
                loginItemStatus = .enabled
                launchAtLogin = true
            case .requiresApproval:
                loginItemStatus = .requiresApproval
                launchAtLogin = false
            case .notRegistered, .notFound:
                loginItemStatus = .disabled
                launchAtLogin = false
            @unknown default:
                loginItemStatus = .disabled
                launchAtLogin = false
            }
        }
    }

    func applyAppearance() {
        NSApp?.appearance = appearanceMode.nsAppearance
    }

    func flushDefaultsNow() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        writeDefaults()
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.writeDefaults()
            }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: item)
    }

    private func writeDefaults() {
        defaults.set(enabled, forKey: "dp.enabled")
        defaults.set(snowEnabled, forKey: "dp.snowEnabled")
        winter.save(to: defaults)
        defaults.set(propsEnabled, forKey: "dp.propsEnabled")
        defaults.set(interactEnabled, forKey: "dp.interactEnabled")
        defaults.set(snowLevel, forKey: "dp.snowLevel")
        defaults.set(lightLevel, forKey: "dp.lightLevel")
        defaults.set(windLevel, forKey: "dp.windLevel")
        defaults.set(lowPowerMode, forKey: "dp.lowPowerMode")
        defaults.set(appearanceMode.rawValue, forKey: "dp.appearanceMode")
        defaults.set(autoWidthOffset, forKey: "dp.autoWidthOffset")
        defaults.set(autoYOffset, forKey: "dp.autoYOffset")
        defaults.set(estimateWidthOffset, forKey: "dp.estimateWidthOffset")
        defaults.set(estimateYOffset, forKey: "dp.estimateYOffset")
    }
}
