import AppKit

enum Hero: String, CaseIterable, Codable, Sendable {
    case cat, shiba, rabbit, off

    var title: String {
        switch self {
        case .cat: "草莓熊橘猫"
        case .shiba: "围巾柴犬"
        case .rabbit: "小白兔"
        case .off: "不使用主角"
        }
    }
    var shortName: String {
        switch self {
        case .cat: "橘猫"
        case .shiba: "柴犬"
        case .rabbit: "白兔"
        case .off: "未选择"
        }
    }
    var imageName: String { self == .cat ? "cat-peek" : rawValue + "-peek" }
}

enum Companion: String, CaseIterable, Codable, Sendable {
    case snowman, bird, penguin, sprite

    var title: String {
        switch self {
        case .snowman: "雪人"
        case .bird: "小鸟"
        case .penguin: "企鹅"
        case .sprite: "雪精灵"
        }
    }
    func playTitle(for hero: Hero) -> String {
        switch self {
        case .snowman: "击掌传雪球"
        case .bird: "招手逗小鸟"
        case .penguin: "来回推雪球"
        case .sprite: hero == .cat ? "打雪仗" : "接抛雪球"
        }
    }

    var imageName: String { self == .snowman ? "snowman" : "visitor-" + rawValue }
}

enum Decoration: String, CaseIterable, Codable, Sendable {
    case pine, lights, gift, house, lamp, fence, sled, frost

    var title: String {
        switch self {
        case .pine: "松树"
        case .lights: "彩灯"
        case .gift: "礼物"
        case .house: "木屋"
        case .lamp: "路灯"
        case .fence: "围栏"
        case .sled: "雪橇"
        case .frost: "底边薄雪"
        }
    }
    var imageName: String { "village-" + rawValue }
}

struct WinterSettings: Equatable, Codable, Sendable {
    var hero = Hero.cat
    var companions = Set(Companion.allCases)
    var decorations = Set(Decoration.allCases).subtracting([.fence])
    var heroSize = 100.0
    var activity = 50.0
    var visitRate = 60.0
    var decorationSize = 100.0
    var lightRhythm = 40.0
    var frostDepth = 30.0
    var strength = 60.0
    var sensitivity = 50.0
    var flakeSize = 100.0
    var fallSpeed = 50.0
    var ledgeDepth = 40.0
    var sweep = true
    var shake = true
    var spiral = false
    var scatter = true
    var respond = true
    var twinkle = true
    // Absent in v1 preferences. Keep decoding old selections and sliders.
    private var rippleOverride: Bool?
    var ripple: Bool {
        get { rippleOverride ?? true }
        set { rippleOverride = newValue ? nil : false }
    }

    // Persist the selection, never the subset that currently fits the display.
    private static let key = "dp.winter.v1"
    static func load(from ud: UserDefaults) -> Self {
        if let data = ud.data(forKey: key), let saved = try? JSONDecoder().decode(Self.self, from: data) {
            return saved
        }
        var initial = Self()
        if ud.object(forKey: "dp.catEnabled") as? Bool == false {
            initial.hero = .off
            initial.companions.remove(.snowman)
        }
        if ud.object(forKey: "dp.visitorsEnabled") as? Bool == false {
            initial.companions.formIntersection([.snowman])
        }
        return initial
    }

    func save(to ud: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        ud.set(data, forKey: Self.key)
    }
}

@MainActor
enum PetArtwork {
    static func image(_ hero: Hero, pose: String) -> NSImage? {
        guard hero != .off else { return nil }
        let suffix = pose.hasPrefix("walk") ? "walk-0" + pose.suffix(1) : pose
        return SpriteManifest.image(named: hero.rawValue + "-" + suffix)
    }
}
