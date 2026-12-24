import Foundation
import KudariCore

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
        get { flag("showTestInfo", true) }
        set { set(newValue, "showTestInfo") }
    }
}
