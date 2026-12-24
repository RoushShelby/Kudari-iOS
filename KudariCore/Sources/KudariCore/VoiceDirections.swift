import Foundation

public enum VoiceStyle: String, CaseIterable {
    case standard = "CASUAL"
    case paceNotes = "PACE_NOTES"

    public var label: String { self == .standard ? "Standard" : "Rally pace notes" }
}

public enum VoiceMode: String, CaseIterable {
    case directions = "DIRECTIONS"
    case alertsOnly = "ALERTS_ONLY"
    case off = "OFF"

    public var label: String {
        switch self {
        case .directions: return "Directions"
        case .alertsOnly: return "Alerts only"
        case .off: return "Off"
        }
    }

    public var speaksDirections: Bool { self == .directions }
    public var speaksAlerts: Bool { self != .off }

    /// The next mode for the drive screen's speaker button.
    public var next: VoiceMode {
        switch self {
        case .directions: return .alertsOnly
        case .alertsOnly: return .off
        case .off: return .directions
        }
    }
}

/// How early directions and pace notes come.
public enum CalloutTiming: String, CaseIterable {
    case veryEarly = "VERY_EARLY"
    case early = "EARLY"
    case normal = "NORMAL"
    case late = "LATE"

    public var label: String {
        switch self {
        case .veryEarly: return "Very early"
        case .early: return "Early"
        case .normal: return "Normal"
        case .late: return "Late"
        }
    }

    /// Seconds of travel before a corner that its last call is read.
    var leadSeconds: Double {
        switch self {
        case .veryEarly: return 12
        case .early: return 9
        case .normal: return 7
        case .late: return 4.5
        }
    }

    var scale: Double {
        switch self {
        case .veryEarly: return 1.6
        case .early: return 1.3
        case .normal: return 1
        case .late: return 0.7
        }
    }
}

/// Decides what to say, and when. Standard style: on fast roads a heads-up at 2 miles, a call at
/// half a mile (a quarter on slower streets), then the turn itself about 7 seconds before the
/// corner. Rally style: one co-driver note per corner, early enough to act on.
public final class VoicePromptPlanner {
    private static let finalLevel = 2
    private static let repeatWindowMs: Int64 = 45_000

    private var corner: String?
    /// Highest call already made for this corner.
    private var spoken = -1
    private var wasOffRoute = false
    private var lastPhrase: String?
    private var lastPhraseAtMs: Int64 = 0

    public init() {}

    public func reset() {
        corner = nil
        spoken = -1
        wasOffRoute = false
    }

    /// What to say for this GPS fix, or nil. Call once per fix while following a route.
    public func next(
        _ guidance: Guidance?, speedMph: Double, metric: Bool, rally: Bool, timing: CalloutTiming = .normal, nowMs: Int64
    ) -> String? {
        guard let g = guidance else {
            corner = nil
            wasOffRoute = false
            return nil
        }
        if g.offRoute {
            defer { wasOffRoute = true }
            return wasOffRoute ? nil : rally ? "Off route. Rerouting." : "Rerouting."
        }
        wasOffRoute = false

        // Where the corner sits on the route identifies it, so a new route restarts the calls.
        let position = Int(((g.remainingMeters - g.distanceToTurnMeters) / 25).rounded())
        let key = "\(g.note.callout)@\(position)"
        if key != corner {
            corner = key
            spoken = -1
        }
        let stages = VoicePromptPlanner.callStages(metric: metric, speedMph: speedMph, timing: timing, rally: rally)
        guard let level = stages.last(where: { g.distanceToTurnMeters <= $0.meters })?.level, level > spoken else { return nil }
        spoken = level
        let last = level == VoicePromptPlanner.finalLevel
        let phrase = rally
            ? VoicePromptPlanner.rallyCall(g, g.distanceToTurnMeters, metric: metric, finalCall: last)
            : VoicePromptPlanner.standardCall(g, last ? nil : g.distanceToTurnMeters, metric: metric)
        if phrase == lastPhrase && nowMs - lastPhraseAtMs < VoicePromptPlanner.repeatWindowMs { return nil }
        lastPhrase = phrase
        lastPhraseAtMs = nowMs
        return phrase
    }

    static func callStages(metric: Bool, speedMph: Double, timing: CalloutTiming, rally: Bool) -> [(level: Int, meters: Double)] {
        let speed = max(0, speedMph) * 0.44704
        let fast = speedMph >= 40
        let final: Double, main: Double, early: Double
        if rally {
            final = min(450, max((metric ? 150 : 152.4) * timing.scale, speed * timing.leadSeconds))
            main = max(final + 150, min(1700, max((metric ? 800 : 804.7) * timing.scale, speed * timing.leadSeconds * 4)))
        } else {
            final = min(450, max(60 * timing.scale, speed * timing.leadSeconds))
            let base = fast ? (metric ? 800 : 804.7) : (metric ? 400 : 402.3)
            main = max(base * timing.scale, final + 150)
        }
        early = max((metric ? 3000 : 3218.7) * timing.scale, main + 500)
        return (fast ? [(0, early)] : []) + [(1, main), (finalLevel, final)]
    }

    static func standardCall(_ g: Guidance, _ distance: Double?, metric: Bool) -> String {
        let action: String
        switch g.note.grade {
        case .finish: action = distance == nil ? "Your destination is ahead" : "you will arrive at your destination"
        case .start: action = distance == nil ? "The stage start is ahead" : "you will reach the stage start"
        default:
            if let road = g.roadName, !road.isEmpty {
                action = g.note.spokenInstruction + " onto \(road)"
            } else if let to = g.destinations, !to.isEmpty {
                action = g.note.spokenInstruction + " toward \(to)"
            } else {
                action = g.note.spokenInstruction
            }
        }
        if let distance = distance {
            let control = g.control.map { "\($0.spoken), " } ?? ""
            return "In \(spokenDistance(distance, metric: metric)), \(control)\(lowerFirst(action))."
        }
        // On the turn itself, an earlier light would be taken for the one that is meant.
        if let control = g.control, g.isControlNext {
            return upperFirst(control.spoken) + ", " + lowerFirst(action) + (g.into.map { ", then \(lowerFirst($0.spokenInstruction))" } ?? "") + "."
        }
        // "Then ..." only on the turn itself, when the next one follows right away.
        return action + (g.into.map { ", then \(lowerFirst($0.spokenInstruction))" } ?? "") + "."
    }

    static func rallyCall(_ g: Guidance, _ distance: Double, metric: Bool, finalCall: Bool = true) -> String {
        let into = finalCall ? g.into.map { " into \(rallyNote($0))" } ?? "" : ""
        let lead = distance < 40 ? ""
            : (finalCall ? rallyDistance(distance, metric: metric) : spokenDistance(distance, metric: metric)) + ", "
        let control = g.control.flatMap { !finalCall || g.isControlNext ? " \($0.spoken)" : nil } ?? ""
        return upperFirst(lead + rallyNote(g.note) + control + into) + "."
    }

    private static func rallyNote(_ note: PaceNote) -> String {
        switch note.grade {
        case .start: return "stage start"
        case .finish: return "flying finish"
        case .straight: return "flat"
        case .keep: return "keep \(note.side)"
        case .exit: return note.exitNumber.map { "exit \($0), \(note.side) lane" } ?? "exit \(note.side) lane"
        case .roundabout: return "roundabout" + (note.roundaboutExit.map { ", exit \($0)" } ?? "")
        case .square: return "square \(note.side)"
        case .hairpin: return "hairpin \(note.side)"
        default: return "\(note.grade.label) \(note.side)"
        }
    }

    private static func rallyDistance(_ meters: Double, metric: Bool) -> String {
        if metric { return "\(round(meters, to: meters < 200 ? 10 : 50))" }
        let feet = meters * UnitFormatter.feetPerMeter
        return "\(round(feet, to: feet < 500 ? 50 : 100)) feet"
    }

    /// A distance read out loud, in the usual steps: "500 feet", "half a mile", "1.5 kilometers".
    static func spokenDistance(_ meters: Double, metric: Bool) -> String {
        func half(_ value: Double) -> String {
            let v = (value * 2).rounded() / 2
            return v == v.rounded() ? "\(Int(v))" : "\(v)"
        }
        if metric {
            if meters < 950 { return "\(max(50, round(meters, to: meters < 300 ? 50 : 100))) meters" }
            let km = meters / 1000
            return km < 1.25 ? "1 kilometer" : km < 10 ? "\(half(km)) kilometers" : "\(Int(km.rounded())) kilometers"
        }
        let feet = meters * UnitFormatter.feetPerMeter
        if feet < 900 { return "\(max(100, round(feet, to: 100))) feet" }
        let miles = meters / UnitFormatter.metersPerMile
        switch miles {
        case ..<0.2: return "1,000 feet"
        case ..<0.375: return "a quarter mile"
        case ..<0.625: return "half a mile"
        case ..<0.875: return "three quarters of a mile"
        case ..<1.25: return "1 mile"
        case ..<10: return "\(half(miles)) miles"
        default: return "\(Int(miles.rounded())) miles"
        }
    }

    private static func round(_ value: Double, to step: Int) -> Int { Int((value / Double(step)).rounded()) * step }
    private static func lowerFirst(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }
    private static func upperFirst(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }

    static func ordinal(_ n: Int) -> String {
        if (11...13).contains(n % 100) { return "\(n)th" }
        return "\(n)" + (["st", "nd", "rd"].indices.contains(n % 10 - 1) ? ["st", "nd", "rd"][n % 10 - 1] : "th")
    }
}

/// Time left, distance left and arrival time while following a route.
public enum TripInfo {
    /// The route's time scaled by how much of it is still ahead.
    public static func remainingSeconds(routeSeconds: Double, routeMeters: Double, remainingMeters: Double) -> Double {
        guard routeSeconds > 0 else { return 0 }
        guard routeMeters > 0 else { return routeSeconds }
        return routeSeconds * min(1, max(0, remainingMeters / routeMeters))
    }

    public static func timeLeft(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(minutes % 60) min"
    }

    public static func distanceLeft(_ meters: Double, metric: Bool) -> String {
        let m = max(0, meters)
        let big = metric ? m / 1000 : m / UnitFormatter.metersPerMile
        let unit = metric ? "km" : "mi"
        if big >= 10 { return "\(Int(big.rounded())) \(unit)" }
        if big >= (metric ? 1 : 0.1) { return UnitFormatter.format("%.1f \(unit)", big) }
        let small = metric ? m : m * UnitFormatter.feetPerMeter
        return "\(max(50, Int((small / 50).rounded()) * 50)) \(metric ? "m" : "ft")"
    }
}
