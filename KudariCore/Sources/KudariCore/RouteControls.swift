import Foundation

/// What makes traffic stop at a junction, as mapped in OpenStreetMap.
public enum RoadControlType: String, CaseIterable {
    case trafficLight, stopSign

    var spoken: String { self == .trafficLight ? "at the light" : "at the stop sign" }

    /// How far before a turn its light or stop sign can stand, in meters.
    var reachBefore: Double { self == .trafficLight ? 60 : 35 }
    var reachAfter: Double { self == .trafficLight ? 12 : 5 }
}

/// A traffic light or stop sign that the car meets on a route.
public struct RouteControl: Equatable {
    public let type: RoadControlType
    public let lat: Double
    public let lng: Double
    public let alongMeters: Double
}

/// Finds the lights and stop signs on a route, and the ones its turns are made at.
public enum RouteControls {
    struct Node: Equatable {
        let id: Int64
        let type: RoadControlType
        let lat: Double
        let lng: Double
        /// Directions of travel that the sign is for, in degrees from north. Nil when it is for any.
        let headings: [Double]?
    }

    /// Nodes sit right on the road's line. Anything further off belongs to a crossing street.
    private static let onRouteMeters = 5.0
    /// Lights closer together than this are one junction: each side of a divided road has its own.
    private static let sameJunctionMeters = 60.0
    /// A stop sign this close to only one end of its road is for drivers heading to that end.
    private static let nearRoadEndMeters = 40.0
    private static let longestLookup = 60_000.0

    /// The question for OpenStreetMap's Overpass servers: the lights and signs on the first 60 km, and
    /// the roads that the stop signs stand on.
    public static func query(_ route: [GeoPoint]) -> String? {
        let line = simplify(route)
        guard line.count >= 2 else { return nil }
        let spots = line.map { UnitFormatter.format("%.5f,", $0.lat) + UnitFormatter.format("%.5f", $0.lng) }.joined(separator: ",")
        return "[out:json][timeout:20];node(around:14,\(spots))[\"highway\"~\"^(traffic_signals|stop)$\"]->.c;.c out body;"
            + "node.c[\"highway\"=\"stop\"];way(bn)[\"highway\"];out body geom;"
    }

    // MARK: Reading the answer

    private struct Answer: Decodable {
        let elements: [Element]
        let remark: String?
        struct Element: Decodable {
            let type: String
            let id: Int64?
            let lat, lon: Double?
            let tags: [String: String]?
            let nodes: [Int64]?
            let geometry: [Spot?]?
        }
        struct Spot: Decodable { let lat, lon: Double }
    }

    /// The lights and signs of an answer that are on the route, in driving order. Nil when it isn't an answer.
    public static func parse(_ data: Data, along route: [GeoPoint]) -> [RouteControl]? {
        nodes(data).map { self.along(route, $0) }
    }

    static func nodes(_ data: Data) -> [Node]? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        if let remark = answer.remark, remark.lowercased().contains("error") { return nil }
        let roads = answer.elements.filter { $0.type == "way" }
        return answer.elements.compactMap { e in
            guard e.type == "node", let id = e.id, let lat = e.lat, let lng = e.lon, let tags = e.tags else { return nil }
            switch tags["highway"] {
            case "traffic_signals":
                // These don't stand at a junction where drivers turn.
                if ["ramp_meter", "blinker", "emergency"].contains(tags["traffic_signals"] ?? "") { return nil }
                return Node(id: id, type: .trafficLight, lat: lat, lng: lng, headings: nil)
            case "stop":
                return Node(id: id, type: .stopSign, lat: lat, lng: lng, headings: stopHeadings(id, tags["direction"], roads))
            default: return nil
            }
        }
    }

    private static func stopHeadings(_ id: Int64, _ direction: String?, _ roads: [Answer.Element]) -> [Double]? {
        var out: [Double]?
        for road in roads {
            guard let nodes = road.nodes, let at = nodes.firstIndex(of: id) else { continue }
            let points = (road.geometry ?? []).compactMap { $0 }.map { GeoPoint(lat: $0.lat, lng: $0.lon) }
            // On the joint of two roads, their drawing directions may disagree, so it's left open.
            guard points.count == nodes.count, out == nil, at > 0, at < nodes.count - 1 else { return nil }
            let forward = bearing(points[at - 1], points[at]), backward = bearing(points[at + 1], points[at])
            switch direction {
            case "forward": out = [forward]
            case "backward": out = [backward]
            case "both": return nil
            default:
                let toStart = length(points[...at]), toEnd = length(points[at...])
                if toEnd <= nearRoadEndMeters, toStart > nearRoadEndMeters {
                    out = [forward]
                } else if toStart <= nearRoadEndMeters, toEnd > nearRoadEndMeters {
                    out = [backward]
                } else {
                    return nil
                }
            }
        }
        return out
    }

    static func along(_ route: [GeoPoint], _ nodes: [Node]) -> [RouteControl] {
        guard route.count >= 2 else { return [] }
        var sums = [0.0]
        for i in 1..<route.count { sums.append(sums[i - 1] + meters(route[i - 1], route[i])) }
        return nodes.compactMap { node -> RouteControl? in
            var best = (meters: Double.infinity, along: 0.0, segment: 0)
            for i in 0..<route.count - 1 {
                let spot = Geo.project(node.lat, node.lng, onto: route[i], route[i + 1])
                if spot.meters < best.meters { best = (spot.meters, sums[i] + spot.t * (sums[i + 1] - sums[i]), i) }
            }
            guard best.meters <= onRouteMeters else { return nil }
            if let headings = node.headings {
                let heading = bearing(route[best.segment], route[best.segment + 1])
                guard headings.contains(where: { abs(LiveMotionSmoother.shortestDelta(from: $0, to: heading)) <= 60 }) else { return nil }
            }
            return RouteControl(type: node.type, lat: node.lat, lng: node.lng, alongMeters: best.along)
        }.sorted { $0.alongMeters < $1.alongMeters }
    }

    // MARK: Turns

    /// One for each junction: several lights of the same crossing count once.
    public static func perJunction(_ controls: [RouteControl]) -> [RouteControl] {
        controls.reduce(into: []) { out, control in
            if let last = out.last(where: { $0.type == control.type }), control.alongMeters - last.alongMeters <= sameJunctionMeters { return }
            out.append(control)
        }
    }

    /// The light or stop sign that a turn is made at.
    static func atTurn(_ controls: [RouteControl], _ turn: Double) -> RoadControlType? {
        RoadControlType.allCases.first { type in
            controls.contains { $0.type == type && (turn - type.reachBefore...turn + type.reachAfter).contains($0.alongMeters) }
        }
    }

    // MARK: Shape

    /// The route without the points that hardly change its shape, short enough to send.
    static func simplify(_ route: [GeoPoint], tolerance: Double = 6, most: Int = 600) -> [GeoPoint] {
        guard route.count >= 2 else { return route }
        var end = 0, total = 0.0
        while end < route.count - 1, end == 0 || total <= longestLookup {
            total += meters(route[end], route[end + 1])
            end += 1
        }
        var keep: Set<Int> = [0, end]
        var left = [(0, end)]
        while let (from, to) = left.popLast() {
            guard to - from > 1 else { continue }
            let far = (from + 1..<to).map { ($0, Geo.project(route[$0].lat, route[$0].lng, onto: route[from], route[to]).meters) }.max { $0.1 < $1.1 }
            guard let worst = far, worst.1 > tolerance else { continue }
            keep.insert(worst.0)
            left += [(from, worst.0), (worst.0, to)]
        }
        return keep.sorted().prefix(most).map { route[$0] }
    }

    private static func meters(_ a: GeoPoint, _ b: GeoPoint) -> Double { Geo.haversineMeters(a.lat, a.lng, b.lat, b.lng) }
    private static func length(_ points: ArraySlice<GeoPoint>) -> Double { zip(points, points.dropFirst()).map(meters).reduce(0, +) }

    private static func bearing(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        atan2((b.lng - a.lng) * Geo.metersPerLng(at: a.lat), (b.lat - a.lat) * Geo.metersPerLat) * 180 / .pi
    }
}
