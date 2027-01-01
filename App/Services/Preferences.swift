import KudariCore
import UIKit

/// How the line behind the car is drawn. The names match the Android app's.
enum TrailStyle: String, CaseIterable {
    case neon = "NEON_SOLID"
    case speed = "SPEED_HEATMAP"
    case dash = "DASHED_TACTICAL"
    case dots = "DOTTED_PULSE"
    case rail = "DOUBLE_RAIL"

    var label: String {
        switch self {
        case .neon: return "Glow"
        case .speed: return "Colored by speed"
        case .dash: return "Dashes"
        case .dots: return "Dots"
        case .rail: return "Twin rail"
        }
    }
}

enum TrailColor: String, CaseIterable {
    case orange = "ORANGE"
    case gold = "AMBER"
    case red = "CRIMSON"
    case green = "MINT"
    case cyan = "CYAN"
    case coral = "MAGENTA"
    case black = "WHITE"

    var label: String {
        switch self {
        case .orange: return "Kudari orange"
        case .gold: return "Rally gold"
        case .red: return "Red"
        case .green: return "Stage green"
        case .cyan: return "Cyan"
        case .coral: return "Coral"
        case .black: return "Obsidian"
        }
    }

    var color: UIColor {
        switch self {
        case .orange: return UIColor(rgb: 0xEA580C)
        case .gold: return UIColor(rgb: 0xD97706)
        case .red: return UIColor(rgb: 0xDC2626)
        case .green: return UIColor(rgb: 0x15803D)
        case .cyan: return UIColor(rgb: 0x0284C7)
        case .coral: return UIColor(rgb: 0xDB2777)
        case .black: return UIColor(rgb: 0x09090B)
        }
    }
}

/// The color of buttons and of everything that is on. Each one stands out on white and on black, and
/// white words stand out on it.
enum AccentColor: String, CaseIterable {
    case orange, red, gold, green, blue, purple, graphite

    var label: String { self == .orange ? "Kudari orange" : rawValue.capitalized }

    var color: UIColor {
        switch self {
        case .orange: return UIColor(rgb: 0xEA580C)
        case .red: return UIColor(rgb: 0xE11D48)
        case .gold: return UIColor(rgb: 0xB7791F)
        case .green: return UIColor(rgb: 0x15924A)
        case .blue: return UIColor(rgb: 0x0B84D8)
        case .purple: return UIColor(rgb: 0x9D4EDD)
        case .graphite: return UIColor(rgb: 0x71717A)
        }
    }
}

enum Appearance: String, CaseIterable {
    case system = "SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"

    var label: String { self == .system ? "Same as iPhone" : rawValue.capitalized }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// What the Garage shows under the car.
enum GaragePart: String, CaseIterable {
    case progress, earned, roads, friends, cars, map, ranks

    var label: String {
        switch self {
        case .progress: return "XP and level"
        case .earned: return "Distance, drives and new roads"
        case .roads: return "Road Book"
        case .friends: return "Friends"
        case .cars: return "Cars"
        case .map: return "Car on the map"
        case .ranks: return "Ranks"
        }
    }

    /// The cars always show, or there would be no way to switch.
    var canHide: Bool { self != .cars }
}

/// The driver's choices, kept on the phone.
enum Preferences {
    static let changed = Notification.Name("KudariPreferencesChanged")

    private static let store = UserDefaults.standard

    private static func set(_ value: Any?, _ key: String) {
        store.set(value, forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    private static func choice<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
        store.string(forKey: key).flatMap(T.init(rawValue:)) ?? fallback
    }

    private static func flag(_ key: String, _ fallback: Bool) -> Bool {
        store.object(forKey: key) as? Bool ?? fallback
    }

    static var unit: SpeedUnit {
        get { choice("speedUnit", .mph) }
        set { set(newValue.rawValue, "speedUnit") }
    }

    static var metric: Bool { unit == .kmh }

    static var mapLook: MapLook {
        get { choice("mapLook", .modern) }
        set { set(newValue.rawValue, "mapLook") }
    }

    /// The drive screen looks ahead at a tilt, with 3D buildings in the Modern look.
    static var tiltedMap: Bool {
        get { flag("tiltedMap", true) }
        set { set(newValue, "tiltedMap") }
    }

    /// Whether the questions of the first start were answered. The location isn't used before that.
    static var isSetUp: Bool {
        get { flag("isSetUp", false) }
        set { set(newValue, "isSetUp") }
    }

    /// The iPhone voice that reads directions, or empty for the standard one.
    static var voiceId: String {
        get { store.string(forKey: "voiceId") ?? "" }
        set { set(newValue, "voiceId") }
    }

    static var shareLook: ShareLook {
        get { store.data(forKey: "shareLook").flatMap { try? JSONDecoder().decode(ShareLook.self, from: $0) } ?? ShareLook() }
        set { set(try? JSONEncoder().encode(newValue), "shareLook") }
    }

    /// The name on the driver's cards, or empty.
    static var driverName: String {
        get { store.string(forKey: "driverName") ?? "" }
        set { set(newValue, "driverName") }
    }

    static var cardStyle: CardStyle {
        get { store.data(forKey: "cardStyle").flatMap { try? JSONDecoder().decode(CardStyle.self, from: $0) } ?? CardStyle() }
        set { set(try? JSONEncoder().encode(newValue), "cardStyle") }
    }

    /// The parts of the Garage in the driver's order. Parts added to Kudari later go last.
    static var garageOrder: [GaragePart] {
        get {
            let saved = (store.stringArray(forKey: "garageOrder") ?? []).compactMap(GaragePart.init(rawValue:))
            return saved + GaragePart.allCases.filter { !saved.contains($0) }
        }
        set { set(newValue.map { $0.rawValue }, "garageOrder") }
    }

    static var hiddenGarageParts: Set<GaragePart> {
        get { Set((store.stringArray(forKey: "hiddenGarageParts") ?? []).compactMap(GaragePart.init(rawValue:))) }
        set { set(newValue.map { $0.rawValue }, "hiddenGarageParts") }
    }

    /// Kinds of places that don't show on the map.
    static var hiddenPlaces: Set<PlaceKind> {
        get { Set((store.stringArray(forKey: "hiddenPlaces") ?? []).compactMap(PlaceKind.init(rawValue:))) }
        set { set(newValue.map { $0.rawValue }, "hiddenPlaces") }
    }

    static var trailStyle: TrailStyle {
        get { choice("trailStyle", .neon) }
        set { set(newValue.rawValue, "trailStyle") }
    }

    static var trailColor: TrailColor {
        get { choice("trailColor", .orange) }
        set { set(newValue.rawValue, "trailColor") }
    }

    static var accent: AccentColor {
        get { choice("accent", .orange) }
        set { set(newValue.rawValue, "accent") }
    }

    static var appearance: Appearance {
        get { choice("appearance", .system) }
        set { set(newValue.rawValue, "appearance") }
    }

    static var voiceMode: VoiceMode {
        get { choice("voiceMode", .directions) }
        set { set(newValue.rawValue, "voiceMode") }
    }

    static var voiceStyle: VoiceStyle {
        get { choice("voiceStyle", .standard) }
        set { set(newValue.rawValue, "voiceStyle") }
    }

    static var calloutTiming: CalloutTiming {
        get { choice("calloutTiming", .normal) }
        set { set(newValue.rawValue, "calloutTiming") }
    }

    /// Start a drive by itself when the car sets off, and end it after five minutes parked.
    static var autoDrive: Bool {
        get { flag("autoDrive", true) }
        set { set(newValue, "autoDrive") }
    }

    static var avoidTolls: Bool {
        get { flag("avoidTolls", false) }
        set { set(newValue, "avoidTolls") }
    }

    static var speedAlert: Bool {
        get { flag("speedAlert", false) }
        set { set(newValue, "speedAlert") }
    }

    static var timeStagesOverLimit: Bool {
        get { flag("timeStagesOverLimit", false) }
        set { set(newValue, "timeStagesOverLimit") }
    }

    /// Accuracy and frame rate on the drive screen, for judging how the phone copes.
    static var showTestInfo: Bool {
        get { flag("showTestInfo", false) }
        set { set(newValue, "showTestInfo") }
    }

    /// What a backup takes along. The test info and the first start belong to one phone.
    private static let backedUp = [
        "speedUnit", "mapLook", "tiltedMap", "shareLook", "driverName", "cardStyle", "garageOrder", "hiddenGarageParts", "trailStyle",
        "trailColor", "accent", "appearance", "voiceMode", "voiceStyle", "calloutTiming", "autoDrive", "avoidTolls", "speedAlert", "timeStagesOverLimit",
        "glassLook", "voiceId", "hiddenPlaces"
    ]

    static var backup: Data? {
        let values = backedUp.reduce(into: [String: Any]()) { $0[$1] = store.object(forKey: $1) }
        return try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
    }

    /// Every setting checks its own value when it is read, so an odd one counts as not set.
    static func restore(_ backup: Data) {
        guard let values = (try? PropertyListSerialization.propertyList(from: backup, options: [], format: nil)) as? [String: Any] else { return }
        for key in backedUp { if let value = values[key] { store.set(value, forKey: key) } }
        driverName = FriendCard.cleanDriver(driverName)
        GlassStyle.reload()
    }
}
