import Foundation

public struct Route: Equatable {
    public var points: [GeoPoint]
    public var distanceMeters: Double
    public var durationSeconds: Double
    public var maneuvers: [RouteManeuver]
    public var usesTolls: Bool

    public init(points: [GeoPoint], distanceMeters: Double, durationSeconds: Double, maneuvers: [RouteManeuver], usesTolls: Bool = false) {
        self.points = points
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.maneuvers = maneuvers
        self.usesTolls = usesTolls
    }

    /// The road most of the route's length is on, to tell two choices apart ("via I 35").
    public var mainRoad: String? {
        var lengths: [String: Double] = [:]
        for (i, m) in maneuvers.enumerated() {
            guard let road = m.roadName else { continue }
            let end = i + 1 < maneuvers.count ? maneuvers[i + 1].distanceFromStartMeters : distanceMeters
            lengths[road, default: 0] += max(0, end - m.distanceFromStartMeters)
        }
        return lengths.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
}

/// Requests for, and answers from, the two free route servers: OSRM first, Valhalla as the backup
/// and as the first choice for avoiding tolls (the public OSRM server can't).
public enum Routing {
    private static func number(_ value: Double, _ digits: Int = 6) -> String { UnitFormatter.format("%.\(digits)f", value) }

    public static func osrmURL(_ stops: [Stage.Spot]) -> URL {
        let coordinates = stops.map { "\(number($0.lng)),\(number($0.lat))" }.joined(separator: ";")
        // OSRM only offers other routes for a plain A to B.
        return URL(string: "https://router.project-osrm.org/route/v1/driving/\(coordinates)"
            + "?overview=full&geometries=geojson&alternatives=\(stops.count == 2)&steps=true")!
    }

    public static let valhallaURL = URL(string: "https://valhalla1.openstreetmap.de/route")!

    public static func valhallaBody(_ stops: [Stage.Spot], avoidTolls: Bool) -> Data {
        var body: [String: Any] = [
            "locations": stops.map { ["lat": $0.lat, "lon": $0.lng, "type": "break"] as [String: Any] },
            "costing": "auto",
            "format": "osrm",
            "shape_format": "geojson",
            "directions_options": ["language": "en-US"]
        ]
        if avoidTolls { body["costing_options"] = ["auto": ["use_tolls": 0]] }
        if stops.count == 2 { body["alternates"] = 2 }
        return (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
    }

    // MARK: Answers

    private struct Answer: Decodable {
        let code: String
        let routes: [RawRoute]?
    }

    private struct RawRoute: Decodable {
        let distance: Double
        let duration: Double
        let geometry: Geometry
        let legs: [Leg]
    }

    /// GeoJSON, or an encoded line when Valhalla ignores the requested format.
    private enum Geometry: Decodable {
        case points([[Double]])
        case encoded(String)

        private struct Line: Decodable { let coordinates: [[Double]] }

        init(from decoder: Decoder) throws {
            if let line = try? Line(from: decoder) {
                self = .points(line.coordinates)
            } else {
                self = .encoded(try decoder.singleValueContainer().decode(String.self))
            }
        }
    }

    private struct Leg: Decodable { let steps: [Step] }

    private struct Step: Decodable {
        let distance: Double
        let name: String?
        let ref: String?
        let exits: String?
        let destinations: String?
        let maneuver: Maneuver
        let intersections: [Intersection]?
    }

    private struct Intersection: Decodable { let classes: [String]? }

    private struct Maneuver: Decodable {
        let location: [Double]
        let type: String
        let modifier: String?
        let bearing_before: Double?
        let bearing_after: Double?
        let exit: Int?
    }

    /// The routes in an answer, fastest first. Nil when the server gave no usable one.
    public static func parse(_ data: Data) -> [Route]? {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), answer.code == "Ok" else { return nil }
        let routes = (answer.routes ?? []).map { raw in
            Route(
                points: points(raw.geometry),
                distanceMeters: raw.distance,
                durationSeconds: raw.duration,
                maneuvers: maneuvers(raw.legs),
                usesTolls: raw.legs.contains { $0.steps.contains { $0.intersections?.contains { $0.classes?.contains("toll") ?? false } ?? false } }
            )
        }.filter { $0.points.count >= 2 }
        return routes.isEmpty ? nil : routes.sorted { $0.durationSeconds < $1.durationSeconds }
    }

    private static func points(_ geometry: Geometry) -> [GeoPoint] {
        switch geometry {
        case .points(let list): return list.filter { $0.count >= 2 }.map { GeoPoint(lat: $0[1], lng: $0[0]) }
        case .encoded(let text): return decodePolyline6(text)
        }
    }

    private static func maneuvers(_ legs: [Leg]) -> [RouteManeuver] {
        func text(_ s: String?) -> String? { s.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
        var out: [RouteManeuver] = []
        var along = 0.0
        for (l, leg) in legs.enumerated() {
            for step in leg.steps {
                let m = step.maneuver
                // A stop's "depart" repeats the arrival before it.
                if m.location.count >= 2 && !(m.type == "depart" && !out.isEmpty) {
                    let name = text(step.name), ref = text(step.ref)
                    var road = name ?? ref
                    if let name = name, let ref = ref, !name.contains(ref) { road = "\(name) (\(ref))" }
                    out.append(RouteManeuver(
                        lat: m.location[1], lng: m.location[0], type: m.type, modifier: text(m.modifier),
                        bearingBefore: Int(m.bearing_before ?? 0), bearingAfter: Int(m.bearing_after ?? 0),
                        roadName: road, distanceFromStartMeters: along, roundaboutExit: m.exit,
                        isWaypoint: m.type == "arrive" && l < legs.count - 1,
                        exitNumber: text(step.exits)?.components(separatedBy: ";")[0].trimmingCharacters(in: .whitespaces),
                        destinations: text(step.destinations)?.replacingOccurrences(of: ";", with: ", ")
                    ))
                }
                along += step.distance
            }
        }
        return out
    }

    static func decodePolyline6(_ encoded: String) -> [GeoPoint] {
        var points: [GeoPoint] = []
        var values = encoded.utf8.makeIterator()
        var lat = 0, lng = 0
        func next() -> Int? {
            var result = 0, shift = 0
            while let byte = values.next() {
                let bits = Int(byte) - 63
                guard bits >= 0, shift < 60 else { return nil }
                result |= (bits & 0x1F) << shift
                shift += 5
                if bits < 0x20 { return result & 1 == 1 ? ~(result >> 1) : result >> 1 }
            }
            return nil
        }
        while let dLat = next(), let dLng = next() {
            lat += dLat
            lng += dLng
            points.append(GeoPoint(lat: Double(lat) / 1e6, lng: Double(lng) / 1e6))
        }
        return points
    }
}

/// Follows the driver along a route and decides when they have left it.
public final class RouteFollower {
    private static let rerouteGapMs: Int64 = 12_000

    public let route: Route
    public let tracker: RouteProgressTracker
    public private(set) var alongMeters: Double?
    public private(set) var guidance: Guidance?
    public private(set) var isOffRoute = false
    public private(set) var hasArrived = false
    private var offTicks = 0
    private var lastRerouteMs: Int64

    /// `reroutedAtMs` is when this route was fetched, so a new one isn't asked for right away.
    public init(route: Route, stageCorners: Bool = false, reroutedAtMs: Int64 = 0) {
        self.route = route
        tracker = RouteProgressTracker(points: route.points, maneuvers: route.maneuvers, stageCorners: stageCorners)
        lastRerouteMs = reroutedAtMs
    }

    /// Returns true when it is time to ask for a new route from here.
    public func onFix(_ fix: GeoPoint, accuracyMeters: Double) -> Bool {
        guard let match = tracker.match(lat: fix.lat, lng: fix.lng) else { return false }
        if match.offsetMeters > max(45, accuracyMeters * 1.5 + 15) && fix.speedMph >= 4 {
            offTicks += 1
        } else if match.offsetMeters < 25 {
            offTicks = 0
        }
        isOffRoute = offTicks >= 3
        if !isOffRoute { alongMeters = match.alongMeters }
        guidance = tracker.guidance(at: alongMeters ?? match.alongMeters, offRoute: isOffRoute)
        if !isOffRoute && tracker.totalMeters - match.alongMeters < 35 { hasArrived = true }
        guard isOffRoute, !hasArrived, fix.timestampMs - lastRerouteMs >= RouteFollower.rerouteGapMs else { return false }
        lastRerouteMs = fix.timestampMs
        return true
    }

    public var remainingMeters: Double { max(0, tracker.totalMeters - (alongMeters ?? 0)) }

    public var remainingSeconds: Double {
        TripInfo.remainingSeconds(routeSeconds: route.durationSeconds, routeMeters: tracker.totalMeters, remainingMeters: remainingMeters)
    }
}
