import Foundation

/// How twisty a road is, from its shape on the map. For scale: a city avenue is under 50 degrees
/// per kilometer, a winding neighborhood road about 200, and the Tail of the Dragon over 400.
public enum RoadTier: Int, CaseIterable, Comparable {
    case straight, sweeper, twisty, touge

    public var label: String {
        switch self {
        case .straight: return "Straight"
        case .sweeper: return "Sweeper"
        case .twisty: return "Twisty"
        case .touge: return "Touge"
        }
    }

    var fromDegreesPerKm: Double { [0, 60, 150, 350][rawValue] }

    /// Shorter roads can't reach a tier: one bend in a side street isn't a mountain pass.
    private var minMeters: Double { [0, 500, 800, 1_600][rawValue] }

    static func of(degreesPerKm: Double, meters: Double) -> RoadTier {
        allCases.last { degreesPerKm >= $0.fromDegreesPerKm && meters >= $0.minMeters } ?? .straight
    }

    public static func < (a: RoadTier, b: RoadTier) -> Bool { a.rawValue < b.rawValue }
}

/// One OpenStreetMap piece of a road in the Road Book: its name and shape.
public struct BookWay: Codable, Equatable {
    let id: Int64
    let highway: String
    let isOneway: Bool
    let name: String?
    let ref: String?
    let firstNode: Int64
    let lastNode: Int64
    let lats: [Double]
    let lngs: [Double]

    init(_ way: RoadWay) {
        id = way.id
        highway = way.highway
        isOneway = way.oneway != 0
        name = way.name
        ref = way.ref
        firstNode = way.nodes.first ?? 0
        lastNode = way.nodes.last ?? 0
        lats = way.points.map { $0.lat }
        lngs = way.points.map { $0.lng }
    }

    var points: [GeoPoint] { zip(lats, lngs).map { GeoPoint(lat: $0, lng: $1) } }

    /// Freeways and other main highways, known by their number and far too long to finish.
    var isMainHighway: Bool { highway == "motorway" || highway == "trunk" }

    /// What the road is called, or nil when it doesn't get an entry: ramps, driveways, parking
    /// aisles and roads with no name.
    var title: String? {
        if highway == "service" || highway.hasSuffix("_link") { return nil }
        let number = ref?.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        return isMainHighway ? number ?? name : name ?? number
    }

    /// The same for every spelling of one name, such as "Rd" and "Road".
    var titleKey: String? { title.map { RoadData.normalize($0) } }
}

/// The road each square of a drive was on.
public struct DriveRoads: Codable, Equatable {
    /// An OpenStreetMap way for each of the trace's squares, or 0 for none.
    let wayByCell: [Int64]
    let ways: [BookWay]
    /// False when road data was missing for part of the drive, so it is worth trying again.
    public let isComplete: Bool

    /// Runs a saved route through the same matching that picks the speed limit while driving.
    /// `tile` gives the roads of a map tile, or nil when they can't be had.
    public static func match(_ route: [RoutePoint], _ trace: RoadTrace, tile: (RoadData.TileKey) -> RoadTile?) -> DriveRoads {
        let line = route.map { GeoPoint(lat: $0.lat, lng: $0.lng) }
        let tracker = SpeedLimitTracker()
        var metersOnWay: [Int64: [Int64: Double]] = [:]
        var ways: [Int64: RoadWay] = [:]
        var key: RoadData.TileKey?
        var loaded: RoadTile?
        var isMissing = false
        var step: Int64 = 0
        RoadTrace.walk(line) { i, at, meters in
            let here = RoadData.TileKey(lat: at.lat, lng: at.lng)
            if here != key {
                key = here
                loaded = tile(here)
                if loaded == nil { isMissing = true }
            }
            step += 1
            var on: Int64 = 0
            if let loaded = loaded {
                var bearing = Geo.bearing(line[i - 1].lat, line[i - 1].lng, line[i].lat, line[i].lng)
                // Zero means "unknown" to the tracker.
                if bearing == 0 { bearing = 360 }
                let fix = GeoPoint(lat: at.lat, lng: at.lng, speedMph: max(5, route[i].speed), bearing: bearing)
                _ = tracker.onFix(fix, accuracyMeters: 12, tiles: [loaded], nowMs: step * 1000)
                if let way = tracker.current {
                    // Crossing a road is not driving on it.
                    let angle = abs(LiveMotionSmoother.shortestDelta(from: RoadData.project(way, at.lat, at.lng).bearing, to: bearing))
                    if min(angle, 180 - angle) <= 45 {
                        ways[way.id] = way
                        on = way.id
                    }
                }
            }
            metersOnWay[RoadTrace.cell(at.lat, at.lng), default: [:]][on, default: 0] += meters
        }
        let wayByCell = trace.cells.map { metersOnWay[$0]?.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? 0 }
        let used = Set(wayByCell)
        return DriveRoads(
            wayByCell: wayByCell, ways: ways.values.filter { used.contains($0.id) }.sorted { $0.id < $1.id }.map(BookWay.init),
            isComplete: !isMissing
        )
    }
}

/// A road from end to end, as far as it was looked up.
public struct WholeRoad: Codable, Equatable {
    let ways: [BookWay]
    /// It goes on past the area that was looked at, so its full length isn't known.
    let goesOn: Bool
}

/// One road in the Road Book.
public struct RoadEntry: Equatable {
    /// The piece of it that was driven first.
    public let id: Int64
    public let title: String
    public let tier: RoadTier
    /// 0 dead straight to 1, with an equal share for each tier.
    public let twistiness: Double
    public let corners: Int
    public let hairpins: Int
    public let drivenMeters: Double
    /// The road's full length, or nil until it is looked up or when it goes on too far.
    public let totalMeters: Double?
    /// Worth looking up: a road one could drive all of.
    public let canLookUpWhole: Bool
    public let firstDrivenMs: Int64
    public let lastDrivenMs: Int64
    public let firstVehicleId: String
    public let drives: Int
    public let driven: [[GeoPoint]]
    public let notDriven: [[GeoPoint]]
    let ways: [BookWay]

    /// How much of it has been driven, 0 to 1, when its length is known. The last few meters at an
    /// end are often a turning circle nobody drives into.
    public var share: Double? {
        totalMeters.map { total in
            let share = min(1, drivenMeters / max(1, total))
            return share >= 0.96 ? 1 : share
        }
    }

    /// Finds the same road again after more of it was driven.
    public func isSameRoad(as other: RoadEntry) -> Bool {
        id == other.id || !Set(ways.map { $0.id }).isDisjoint(with: other.ways.map { $0.id })
    }

    public static func == (a: RoadEntry, b: RoadEntry) -> Bool {
        a.id == b.id && a.drivenMeters == b.drivenMeters && a.totalMeters == b.totalMeters && a.drives == b.drives
    }
}

/// Every named road the driver has driven. It is worked out from the saved drives and nothing else,
/// so it always agrees with them and with the Garage's new-road miles. Speed is never part of it.
public struct RoadBook {
    /// Newest find first.
    public let roads: [RoadEntry]
    public let newRoadMeters: Double
    /// The roads that were in no earlier drive, by drive id.
    public let finds: [String: [RoadEntry]]
    /// Drives whose roads haven't all been looked up yet.
    public let waiting: Int

    public static let empty = RoadBook(roads: [], newRoadMeters: 0, finds: [:], waiting: 0)

    /// Driving across a road or a few houses along it doesn't collect it.
    static let minMeters = 150.0
    private static let maxGapMeters = 160.0
    private static let gpsDriftMeters = 20.0
    private static let dividedMeters = 60.0
    /// Two roads of one name farther apart than squares of this size (about 7 km) are different.
    private static let areaDegrees = 0.06

    public func count(_ tier: RoadTier) -> Int { roads.filter { $0.tier == tier }.count }

    private struct Piece {
        let way: BookWay
        let cell: Int64
        let meters: Double
        let drive: Int
    }

    public static func build(_ drives: [GarageDrive], roads matched: [String: DriveRoads], whole: [WholeRoad] = []) -> RoadBook {
        let drives = drives.sorted { $0.finishedAtMs < $1.finishedAtMs }
        var ways: [Int64: BookWay] = [:]
        for found in matched.values {
            for way in found.ways { ways[way.id] = way }
        }
        var waiting = 0
        var titles: [String] = []
        var byTitle: [String: [Piece]] = [:]
        for (d, drive) in drives.enumerated() where !drive.trace.cells.isEmpty {
            let cells = drive.trace.cells, meters = drive.trace.meters
            guard let found = matched[drive.id], found.wayByCell.count == cells.count else {
                waiting += 1
                continue
            }
            if !found.isComplete { waiting += 1 }
            var lastOn: [String: Int] = [:]
            for c in cells.indices {
                guard let way = ways[found.wayByCell[c]], let key = way.titleKey else { continue }
                if byTitle[key] == nil { titles.append(key) }
                // A junction or a stretch of bad GPS can hide a square or two of the road.
                if let last = lastOn[key], isShortGap(cells, meters, last, c) {
                    for gap in last + 1..<c { byTitle[key]?.append(Piece(way: way, cell: cells[gap], meters: Double(meters[gap]), drive: d)) }
                }
                lastOn[key] = c
                byTitle[key, default: []].append(Piece(way: way, cell: cells[c], meters: Double(meters[c]), drive: d))
            }
        }

        var wholeByWay: [Int64: Int] = [:]
        for (i, road) in whole.enumerated() {
            for way in road.ways { wholeByWay[way.id] = i }
        }
        var entries: [RoadEntry] = []
        var finds: [String: [RoadEntry]] = [:]
        for title in titles {
            for road in splitByArea(byTitle[title] ?? [], wholeByWay) {
                var metersByDrive: [Int: Double] = [:]
                for piece in road { metersByDrive[piece.drive, default: 0] += piece.meters }
                let on = metersByDrive.filter { $0.value >= minMeters }.keys.sorted()
                guard let first = on.first, let last = on.last else { continue }
                let made = entry(
                    road, whole: road.compactMap { wholeByWay[$0.way.id] }.first.map { whole[$0] },
                    first: drives[first], last: drives[last], drives: on.count
                )
                entries.append(made)
                finds[drives[first].id, default: []].append(made)
            }
        }
        return RoadBook(
            roads: entries.sorted { ($0.firstDrivenMs, $0.drivenMeters) > ($1.firstDrivenMs, $1.drivenMeters) },
            newRoadMeters: GarageXp.earned(drives).reduce(0) { $0 + $1.xp.newRoadMiles } * 1609.344,
            finds: finds.mapValues { $0.sorted { ($0.tier.rawValue, $0.drivenMeters) > ($1.tier.rawValue, $1.drivenMeters) } },
            waiting: waiting
        )
    }

    /// Whether a drive left a road at one square and was back on it at the other right after.
    private static func isShortGap(_ cells: [Int64], _ meters: [Float], _ from: Int, _ to: Int) -> Bool {
        guard to - from >= 2, to - from < 12, meters[from + 1..<to].reduce(0, +) <= Float(maxGapMeters) else { return false }
        // Squares are listed by first visit, so the next one in the list can be far away.
        return RoadTrace.metersBetween(RoadTrace.center(cells[from]), RoadTrace.center(cells[to])) <= 2 * maxGapMeters
    }

    private struct Area: Hashable {
        let row: Int
        let column: Int
    }

    /// Splits the pieces of one road name into roads: the Main Streets of two towns are two. Pieces
    /// in the same or a touching area belong together, as do pieces of one looked-up road, and a
    /// main highway is one road however far apart it was driven.
    private static func splitByArea(_ pieces: [Piece], _ wholeByWay: [Int64: Int]) -> [[Piece]] {
        if pieces.contains(where: { $0.way.isMainHighway }) { return [pieces] }
        let areas = pieces.map { piece -> Area in
            let at = RoadTrace.center(piece.cell)
            return Area(row: Int((at.lat / areaDegrees).rounded(.down)), column: Int((at.lng / areaDegrees).rounded(.down)))
        }
        var roadsIn: [Area: Set<Int>] = [:]
        var areasOf: [Int: Set<Area>] = [:]
        for (piece, area) in zip(pieces, areas) {
            guard let road = wholeByWay[piece.way.id] else { continue }
            roadsIn[area, default: []].insert(road)
            areasOf[road, default: []].insert(area)
        }
        let all = Set(areas)
        var group: [Area: Int] = [:]
        var groups = 0
        for area in areas where group[area] == nil {
            var edge = [area]
            while let next = edge.popLast() {
                guard group[next] == nil else { continue }
                group[next] = groups
                for row in next.row - 1...next.row + 1 {
                    for column in next.column - 1...next.column + 1 where all.contains(Area(row: row, column: column)) {
                        edge.append(Area(row: row, column: column))
                    }
                }
                for road in roadsIn[next] ?? [] { edge += areasOf[road] ?? [] }
            }
            groups += 1
        }
        var out = [[Piece]](repeating: [], count: groups)
        for (piece, area) in zip(pieces, areas) { out[group[area] ?? 0].append(piece) }
        return out
    }

    private static func distinct(_ ways: [BookWay]) -> [BookWay] {
        var seen: Set<Int64> = []
        return ways.filter { seen.insert($0.id).inserted }
    }

    private static func entry(_ road: [Piece], whole: WholeRoad?, first: GarageDrive, last: GarageDrive, drives: Int) -> RoadEntry {
        let ways = distinct(road.map { $0.way })
        let cells = Set(road.map { $0.cell })
        // The looked-up road, plus any driven piece it doesn't have.
        let known = distinct((whole?.ways ?? []) + ways)
        var drivenMeters = 0.0, total = 0.0
        var driven: [[GeoPoint]] = [], other: [[GeoPoint]] = []
        for way in known {
            // Driving one side of a divided road counts for both.
            let isDivided = isHalfOfDivided(way, known)
            let share = isDivided ? 0.5 : 1
            for part in split(way.points, cells, reach: isDivided ? dividedMeters : gpsDriftMeters) {
                total += part.meters * share
                if part.isDriven { drivenMeters += part.meters * share }
                if part.isDriven { driven.append(part.line) } else { other.append(part.line) }
            }
        }
        let shape = chains(ways)
        let meters = shape.reduce(0) { $0 + length($1) }
        let twist = degreesPerKm(shape)
        let tier = RoadTier.of(degreesPerKm: twist, meters: meters)
        let top = RoadTier(rawValue: tier.rawValue + 1)?.fromDegreesPerKm ?? tier.fromDegreesPerKm * 2
        let within = min(1, max(0, (twist - tier.fromDegreesPerKm) / (top - tier.fromDegreesPerKm)))
        // On a divided road only the longest line counts, because both sides have every corner.
        let hasTwoSides = known.contains { isHalfOfDivided($0, known) }
        let lines = chains(known)
        let counted = hasTwoSides ? lines.max { length($0) < length($1) }.map { [$0] } ?? [] : lines
        let corners = counted.flatMap { StageCorners.find($0) }
        return RoadEntry(
            id: ways[0].id, title: ways[0].title ?? "", tier: tier,
            twistiness: (Double(tier.rawValue) + within) / Double(RoadTier.allCases.count),
            corners: corners.count, hairpins: corners.filter { $0.note.grade == .hairpin }.count,
            drivenMeters: drivenMeters, totalMeters: whole.map { $0.goesOn } == false ? total : nil,
            canLookUpWhole: whole == nil && !ways.contains { $0.isMainHighway },
            firstDrivenMs: first.finishedAtMs, lastDrivenMs: last.finishedAtMs, firstVehicleId: first.vehicleId, drives: drives,
            driven: driven, notDriven: whole == nil ? [] : other, ways: ways
        )
    }

    /// Degrees of real corners per kilometer. Gentle bends and small wiggles don't count.
    static func degreesPerKm(_ lines: [[GeoPoint]]) -> Double {
        let meters = lines.reduce(0) { $0 + length($1) }
        guard meters >= 1 else { return 0 }
        return lines.reduce(0) { $0 + StageCorners.find($1).reduce(0) { $0 + abs($1.totalAngle) } } / (meters / 1000)
    }

    static func length(_ line: [GeoPoint]) -> Double {
        zip(line, line.dropFirst()).reduce(0) { $0 + RoadTrace.metersBetween($1.0, $1.1) }
    }

    /// Joins pieces end to end, so a corner that a bridge or a new speed limit cuts in two is still
    /// one corner. It stops where more than one piece could come next.
    static func chains(_ ways: [BookWay]) -> [[GeoPoint]] {
        var atNode: [Int64: [BookWay]] = [:]
        for way in ways {
            atNode[way.firstNode, default: []].append(way)
            if way.lastNode != way.firstNode { atNode[way.lastNode, default: []].append(way) }
        }
        var used: Set<Int64> = []
        func extend(_ line: inout [GeoPoint], from start: Int64) {
            var node = start
            while let here = atNode[node], here.count == 2, let next = here.first(where: { !used.contains($0.id) }) {
                used.insert(next.id)
                let isForward = next.firstNode == node
                line += (isForward ? next.points : next.points.reversed()).dropFirst()
                node = isForward ? next.lastNode : next.firstNode
            }
        }
        var out: [[GeoPoint]] = []
        for way in ways where used.insert(way.id).inserted {
            var line = way.points
            extend(&line, from: way.lastNode)
            line.reverse()
            extend(&line, from: way.firstNode)
            line.reverse()
            out.append(line)
        }
        return out
    }

    /// Cuts a line where the driven part starts and stops.
    private static func split(_ line: [GeoPoint], _ cells: Set<Int64>, reach: Double) -> [(isDriven: Bool, meters: Double, line: [GeoPoint])] {
        var out: [(isDriven: Bool, meters: Double, line: [GeoPoint])] = []
        var segment = 0
        RoadTrace.walk(line, maxGap: .infinity) { i, at, meters in
            let isDriven = RoadTrace.isWithin(at, cells, reach: reach)
            // The line's own corners, so it keeps its shape between the steps.
            if i != segment, !out.isEmpty { out[out.count - 1].line.append(line[i - 1]) }
            segment = i
            if out.last?.isDriven != isDriven {
                if !out.isEmpty { out[out.count - 1].line.append(at) }
                out.append((isDriven, 0, [out.isEmpty ? line[0] : at]))
            }
            out[out.count - 1].meters += meters
        }
        if !out.isEmpty, let end = line.last { out[out.count - 1].line.append(end) }
        return out
    }

    /// One side of a road drawn as two one-way lines, so its length doesn't count twice.
    private static func isHalfOfDivided(_ way: BookWay, _ road: [BookWay]) -> Bool {
        guard way.isOneway, way.lats.count >= 2 else { return false }
        let points = way.points, m = points.count / 2
        let (a, b) = (points[m - 1], points[m])
        let own = Geo.bearing(a.lat, a.lng, b.lat, b.lng)
        let lat = (a.lat + b.lat) / 2, lng = (a.lng + b.lng) / 2
        return road.contains { other in
            guard other.isOneway, other.id != way.id, other.lats.count >= 2 else { return false }
            let line = other.points
            var best = (meters: Double.infinity, bearing: 0.0)
            for (p, q) in zip(line, line.dropFirst()) {
                let meters = Geo.project(lat, lng, onto: p, q).meters
                if meters < best.meters { best = (meters, Geo.bearing(p.lat, p.lng, q.lat, q.lng)) }
            }
            return best.meters < dividedMeters && abs(LiveMotionSmoother.shortestDelta(from: own, to: best.bearing)) > 120
        }
    }
}

/// Finds a road from end to end, starting from the part that was driven.
public struct WholeRoadLookup {
    /// How far past the driven part to look, in degrees of latitude: about 15 miles.
    private static let margin = 0.22
    private static let maxGapMeters = 80.0

    private let driven: [BookWay]
    private let south: Double, west: Double, north: Double, east: Double

    public init?(_ road: RoadEntry) {
        driven = road.ways
        let lats = driven.flatMap { $0.lats }, lngs = driven.flatMap { $0.lngs }
        guard let low = lats.min(), let high = lats.max(), let left = lngs.min(), let right = lngs.max() else { return nil }
        let sideways = WholeRoadLookup.margin / max(0.2, cos((low + high) / 2 * .pi / 180))
        south = low - WholeRoadLookup.margin
        north = high + WholeRoadLookup.margin
        west = left - sideways
        east = right + sideways
    }

    /// The Overpass question for every road piece in the area with one of the driven pieces' names.
    public var query: String {
        func quoted(_ text: String) -> String { text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") }
        let names = Set(driven.compactMap { $0.name }).sorted().prefix(4)
        let filters = names.isEmpty
            ? driven.compactMap { $0.ref }.prefix(1).map { "[\"ref\"=\"\(quoted($0))\"]" }
            : names.map { "[\"name\"=\"\(quoted($0))\"]" }
        let box = [south, west, north, east].map { UnitFormatter.format("%.5f", $0) }.joined(separator: ",")
        return "[out:json][timeout:25];(" + filters.map { "way[\"highway\"]\($0)(\(box));" }.joined() + ");out body geom qt;"
    }

    /// The found pieces that connect to the driven ones, so a namesake across town stays out.
    public func connected(_ found: [RoadWay]) -> WholeRoad? {
        let ids = Set(driven.map { $0.id }), titles = Set(driven.compactMap { $0.titleKey })
        var left = found.filter { BookWay($0).titleKey.map(titles.contains) ?? false }
        var road: [RoadWay] = []
        var edge = left.filter { ids.contains($0.id) }
        while !edge.isEmpty {
            road += edge
            let taken = Set(edge.map { $0.id })
            left.removeAll { taken.contains($0.id) }
            let from = edge
            edge = left.filter { way in from.contains { WholeRoadLookup.touches($0, way) } }
        }
        guard !road.isEmpty else { return nil }
        let goesOn = road.contains { way in
            way.points.contains { $0.lat < south || $0.lat > north || $0.lng < west || $0.lng > east }
        }
        return WholeRoad(ways: road.map(BookWay.init), goesOn: goesOn)
    }

    /// Roads often change name for a few meters at a junction, so nearly touching is enough.
    private static func touches(_ a: RoadWay, _ b: RoadWay) -> Bool {
        func gap(_ from: RoadWay, _ to: RoadWay) -> Double {
            [from.points[0], from.points[from.points.count - 1]].map { RoadData.project(to, $0.lat, $0.lng).meters }.min() ?? .infinity
        }
        return gap(a, b) <= maxGapMeters || gap(b, a) <= maxGapMeters
    }
}
