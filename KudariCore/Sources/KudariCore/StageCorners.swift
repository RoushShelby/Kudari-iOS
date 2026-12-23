import Foundation

/// Finds every corner of a rally stage from the shape of the road, the way a co-driver writes pace
/// notes, instead of only the junctions a route server reports.
///
/// The route is measured every 10 meters. A corner is a stretch that keeps turning the same way
/// faster than a gentle bend; its grade comes from its radius. It is called at its entry.
public enum StageCorners {
    static let step = 10.0
    /// Turning slower than this (degrees per meter, about a 230 m radius) counts as straight.
    private static let minRate = 0.25
    private static let minTotal = 20.0

    public struct Corner: Equatable {
        public let atMeters: Double
        public let note: PaceNote
        public let radiusMeters: Double
        public let totalAngle: Double
    }

    public static func find(_ points: [GeoPoint]) -> [Corner] {
        guard points.count >= 3 else { return [] }
        let samples = resample(points)
        guard samples.count >= 4 else { return [] }
        let headings = (0..<samples.count - 1).map { i in
            atan2(samples[i + 1].x - samples[i].x, samples[i + 1].y - samples[i].y) * 180 / .pi
        }
        let raw = (0..<headings.count - 1).map { LiveMotionSmoother.shortestDelta(from: headings[$0], to: headings[$0 + 1]) }
        // Lightly smoothed, to calm small wiggles in the line.
        let turn = raw.indices.map { i in
            (raw[max(0, i - 1)] + 2 * raw[i] + raw[min(raw.count - 1, i + 1)]) / 4
        }

        var corners: [Corner] = []
        var i = 0
        while i < turn.count {
            guard abs(turn[i] / step) >= minRate else {
                i += 1
                continue
            }
            let sign = turn[i] > 0 ? 1.0 : -1.0
            var end = i
            var gap = 0
            var j = i
            while j < turn.count {
                let rate = turn[j] / step * sign
                if rate >= minRate {
                    end = j
                    gap = 0
                } else if gap < 1 && rate > 0 {
                    gap += 1
                } else {
                    break
                }
                j += 1
            }
            let total = raw[i...end].reduce(0, +)
            if abs(total) >= minTotal {
                let radius = Double(end - i + 1) * step / (abs(total) * .pi / 180)
                corners.append(Corner(
                    atMeters: Double(i + 1) * step,
                    note: PaceNote(grade(radius: radius, total: abs(total)), total < 0 ? .left : .right, Int(total)),
                    radiusMeters: radius,
                    totalAngle: abs(total)
                ))
            }
            i = end + 1
        }
        return corners
    }

    static func grade(radius: Double, total: Double) -> PaceNoteGrade {
        if total >= 150 && radius < 30 { return .hairpin }
        if (70...120).contains(total) && radius < 18 { return .square }
        switch radius {
        case ..<20: return .one
        case ..<35: return .two
        case ..<60: return .three
        case ..<100: return .four
        case ..<170: return .five
        default: return .six
        }
    }

    /// Corners ready to mix with the route server's turns. One close to a turn is left out, since
    /// the turn already calls it.
    static func asManeuverNotes(_ points: [GeoPoint], routerTurnsAt: [Double], merge: Double = 40) -> [(at: RouteManeuver, note: PaceNote)] {
        find(points)
            .filter { corner in !routerTurnsAt.contains { abs($0 - corner.atMeters) <= merge } }
            .map { (at: RouteManeuver(type: "stage corner", distanceFromStartMeters: $0.atMeters), note: $0.note) }
    }

    private static func resample(_ points: [GeoPoint]) -> [(x: Double, y: Double)] {
        let origin = points[0]
        let perLng = Geo.metersPerLng(at: origin.lat)
        let flat = points.map { (x: ($0.lng - origin.lng) * perLng, y: ($0.lat - origin.lat) * Geo.metersPerLat) }
        var out = [flat[0]]
        var carry = 0.0
        for k in 0..<flat.count - 1 {
            let (a, b) = (flat[k], flat[k + 1])
            let length = hypot(b.x - a.x, b.y - a.y)
            guard length > 1e-6 else { continue }
            var position = step - carry
            while position <= length {
                let t = position / length
                out.append((a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t))
                position += step
            }
            carry = length - (position - step)
        }
        return out
    }
}
