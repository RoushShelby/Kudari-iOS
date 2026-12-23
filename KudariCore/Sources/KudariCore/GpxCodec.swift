import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// GPX 1.1: drives and stages out, tracks and routes in.
public enum GpxCodec {
    public struct Parsed: Equatable {
        public let name: String?
        public let points: [Stage.Spot]
    }

    public static func gpx(for trip: Trip) -> String {
        let points = trip.routePoints
        let stepMs = points.count > 1 ? Double(trip.durationSeconds) * 1000 / Double(points.count - 1) : 0
        let clock = ISO8601DateFormatter()
        func time(_ ms: Double) -> String { "<time>\(clock.string(from: Date(timeIntervalSince1970: ms / 1000)))</time>" }
        let start = Double(trip.createdAtMs)
        let track = points.enumerated().map { i, p in
            UnitFormatter.format("      <trkpt lat=\"%.6f\" lon=\"%.6f\">", p.lat, p.lng)
                + time(start + Double(i) * stepMs)
                + UnitFormatter.format("<extensions><speed>%.2f</speed></extensions></trkpt>\n", p.speed * 0.44704)
        }.joined()
        return header
            + "  <metadata><name>\(escape(trip.title))</name>\(time(start))</metadata>\n"
            + "  <trk>\n    <name>\(escape(trip.title))</name>\n    <trkseg>\n\(track)    </trkseg>\n  </trk>\n</gpx>\n"
    }

    public static func gpx(for stage: Stage) -> String {
        let spots = [stage.start] + stage.via + [stage.finish]
        let route = spots.enumerated().map { i, p in
            UnitFormatter.format("    <rtept lat=\"%.6f\" lon=\"%.6f\">", p.lat, p.lng)
                + "<name>\(i == 0 ? "Start" : i == spots.count - 1 ? "Finish" : "Via \(i)")</name></rtept>\n"
        }.joined()
        return header
            + "  <metadata><name>\(escape(stage.name))</name></metadata>\n"
            + "  <rte>\n    <name>\(escape(stage.name))</name>\n\(route)  </rte>\n</gpx>\n"
    }

    /// Reads track points, else route points, else waypoints. Returns nil with fewer than two.
    public static func parse(_ data: Data) -> Parsed? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        // A file that breaks off halfway still gives the points before the break.
        _ = parser.parse()
        for points in [reader.track, reader.route, reader.waypoints] where points.count >= 2 {
            return Parsed(name: reader.name, points: points)
        }
        return nil
    }

    /// First point is the start, last the finish, and a few in between keep the route on its roads.
    public static func stage(from parsed: Parsed, fallbackName: String, maxVia: Int = 8) -> Stage {
        let inner = Array(parsed.points.dropFirst().dropLast())
        let count = min(maxVia, inner.count)
        let via = count == 0 ? [] : (1...count).map { inner[min(inner.count - 1, $0 * inner.count / (count + 1))] }
        return Stage(name: parsed.name ?? fallbackName, start: parsed.points[0], finish: parsed.points[parsed.points.count - 1], via: via)
    }

    private static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        + "<gpx version=\"1.1\" creator=\"Kudari\" xmlns=\"http://www.topografix.com/GPX/1/1\">\n"

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var name: String?
        var track: [Stage.Spot] = []
        var route: [Stage.Spot] = []
        var waypoints: [Stage.Spot] = []
        private var text: String?

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if element == "name" && name == nil { text = "" }
            guard ["trkpt", "rtept", "wpt"].contains(element),
                  let lat = attributes["lat"].flatMap(Double.init), let lng = attributes["lon"].flatMap(Double.init),
                  (-90...90).contains(lat), (-180...180).contains(lng) else { return }
            let spot = Stage.Spot(lat: lat, lng: lng)
            switch element {
            case "trkpt": track.append(spot)
            case "rtept": route.append(spot)
            default: waypoints.append(spot)
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text?.append(string) }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { text?.append(String(decoding: block, as: UTF8.self)) }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            guard element == "name", let found = text else { return }
            text = nil
            let clean = Trip.plainText(found, max: 60)
            if !clean.isEmpty { name = clean }
        }
    }
}
