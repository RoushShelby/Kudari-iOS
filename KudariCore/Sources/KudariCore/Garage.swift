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
    private static let maxGapMeters = 2_000.0

    public init() {}

    public init(_ route: [RoutePoint]) {
        var place: [Int64: Int] = [:]
        var current: Int64?
        var firstPass = false
        for (a, b) in zip(route, route.dropFirst()) {
            let dLat = b.lat - a.lat, dLng = b.lng - a.lng
            let east = dLng * cos(b.lat * .pi / 180)
            let length = (dLat * dLat + east * east).squareRoot() * RoadTrace.metersPerDegree
            guard length > 0, length <= RoadTrace.maxGapMeters else { continue }
            let steps = Int((length / RoadTrace.stepMeters).rounded(.up))
            for step in 0..<steps {
                let t = (Double(step) + 0.5) / Double(steps)
                let cell = RoadTrace.cell(a.lat + dLat * t, a.lng + dLng * t)
                if cell != current {
                    firstPass = place[cell] == nil
                    current = cell
                }
                guard firstPass else { continue }
                if let i = place[cell] {
                    meters[i] += Float(length / Double(steps))
                } else {
                    place[cell] = cells.count
                    cells.append(cell)
                    meters.append(Float(length / Double(steps)))
                }
            }
        }
    }

    /// Meters on roads not near any square in `driven`.
    func newMeters(notIn driven: Set<Int64>) -> Double {
        zip(cells, meters).reduce(0) { $0 + (RoadTrace.isNear($1.0, driven) ? 0 : Double($1.1)) }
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

    private static func cell(_ lat: Double, _ lng: Double) -> Int64 {
        // One width per degree of latitude, so squares in neighboring rows line up.
        let shrink = cos((lat.rounded(.down) + 0.5) * .pi / 180)
        return key(Int((lat / cellDegrees).rounded(.down)), Int((lng * shrink / cellDegrees).rounded(.down)))
    }
}

/// A car in the driver's Garage.
public struct GarageCar: Codable, Equatable {
    public let id: String
    public var name: String
    /// The ready-made car it was made from, such as `hatch-red`, or empty for a photo.
    public var presetKey: String
    public var backgroundKey: String
    public let createdAtMs: Int64

    public init(id: String = UUID().uuidString, name: String, presetKey: String, backgroundKey: String = GarageScene.garage.rawValue, createdAtMs: Int64) {
        self.id = id
        self.name = name
        self.presetKey = presetKey
        self.backgroundKey = backgroundKey
        self.createdAtMs = createdAtMs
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

    public var key: String { "\(body.rawValue)-\(paint.rawValue)" }
    public var name: String { "\(paint.label) \(body.label.lowercased())" }

    public static let all = Body.allCases.flatMap { body in Paint.allCases.map { GaragePreset(body: body, paint: $0) } }
}
