import Foundation

/// One saved drive, as far as the Garage cares about it.
public struct GarageDrive {
    public let id: String
    /// Empty for a drive without a car.
    public let vehicleId: String
    public let finishedAtMs: Int64
    public let distanceMeters: Double
    public let trace: RoadTrace

    public init(id: String, vehicleId: String, finishedAtMs: Int64, distanceMeters: Double, trace: RoadTrace) {
        self.id = id
        self.vehicleId = vehicleId
        self.finishedAtMs = finishedAtMs
        self.distanceMeters = distanceMeters
        self.trace = trace
    }
}

/// What one drive earned.
public struct DriveXp: Equatable {
    public let miles: Double
    public let newRoadMiles: Double

    public var forMiles: Int { Int((miles * GarageXp.perMile).rounded()) }
    public var forNewRoads: Int { Int((newRoadMiles * GarageXp.perNewRoadMile).rounded()) }
    /// Shorter drives still earn their miles, but not the finished-drive bonus.
    public var forFinishing: Int { miles >= GarageXp.minFinishedMiles ? GarageXp.perDrive : 0 }
    public var total: Int { forMiles + forNewRoads + forFinishing }
}

/// The ranks a car goes through, in order, each from its own level on.
public enum GarageRank: Int, CaseIterable {
    case wakaba = 1
    case sundayDriver = 10
    case gravelRookie = 20
    case tougeRegular = 30
    case apexHunter = 40
    case stageWinner = 50
    case downhillAce = 60
    case poleSitter = 70
    case nightRunner = 80
    case rallyChampion = 90
    case kudariLegend = 100

    public var fromLevel: Int { rawValue }

    public var label: String {
        switch self {
        case .wakaba: return "Wakaba"
        case .sundayDriver: return "Sunday Driver"
        case .gravelRookie: return "Gravel Rookie"
        case .tougeRegular: return "Touge Regular"
        case .apexHunter: return "Apex Hunter"
        case .stageWinner: return "Stage Winner"
        case .downhillAce: return "Downhill Ace"
        case .poleSitter: return "Pole Sitter"
        case .nightRunner: return "Night Runner"
        case .rallyChampion: return "Rally Champion"
        case .kudariLegend: return "Kudari Legend"
        }
    }

    /// The rank after this one, or nil at the top.
    public var next: GarageRank? { GarageRank.allCases.first { $0.fromLevel > fromLevel } }

    public static func at(level: Int) -> GarageRank { allCases.last { level >= $0.fromLevel } ?? .wakaba }
}

/// How far a car has come.
public struct GarageProgress: Equatable {
    public private(set) var drives = 0
    public private(set) var miles = 0.0
    public private(set) var newRoadMiles = 0.0
    public private(set) var xp = 0

    public init() {}

    mutating func add(_ drive: DriveXp) {
        drives += 1
        miles += drive.miles
        newRoadMiles += drive.newRoadMiles
        // Added up drive by drive, so it is exactly what each drive said it earned.
        xp += drive.total
    }

    /// The same car with more XP, for a level bar that fills up step by step.
    public func adding(xp more: Int) -> GarageProgress {
        var next = self
        next.xp += more
        return next
    }

    public var level: Int { GarageXp.levelAndRest(xp).level }
    public var rank: GarageRank { .at(level: level) }
    /// XP earned since reaching the level, out of `xpForNextLevel`.
    public var xpIntoLevel: Int { GarageXp.levelAndRest(xp).rest }
    public var xpForNextLevel: Int { GarageXp.toNextLevel(level) }
    public var isAtMaxLevel: Bool { level >= GarageXp.maxLevel }
}

/// What a drive earned, with its car's progress right before and after it.
public struct DriveReward {
    public let xp: DriveXp
    public let before: GarageProgress
    public let after: GarageProgress
    public var leveledUp: Bool { after.level > before.level }
    public var newRank: GarageRank? { after.rank != before.rank ? after.rank : nil }
}

/// Garage XP, with the Android app's amounts. It comes from miles, finished drives and roads never
/// driven before. Speed is never part of it, so driving faster never pays. Nothing is stored: it is
/// worked out from the saved drives.
public enum GarageXp {
    static let perMile = 10.0
    static let perDrive = 50
    static let perNewRoadMile = 15.0
    static let minFinishedMiles = 0.5
    static let maxLevel = 100
    private static let metersPerMile = 1609.344

    /// XP from this level to the next: a little more each time, up to a limit.
    public static func toNextLevel(_ level: Int) -> Int { min(2_500, 500 + 25 * (level - 1)) }

    static func levelAndRest(_ xp: Int) -> (level: Int, rest: Int) {
        var level = 1, rest = xp
        while level < maxLevel && rest >= toNextLevel(level) {
            rest -= toNextLevel(level)
            level += 1
        }
        return (level, rest)
    }

    /// What each drive earned, first drive to last. A road is new only the first time it is driven
    /// in any car, and drives without a car still mark their roads as driven.
    static func earned(_ drives: [GarageDrive]) -> [(drive: GarageDrive, xp: DriveXp)] {
        var driven = Set<Int64>()
        return drives.sorted { $0.finishedAtMs < $1.finishedAtMs }.map { drive in
            // GPS wander can make the trace a little longer than the drive.
            let new = min(drive.distanceMeters, drive.trace.newMeters(notIn: driven))
            driven.formUnion(drive.trace.cells)
            return (drive, DriveXp(miles: drive.distanceMeters / metersPerMile, newRoadMiles: new / metersPerMile))
        }
    }

    public static func progressByCar(_ drives: [GarageDrive]) -> [String: GarageProgress] {
        var cars: [String: GarageProgress] = [:]
        for (drive, xp) in earned(drives) where !drive.vehicleId.isEmpty {
            cars[drive.vehicleId, default: GarageProgress()].add(xp)
        }
        return cars
    }

    /// What one drive earned, or nil when it isn't in `drives` or had no car.
    public static func reward(_ drives: [GarageDrive], id: String) -> DriveReward? {
        let all = earned(drives)
        guard let at = all.firstIndex(where: { $0.drive.id == id }), !all[at].drive.vehicleId.isEmpty else { return nil }
        var before = GarageProgress()
        for (drive, xp) in all[..<at] where drive.vehicleId == all[at].drive.vehicleId { before.add(xp) }
        var after = before
        after.add(all[at].xp)
        return DriveReward(xp: all[at].xp, before: before, after: after)
    }
}

/// The roads a drive covered, as squares of about 80 m in the order they were first entered, with
/// the meters driven on that first pass. The same road again in one drive adds nothing.
public struct RoadTrace: Codable, Equatable {
    public private(set) var cells: [Int64] = []
    public private(set) var meters: [Float] = []

    private static let cellDegrees = 0.0007
    private static let stepMeters = 25.0
    private static let metersPerDegree = 111_320.0
    /// A longer jump between two points is a gap in the recording, not a road.
    static let maxGapMeters = 2_000.0

    public init() {}

    public init(_ route: [RoutePoint]) {
        var place: [Int64: Int] = [:]
        var current: Int64?
        var firstPass = false
        RoadTrace.walk(route.map { GeoPoint(lat: $0.lat, lng: $0.lng) }) { _, at, length in
            let cell = RoadTrace.cell(at.lat, at.lng)
            if cell != current {
                firstPass = place[cell] == nil
                current = cell
            }
            guard firstPass else { return }
            if let i = place[cell] {
                meters[i] += Float(length)
            } else {
                place[cell] = cells.count
                cells.append(cell)
                meters.append(Float(length))
            }
        }
    }

    /// Walks a line in steps of up to 25 m, giving the segment, each step's middle and its length.
    /// A map's own road has no gaps, only long straights, so it is walked without a `maxGap`.
    static func walk(_ line: [GeoPoint], maxGap: Double = maxGapMeters, _ step: (_ segment: Int, _ at: GeoPoint, _ meters: Double) -> Void) {
        for i in line.indices.dropFirst() {
            let (a, b) = (line[i - 1], line[i])
            let length = metersBetween(a, b)
            guard length > 0, length <= maxGap else { continue }
            let steps = Int((length / stepMeters).rounded(.up))
            for s in 0..<steps {
                let t = (Double(s) + 0.5) / Double(steps)
                step(i, GeoPoint(lat: a.lat + (b.lat - a.lat) * t, lng: a.lng + (b.lng - a.lng) * t), length / Double(steps))
            }
        }
    }

    /// A few points of a route, enough for a small drawing of it.
    public static func shape(of route: [RoutePoint], points: Int = 60) -> [Stage.Spot] {
        guard route.count > 1 else { return [] }
        let count = min(points, route.count)
        return (0..<count).map { i in
            let p = route[i * (route.count - 1) / (count - 1)]
            return Stage.Spot(lat: p.lat, lng: p.lng)
        }
    }

    static func metersBetween(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let north = b.lat - a.lat, east = (b.lng - a.lng) * cos(b.lat * .pi / 180)
        return (north * north + east * east).squareRoot() * metersPerDegree
    }

    /// Whether a point is in one of `cells` or at most about `reach` meters outside it.
    static func isWithin(_ at: GeoPoint, _ cells: Set<Int64>, reach: Double) -> Bool {
        if cells.contains(cell(at.lat, at.lng)) { return true }
        let dLat = reach / metersPerDegree, dLng = dLat / cos(at.lat * .pi / 180)
        for a in [-1.0, 0, 1] {
            for b in [-1.0, 0, 1] where cells.contains(cell(at.lat + a * dLat, at.lng + b * dLng)) { return true }
        }
        return false
    }

    /// The middle of a square.
    static func center(_ cell: Int64) -> GeoPoint {
        let lat = (Double(cell >> 32) + 0.5) * cellDegrees
        let column = Double(Int32(truncatingIfNeeded: cell))
        return GeoPoint(lat: lat, lng: (column + 0.5) * cellDegrees / shrink(lat))
    }

    /// Meters on roads not near any square in `driven`.
    func newMeters(notIn driven: Set<Int64>) -> Double { newMetersByCell(notIn: driven).reduce(0, +) }

    func newMetersByCell(notIn driven: Set<Int64>) -> [Double] {
        zip(cells, meters).map { RoadTrace.isNear($0, driven) ? 0 : Double($1) }
    }

    private static func key(_ row: Int, _ column: Int) -> Int64 { Int64(row) << 32 | Int64(column) & 0xFFFF_FFFF }

    /// GPS drifts between drives, so the squares around count as the same road.
    private static func isNear(_ cell: Int64, _ driven: Set<Int64>) -> Bool {
        let row = Int(cell >> 32), column = Int(Int32(truncatingIfNeeded: cell))
        for r in -1...1 {
            for c in -1...1 where driven.contains(key(row + r, column + c)) { return true }
        }
        return false
    }

    /// One width per degree of latitude, so squares in neighboring rows line up.
    private static func shrink(_ lat: Double) -> Double { cos((lat.rounded(.down) + 0.5) * .pi / 180) }

    static func cell(_ lat: Double, _ lng: Double) -> Int64 {
        key(Int((lat / cellDegrees).rounded(.down)), Int((lng * shrink(lat) / cellDegrees).rounded(.down)))
    }
}

/// A car in the driver's Garage.
public struct GarageCar: Codable, Equatable {
    public let id: String
    public var name: String
    /// The ready-made car it was made from, such as `hatch-red`, or empty for the driver's own picture.
    public var presetKey: String
    public var backgroundKey: String
    public let createdAtMs: Int64
    /// Whether it shows the photo of the real car instead of the chibi one.
    public var photoFirst: Bool
    /// Whether friends get that photo with the card. They see a chibi car otherwise.
    public var sharesPhoto = false
    /// Which way the driver's own chibi picture faces. The ready-made ones face left.
    public var artFacesRight = false

    public init(
        id: String = UUID().uuidString, name: String, presetKey: String, backgroundKey: String = GarageScene.garage.rawValue,
        createdAtMs: Int64, photoFirst: Bool = false
    ) {
        self.id = id
        self.name = name
        self.presetKey = presetKey
        self.backgroundKey = backgroundKey
        self.createdAtMs = createdAtMs
        self.photoFirst = photoFirst
    }

    public init(from decoder: Decoder) throws {
        let all = try decoder.container(keyedBy: CodingKeys.self)
        id = try all.decode(String.self, forKey: .id)
        name = try all.decode(String.self, forKey: .name)
        presetKey = try all.decode(String.self, forKey: .presetKey)
        backgroundKey = try all.decode(String.self, forKey: .backgroundKey)
        createdAtMs = try all.decode(Int64.self, forKey: .createdAtMs)
        // Before there were own chibi pictures, a car that wasn't ready-made was a photo.
        photoFirst = try all.decodeIfPresent(Bool.self, forKey: .photoFirst) ?? presetKey.isEmpty
        sharesPhoto = try all.decodeIfPresent(Bool.self, forKey: .sharesPhoto) ?? false
        artFacesRight = try all.decodeIfPresent(Bool.self, forKey: .artFacesRight) ?? false
    }

    /// Car ids name files on the phone, so one from outside has to be plain.
    static func isPlainId(_ id: String) -> Bool {
        (1...64).contains(id.utf8.count) && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
        }
    }

    public var preset: GaragePreset? { GaragePreset.all.first { $0.key == presetKey } }
    public var scene: GarageScene { GarageScene(rawValue: backgroundKey) ?? .garage }

    /// Which way the picture faces on the map. The pictures show the car's front on the left, so it
    /// is mirrored while the car moves right on the screen. A dead zone around straight up and down
    /// keeps it from flipping back and forth.
    public static func facesRight(screenHeading: Double, before: Bool) -> Bool {
        let right = sin(screenHeading * .pi / 180)
        return abs(right) > 0.25 ? right > 0 : before
    }
}

public enum GarageScene: String, CaseIterable {
    case rally, garage, minimal

    public var label: String {
        switch self {
        case .rally: return "Rally start"
        case .garage: return "Garage"
        case .minimal: return "Minimal"
        }
    }

    /// The car's width and where its middle and its tires are, as shares of the scene.
    public static let carWidth = 0.48
    public static let carMiddle = 0.5
    public static let wheelLine = 0.96
}

/// A ready-made car: one body in one color.
public struct GaragePreset: Equatable {
    public enum Body: String, CaseIterable {
        case coupe, sedan, hatch
        public var label: String { self == .hatch ? "Rally hatch" : rawValue.capitalized }
    }

    public enum Paint: String, CaseIterable {
        case red, blue, yellow
        public var label: String { rawValue.capitalized }
    }

    public let body: Body
    public let paint: Paint

    public init(body: Body, paint: Paint) {
        self.body = body
        self.paint = paint
    }

    public var key: String { "\(body.rawValue)-\(paint.rawValue)" }
    public var name: String { "\(paint.label) \(body.label.lowercased())" }

    /// What friends see of a car that only has a photo, until the driver shares it.
    public static let standIn = GaragePreset(body: .sedan, paint: .blue)

    public static let all = Body.allCases.flatMap { body in Paint.allCases.map { GaragePreset(body: body, paint: $0) } }
}
