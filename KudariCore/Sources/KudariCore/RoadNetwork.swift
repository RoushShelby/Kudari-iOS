import Foundation

/// One drivable OpenStreetMap road piece. Limits are in mph, along and against the direction the
/// piece is drawn in.
public struct RoadWay: Equatable {
    public let id: Int64
    public let highway: String
    public let name: String?
    public let ref: String?
    /// 1 one way along the drawing direction, -1 against it, 0 both ways.
    let oneway: Int
    let maxForward: Int?
    let maxBackward: Int?
    let nodes: [Int64]
    let points: [GeoPoint]

    func posted(forward: Bool) -> Int? { forward ? maxForward : maxBackward }

    public static func == (a: RoadWay, b: RoadWay) -> Bool { a.id == b.id }
}

/// The roads of one map tile.
public final class RoadTile {
    public let ways: [RoadWay]
    private var waysByNode: [Int64: [Int]] = [:]

    public init(ways: [RoadWay]) {
        self.ways = ways
        for (i, way) in ways.enumerated() {
            for node in way.nodes { waysByNode[node, default: []].append(i) }
        }
    }

    /// Roads that share a point with this one.
    func neighbours(_ way: RoadWay) -> [RoadWay] {
        var seen: Set<Int64> = [way.id]
        return way.nodes.flatMap { waysByNode[$0] ?? [] }.map { ways[$0] }.filter { seen.insert($0.id).inserted }
    }

    func connected(_ a: RoadWay, _ b: RoadWay) -> Bool { a.id == b.id || !Set(a.nodes).isDisjoint(with: b.nodes) }
}

/// OpenStreetMap road data: what to ask for, and how to read it.
public enum RoadData {
    static let drivable: [String] = [
        "motorway", "motorway_link", "trunk", "trunk_link", "primary", "primary_link", "secondary", "secondary_link",
        "tertiary", "tertiary_link", "unclassified", "residential", "living_street", "service", "road"
    ]

    /// Tile size in degrees, about 2.2 km north to south.
    static let tileDegrees = 0.02

    public struct TileKey: Hashable {
        let y: Int
        let x: Int

        public init(lat: Double, lng: Double) {
            y = Int((lat / tileDegrees).rounded(.down))
            x = Int((lng / tileDegrees).rounded(.down))
        }

        public var fileName: String { "\(y)_\(x).json" }

        /// The Overpass question for this tile's roads.
        public var query: String {
            let south = Double(y) * tileDegrees, west = Double(x) * tileDegrees
            let box = [south, west, south + tileDegrees, west + tileDegrees]
                .map { UnitFormatter.format("%.5f", $0) }.joined(separator: ",")
            return "[out:json][timeout:25];way[\"highway\"~\"^(\(drivable.joined(separator: "|")))$\"](\(box));out body geom qt;"
        }
    }

    /// The tile under a point first, then its neighbours when the point is within 300 m of an edge.
    public static func tiles(around lat: Double, _ lng: Double) -> [TileKey] {
        let dLat = 300 / Geo.metersPerLat, dLng = 300 / Geo.metersPerLng(at: lat)
        var keys: [TileKey] = []
        for a in [0, -dLat, dLat] {
            for b in [0, -dLng, dLng] {
                let key = TileKey(lat: lat + a, lng: lng + b)
                if !keys.contains(key) { keys.append(key) }
            }
        }
        return keys
    }

    // MARK: Reading

    private struct Answer: Decodable {
        let remark: String?
        let elements: [Element]
    }

    private struct Element: Decodable {
        let type: String
        let id: Int64?
        let nodes: [Int64]?
        let geometry: [Spot?]?
        let tags: [String: String]?
        struct Spot: Decodable { let lat: Double; let lon: Double }
    }

    /// The roads in an Overpass answer. Nil for an error page or a server that gave up: treating
    /// those as "no roads here" would hide limits until the tile expires.
    public static func parse(_ data: Data) -> [RoadWay]? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        if let remark = answer.remark, remark.lowercased().contains("error") { return nil }
        return answer.elements.compactMap { e in
            guard e.type == "way", let id = e.id, let tags = e.tags, let nodes = e.nodes,
                  let highway = tags["highway"], drivable.contains(highway) else { return nil }
            let spots = (e.geometry ?? []).compactMap { $0 }
            guard spots.count == nodes.count, nodes.count >= 2 else { return nil }
            return way(id: id, highway: highway, tags: tags, nodes: nodes, points: spots.map { GeoPoint(lat: $0.lat, lng: $0.lon) })
        }
    }

    private static func way(id: Int64, highway: String, tags: [String: String], nodes: [Int64], points: [GeoPoint]) -> RoadWay {
        let both = maxspeed(tags["maxspeed"])
        let oneway: Int
        switch tags["oneway"]?.lowercased() {
        case "yes", "true", "1": oneway = 1
        case "-1", "reverse": oneway = -1
        case "no": oneway = 0
        default: oneway = highway.hasPrefix("motorway") || tags["junction"] == "roundabout" ? 1 : 0
        }
        return RoadWay(
            id: id, highway: highway, name: tags["name"], ref: tags["ref"], oneway: oneway,
            maxForward: maxspeed(tags["maxspeed:forward"]) ?? both,
            maxBackward: maxspeed(tags["maxspeed:backward"]) ?? both,
            nodes: nodes, points: points
        )
    }

    /// A `maxspeed` tag in mph. A bare number is km/h, rounded to the nearest 5 mph. Values that
    /// aren't a plain number ("signals", "none") give nil.
    static func maxspeed(_ raw: String?) -> Int? {
        guard let first = raw?.lowercased().split(whereSeparator: { $0 == ";" || $0 == "|" }).first else { return nil }
        var text = first.trimmingCharacters(in: .whitespaces)
        var isMph = false
        if text.hasSuffix("mph") {
            isMph = true
            text = String(text.dropLast(3))
        } else if text.hasSuffix("km/h") {
            text = String(text.dropLast(4))
        }
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)), (1...999).contains(value) else { return nil }
        let mph = isMph ? value : Int((Double(value) / 1.609344 / 5).rounded()) * 5
        return (5...90).contains(mph) ? mph : nil
    }

    /// The usual US limit for a kind of road. Always shown as an estimate, never as speeding.
    static func estimate(_ highway: String) -> Int {
        switch highway {
        case "motorway": return 70
        case "trunk": return 60
        case "primary": return 50
        case "secondary", "motorway_link": return 45
        case "tertiary", "trunk_link", "primary_link": return 40
        case "secondary_link", "tertiary_link", "unclassified", "road": return 35
        case "living_street", "service": return 15
        default: return 30
        }
    }

    static func sameRoad(_ a: RoadWay, _ b: RoadWay) -> Bool {
        if a.id == b.id { return true }
        if let x = a.name.map(normalize), !x.isEmpty, x == b.name.map(normalize) { return true }
        if let x = a.ref.map(normalize), !x.isEmpty, x == b.ref.map(normalize) { return true }
        return false
    }

    private static let shortWords = [
        "street": "st", "road": "rd", "avenue": "ave", "boulevard": "blvd", "drive": "dr", "lane": "ln",
        "parkway": "pkwy", "highway": "hwy", "north": "n", "south": "s", "east": "e", "west": "w",
        "court": "ct", "circle": "cir", "trail": "trl", "loop": "lp"
    ]

    /// "Main Street" and "Main St" are the same road.
    static func normalize(_ name: String) -> String {
        name.lowercased().split { !$0.isLetter && !$0.isNumber }
            .map { shortWords[String($0)] ?? String($0) }.joined(separator: " ")
    }

    /// The nearest point of a road: distance, and the road's direction there.
    static func project(_ way: RoadWay, _ lat: Double, _ lng: Double) -> (meters: Double, bearing: Double) {
        var best = (meters: Double.infinity, bearing: 0.0)
        for i in 0..<way.points.count - 1 {
            let (a, b) = (way.points[i], way.points[i + 1])
            let meters = Geo.project(lat, lng, onto: a, b).meters
            if meters < best.meters {
                let east = (b.lng - a.lng) * Geo.metersPerLng(at: lat), north = (b.lat - a.lat) * Geo.metersPerLat
                best = (meters, atan2(east, north) * 180 / .pi)
            }
        }
        return best
    }
}
