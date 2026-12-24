import Foundation

/// One turn instruction from the route server, placed along the route line.
public struct RouteManeuver: Equatable {
    public var lat: Double
    public var lng: Double
    /// OSRM type: turn, end of road, fork, merge, roundabout, arrive, depart...
    public var type: String
    /// OSRM modifier: left, slight left, sharp left, straight, uturn...
    public var modifier: String?
    public var bearingBefore: Int
    public var bearingAfter: Int
    /// The road after the turn.
    public var roadName: String?
    public var distanceFromStartMeters: Double
    public var roundaboutExit: Int?
    /// True for a stop along the way (the stage's start line), not the destination.
    public var isWaypoint: Bool
    /// Highway exit number from the signs, such as "261".
    public var exitNumber: String?
    /// Where a ramp or fork leads, from the signs.
    public var destinations: String?

    public init(
        lat: Double = 0, lng: Double = 0, type: String, modifier: String? = nil,
        bearingBefore: Int = 0, bearingAfter: Int = 0, roadName: String? = nil,
        distanceFromStartMeters: Double = 0, roundaboutExit: Int? = nil, isWaypoint: Bool = false,
        exitNumber: String? = nil, destinations: String? = nil
    ) {
        self.lat = lat
        self.lng = lng
        self.type = type
        self.modifier = modifier
        self.bearingBefore = bearingBefore
        self.bearingAfter = bearingAfter
        self.roadName = roadName
        self.distanceFromStartMeters = distanceFromStartMeters
        self.roundaboutExit = roundaboutExit
        self.isWaypoint = isWaypoint
        self.exitNumber = exitNumber
        self.destinations = destinations
    }
}

public enum PaceDirection { case left, right, straight }

/// Rally corner calls: 6 is the gentlest bend and 1 the tightest, then a square (about 90 degrees
/// at a junction) and a hairpin.
public enum PaceNoteGrade: String {
    case six = "6"
    case five = "5"
    case four = "4"
    case three = "3"
    case two = "2"
    case one = "1"
    case square = "Sq"
    case hairpin = "Hp"
    case keep = "Kp"
    case exit = "Exit"
    case roundabout = "Rb"
    case straight = "Str"
    case start = "Start"
    case finish = "Fin"

    public var label: String { rawValue }

    /// Sign color, 0xRRGGBB: green for fast corners through to red for hairpins. Lane choices are
    /// violet, since they aren't corners.
    public var color: UInt32 {
        switch self {
        case .six, .five, .straight: return 0x22E06B
        case .keep, .exit: return 0xB48CFF
        case .four: return 0xC6E01F
        case .three: return 0xFFC21A
        case .square, .two: return 0xFF7A1A
        case .one: return 0xFF4D2E
        case .hairpin: return 0xFF2D4A
        case .roundabout: return 0x38BDF8
        case .start, .finish: return 0xF5F5F5
        }
    }
}

public struct PaceNote: Equatable {
    public var grade: PaceNoteGrade
    public var direction: PaceDirection
    /// Degrees, negative for left.
    public var turnAngle: Int
    public var roundaboutExit: Int?
    public var exitNumber: String?

    public init(_ grade: PaceNoteGrade, _ direction: PaceDirection, _ turnAngle: Int, roundaboutExit: Int? = nil, exitNumber: String? = nil) {
        self.grade = grade
        self.direction = direction
        self.turnAngle = turnAngle
        self.roundaboutExit = roundaboutExit
        self.exitNumber = exitNumber
    }

    var side: String {
        switch direction {
        case .left: return "left"
        case .right: return "right"
        case .straight: return "straight"
        }
    }

    /// Co-driver style, such as "6 Left", "Sq Right", "Finish".
    public var callout: String {
        let word = side.prefix(1).uppercased() + side.dropFirst()
        switch grade {
        case .start: return "Start"
        case .finish: return "Finish"
        case .straight: return "Straight"
        case .roundabout: return "Roundabout" + (roundaboutExit.map { " exit \($0)" } ?? "")
        case .keep: return "Keep " + word
        case .exit: return "Exit " + word
        default: return "\(grade.label) \(word)"
        }
    }

    /// Plain driving words, such as "Turn left" or "Keep right".
    public var instruction: String {
        switch grade {
        case .start: return "Stage start"
        case .finish: return "Arrive at your destination"
        case .straight: return "Continue straight"
        case .keep: return "Keep \(side)"
        case .exit: return "Take the exit on the \(side)"
        case .roundabout:
            return "At the roundabout, take the " + (roundaboutExit.map { VoicePromptPlanner.ordinal($0) + " exit" } ?? "exit")
        case .six, .five: return "Slight \(side)"
        case .four, .three, .square: return "Turn \(side)"
        case .two, .one: return "Turn sharp \(side)"
        case .hairpin: return abs(turnAngle) >= 170 ? "Make a U-turn" : "Turn sharp \(side)"
        }
    }

    public var spokenInstruction: String {
        if grade == .exit, let number = exitNumber, !number.isEmpty { return "Take exit \(number) on the \(side)" }
        return instruction
    }

    /// Short form, for the "then ..." part of a card.
    public var shortInstruction: String {
        switch grade {
        case .finish: return "Arrive"
        case .roundabout: return "Roundabout" + (roundaboutExit.map { ", exit \($0)" } ?? "")
        default: return instruction
        }
    }
}

/// The live note shown while following a route.
public struct Guidance: Equatable {
    public var note: PaceNote
    public var distanceToTurnMeters: Double
    public var roadName: String?
    public var destinations: String?
    /// A second corner close behind the first ("6 Left into Sq Right").
    public var into: PaceNote?
    public var remainingMeters: Double
    public var offRoute: Bool
    /// The light or stop sign that the turn is made at.
    public var control: RoadControlType?
    /// False while there is another one of these before the turn, which "at the light" could be taken for.
    public var isControlNext = true

    public init(
        note: PaceNote, distanceToTurnMeters: Double, roadName: String? = nil, destinations: String? = nil,
        into: PaceNote? = nil, remainingMeters: Double = 0, offRoute: Bool = false
    ) {
        self.note = note
        self.distanceToTurnMeters = distanceToTurnMeters
        self.roadName = roadName
        self.destinations = destinations
        self.into = into
        self.remainingMeters = remainingMeters
        self.offRoute = offRoute
    }
}

public enum PaceNoteGrader {
    static func signedTurnAngle(_ before: Int, _ after: Int) -> Int {
        var delta = (after - before) % 360
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    /// The call for a turn, or nil when it needs none (straight on, a road that changes its name).
    public static func grade(_ m: RouteManeuver) -> PaceNote? {
        let angle = signedTurnAngle(m.bearingBefore, m.bearingAfter)
        let modifier = m.modifier ?? ""
        let named: PaceDirection? = modifier.contains("left") ? .left : modifier.contains("right") ? .right : nil
        let direction: PaceDirection = named
            ?? (modifier == "uturn" || angle < -8 ? .left : angle > 8 ? .right : .straight)
        // OSRM's modifier describes the turn better than the two bearings at the junction, which
        // follow turn lanes. Keep the angle inside the range the modifier allows.
        let size = adjusted(abs(angle), modifier)
        let side: PaceDirection = direction == .straight ? .right : direction

        switch m.type {
        case "depart", "exit roundabout", "exit rotary":
            return nil
        case "arrive":
            return PaceNote(m.isWaypoint ? .start : .finish, .straight, 0)
        case "roundabout", "rotary", "roundabout turn":
            return PaceNote(.roundabout, direction, angle, roundaboutExit: m.roundaboutExit)
        case "off ramp" where size < 35 && !isRealTurn(modifier):
            return PaceNote(.exit, side, angle, exitNumber: m.exitNumber)
        case "fork" where size < 35 && !isRealTurn(modifier),
             "on ramp" where size < 35 && !isRealTurn(modifier),
             "merge" where size < 35 && !isRealTurn(modifier):
            return PaceNote(.keep, side, angle)
        case "off ramp", "fork", "on ramp", "merge":
            return PaceNote(grade(angle: size, junction: false, modifier), direction, angle)
        case "new name", "continue", "notification":
            return size < 30 && modifier != "uturn" ? nil : PaceNote(grade(angle: size, junction: false, modifier), direction, angle)
        default:
            if modifier == "straight" || (size < 12 && named == nil) { return nil }
            return PaceNote(grade(angle: size, junction: true, modifier), direction, angle)
        }
    }

    private static func isRealTurn(_ modifier: String) -> Bool {
        modifier == "uturn"
            || ((modifier.contains("left") || modifier.contains("right")) && !modifier.hasPrefix("slight"))
    }

    private static func adjusted(_ angle: Int, _ modifier: String) -> Int {
        if modifier.hasPrefix("sharp") { return min(179, max(110, angle)) }
        if modifier.hasPrefix("slight") { return min(44, angle) }
        if modifier == "left" || modifier == "right" { return min(149, max(60, angle)) }
        return angle
    }

    private static func grade(angle: Int, junction: Bool, _ modifier: String) -> PaceNoteGrade {
        if modifier == "uturn" || angle >= 150 { return .hairpin }
        switch angle {
        case 128...: return .one
        case 108...: return .two
        case 78...: return junction ? .square : .three
        case 60...: return .three
        case 45...: return .four
        case 30...: return .five
        default: return .six
        }
    }

    /// Distance to a turn, rounded the way signs are: "280 ft", "0.4 mi", "150 m".
    public static func distance(_ meters: Double, metric: Bool) -> String {
        let m = max(0, meters)
        func down(_ value: Double, to step: Int) -> Int { Int(value / Double(step)) * step }
        if metric {
            return m < 1000 ? "\(down(m, to: m < 100 ? 5 : 10)) m" : UnitFormatter.format("%.1f km", m / 1000)
        }
        let feet = m * UnitFormatter.feetPerMeter
        return feet < 1000
            ? "\(down(feet, to: feet < 300 ? 10 : 50)) ft"
            : UnitFormatter.format("%.1f mi", m / UnitFormatter.metersPerMile)
    }
}

/// Follows the car along a route: where it is, how far off the line, and which note is next.
public final class RouteProgressTracker {
    public struct Match: Equatable {
        public let alongMeters: Double
        public let offsetMeters: Double
        let segment: Int
        /// Which way the route runs here, in degrees.
        let bearing: Double
    }

    /// Slower than this, the GPS direction is noise.
    private static let headingMinMph = 8.0
    /// A piece of the route that runs the other way only counts when nothing that runs the car's way
    /// is about this much further off.
    private static let oppositeCost = 30.0
    /// The car can't have moved this far along the route since the last fix, so such a piece has to
    /// be clearly closer.
    private static let farAlong = 300.0
    private static let farAlongCost = 15.0

    public let points: [GeoPoint]
    public let totalMeters: Double
    private let cumulative: [Double]
    private let notes: [(at: RouteManeuver, note: PaceNote)]
    private var lastIndex = 0
    private var lastAlong: Double?

    /// Lights and stop signs on this route. They arrive a moment after the route itself.
    public var controls: [RouteControl] = [] {
        didSet {
            junctions = RouteControls.perJunction(controls)
            turnControls = notes.map { at, note in
                RouteProgressTracker.corners.contains(note.grade) ? RouteControls.atTurn(controls, at.distanceFromStartMeters) : nil
            }
        }
    }
    private var junctions: [RouteControl] = []
    /// What each note's turn is made at.
    private var turnControls: [RoadControlType?] = []

    /// Real corners, where "at the light" helps. Lane choices, exits, roundabouts and the finish aren't.
    private static let corners: Set<PaceNoteGrade> = [.six, .five, .four, .three, .two, .one, .square, .hairpin]

    /// With `stageCorners`, every corner in the road's shape is called, not only the junctions.
    public init(points: [GeoPoint], maneuvers: [RouteManeuver], stageCorners: Bool = false) {
        self.points = points
        var total = 0.0
        var sums: [Double] = []
        sums.reserveCapacity(points.count)
        for (i, p) in points.enumerated() {
            if i > 0 { total += Geo.haversineMeters(points[i - 1].lat, points[i - 1].lng, p.lat, p.lng) }
            sums.append(total)
        }
        cumulative = sums
        totalMeters = total
        // The router's distances are placed on the line itself, so the countdown ends at the turn.
        var graded = RouteProgressTracker.snapped(maneuvers, to: points, sums).compactMap { m in PaceNoteGrader.grade(m).map { (at: m, note: $0) } }
        if stageCorners {
            graded += StageCorners.asManeuverNotes(points, routerTurnsAt: graded.map { $0.at.distanceFromStartMeters })
            graded.sort { $0.at.distanceFromStartMeters < $1.at.distanceFromStartMeters }
        }
        notes = graded
    }

    /// Routers measure a little differently, which adds up on a long route to turns that are called
    /// late. A turn that isn't found on the line keeps the router's distance.
    private static func snapped(_ maneuvers: [RouteManeuver], to points: [GeoPoint], _ along: [Double]) -> [RouteManeuver] {
        maneuvers.map { maneuver in
            let slack = 60 + maneuver.distanceFromStartMeters * 0.02
            var best = (meters: 15.0, along: maneuver.distanceFromStartMeters)
            for (i, p) in points.enumerated() where abs(along[i] - maneuver.distanceFromStartMeters) <= slack {
                let off = Geo.haversineMeters(p.lat, p.lng, maneuver.lat, maneuver.lng)
                if off < best.meters { best = (off, along[i]) }
            }
            var maneuver = maneuver
            maneuver.distanceFromStartMeters = best.along
            return maneuver
        }
    }

    /// Where on the route the car is. A route can pass the same place twice, such as out and back on
    /// one road, so the piece that runs the car's way and carries on from the last match wins.
    public func match(_ fix: GeoPoint) -> Match? {
        match(lat: fix.lat, lng: fix.lng, heading: fix.speedMph >= RouteProgressTracker.headingMinMph && fix.bearing > 0 ? fix.bearing : nil)
    }

    /// Whether the car has clearly left the route: far from it, some way from it and driving in
    /// another direction, or on it but going back the way it came.
    public func hasLeft(_ match: Match, _ fix: GeoPoint, accuracyMeters: Double) -> Bool {
        if match.offsetMeters > max(45, accuracyMeters * 1.5 + 15) { return fix.speedMph >= 4 }
        guard fix.speedMph >= RouteProgressTracker.headingMinMph, fix.bearing > 0 else { return false }
        let turn = abs(LiveMotionSmoother.shortestDelta(from: fix.bearing, to: match.bearing))
        return (fix.speedMph >= 15 && turn > 150) || (match.offsetMeters > max(15, accuracyMeters) && turn > 60)
    }

    public func match(lat: Double, lng: Double, heading: Double? = nil) -> Match? {
        guard points.count >= 2 else { return nil }
        var best = nearest(lat, lng, heading, from: max(0, lastIndex - 40), to: min(points.count - 1, lastIndex + 400))
        if best == nil || best!.offsetMeters > 60 {
            // Lost (a GPS jump, a tunnel): search the whole route.
            if let anywhere = nearest(lat, lng, heading, from: 0, to: points.count - 1),
               best == nil || anywhere.offsetMeters < best!.offsetMeters {
                best = anywhere
            }
        }
        if let best = best {
            lastIndex = best.segment
            lastAlong = best.alongMeters
        }
        return best
    }

    private func nearest(_ lat: Double, _ lng: Double, _ heading: Double?, from: Int, to: Int) -> Match? {
        var best: Match?
        var bestCost = Double.infinity
        for i in from..<max(from, to) {
            let (a, b) = (points[i], points[i + 1])
            let (t, d) = Geo.project(lat, lng, onto: a, b)
            guard d < bestCost else { continue }
            let along = cumulative[i] + t * (cumulative[i + 1] - cumulative[i])
            let bearing = atan2((b.lng - a.lng) * Geo.metersPerLng(at: lat), (b.lat - a.lat) * Geo.metersPerLat) * 180 / .pi
            var cost = d
            if let heading = heading, abs(LiveMotionSmoother.shortestDelta(from: heading, to: bearing)) > 120 { cost += RouteProgressTracker.oppositeCost }
            if let last = lastAlong, abs(along - last) > RouteProgressTracker.farAlong { cost += RouteProgressTracker.farAlongCost }
            if cost < bestCost {
                bestCost = cost
                best = Match(alongMeters: along, offsetMeters: d, segment: i, bearing: bearing)
            }
        }
        return best
    }

    public func guidance(at along: Double, offRoute: Bool) -> Guidance? {
        // A note stays up until the car is a few meters past the corner.
        guard let i = notes.firstIndex(where: { $0.at.distanceFromStartMeters > along - 6 }) else { return nil }
        let (at, note) = notes[i]
        var into: PaceNote?
        if i + 1 < notes.count {
            let next = notes[i + 1]
            if next.at.distanceFromStartMeters - at.distanceFromStartMeters <= 120 && next.note.grade != .straight {
                into = next.note
            }
        }
        var guidance = Guidance(
            note: note,
            distanceToTurnMeters: max(0, at.distanceFromStartMeters - along),
            roadName: at.roadName,
            destinations: at.destinations,
            into: into,
            remainingMeters: max(0, totalMeters - along),
            offRoute: offRoute
        )
        if turnControls.indices.contains(i), let control = turnControls[i] {
            guidance.control = control
            guidance.isControlNext = !junctions.contains {
                $0.type == control && $0.alongMeters > along + 5 && $0.alongMeters < at.distanceFromStartMeters - control.reachBefore
            }
        }
        return guidance
    }

    /// The point this far along the route.
    public func point(at along: Double) -> GeoPoint? {
        guard points.count >= 2 else { return nil }
        let target = min(totalMeters, max(0, along))
        var low = 0
        var high = points.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if cumulative[mid] <= target { low = mid } else { high = mid }
        }
        let length = cumulative[high] - cumulative[low]
        let t = length > 0.01 ? (target - cumulative[low]) / length : 0
        let (a, b) = (points[low], points[high])
        return GeoPoint(lat: a.lat + (b.lat - a.lat) * t, lng: a.lng + (b.lng - a.lng) * t)
    }
}

extension Geo {
    static let metersPerLat = 111_320.0
    static func metersPerLng(at lat: Double) -> Double { max(1, metersPerLat * cos(radians(lat))) }

    /// How far along a-b (0...1) the closest point to the position is, and its distance in meters.
    static func project(_ lat: Double, _ lng: Double, onto a: GeoPoint, _ b: GeoPoint) -> (t: Double, meters: Double) {
        let perLng = metersPerLng(at: lat)
        let ax = (a.lng - lng) * perLng, ay = (a.lat - lat) * metersPerLat
        let dx = (b.lng - a.lng) * perLng, dy = (b.lat - a.lat) * metersPerLat
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared > 1e-6 ? min(1, max(0, (-ax * dx - ay * dy) / lengthSquared)) : 0
        let x = ax + t * dx, y = ay + t * dy
        return (t, (x * x + y * y).squareRoot())
    }
}
