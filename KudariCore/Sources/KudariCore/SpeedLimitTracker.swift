import Foundation

public struct SpeedLimitReading: Equatable {
    public enum Source {
        /// Signed on this very road piece.
        case posted
        /// Not on this piece, but on the piece the same road continues from.
        case inferred
        /// Usual for this kind of road. Never counts as speeding.
        case estimate
        case none
    }

    public var mph: Int?
    public var source: Source
    public var roadName: String?

    static let none = SpeedLimitReading(mph: nil, source: .none, roadName: nil)

    public var active: ActiveLimit? {
        mph.map { ActiveLimit(mph: Double($0), known: source == .posted || source == .inferred) }
    }
}

/// Follows the car along the roads and works out the limit of the one it is on.
///
/// Every fix is compared with the roads nearby: how far, whether the direction agrees with the
/// car's heading, and whether the road connects to the one the car was on. The car stays on its
/// road unless another is clearly better, and a road that isn't connected needs two fixes in a row,
/// so a parallel road or an overpass doesn't flip the sign.
public final class SpeedLimitTracker {
    private static let holdMs: Int64 = 20_000
    private static let switchMargin = 1.5
    /// Faster than this, "no road nearby" is GPS drift, not a parking lot.
    private static let offRoadMaxMph = 30.0

    private struct Candidate {
        let way: RoadWay
        let tile: RoadTile
        let forward: Bool
        let cost: Double
    }

    /// The road the car is on.
    private(set) var current: RoadWay?
    private var currentForward = true
    private var pending: (id: Int64, hits: Int)?
    private var lastMatchMs = Int64.min / 2
    private var shown = SpeedLimitReading.none
    private var change: (mph: Int?, hits: Int)?

    /// Limits the driver put right, by road piece. They count as posted.
    public var fixes: [Int64: Int] = [:]

    public init() {}

    /// Puts the limit of the road the car is on right, or with nil goes back to the map's. It counts
    /// for every piece of the road up to where the map says that the limit changes. Returns false when
    /// the car isn't on a road.
    public func fix(mph: Int?, tiles: [RoadTile]) -> Bool {
        guard let start = current else { return false }
        func posted(_ way: RoadWay) -> Int? { way.posted(forward: true) ?? way.posted(forward: false) }
        var seen: Set<Int64> = [start.id]
        var left = [start]
        while let piece = left.popLast() {
            fixes[piece.id] = mph
            for tile in tiles {
                for next in tile.neighbours(piece) where !seen.contains(next.id) {
                    guard RoadData.sameRoad(piece, next), next.highway == start.highway, posted(next) == posted(start) else { continue }
                    seen.insert(next.id)
                    left.append(next)
                }
            }
        }
        shown = .none
        change = nil
        return true
    }

    public var isFixed: Bool { current.map { fixes[$0.id] != nil } ?? false }

    private func posted(_ way: RoadWay, forward: Bool) -> Int? { fixes[way.id] ?? way.posted(forward: forward) }

    public func reset() {
        current = nil
        pending = nil
        shown = .none
        change = nil
    }

    public func onFix(_ fix: GeoPoint, accuracyMeters: Double, tiles: [RoadTile], nowMs: Int64) -> SpeedLimitReading {
        guard !tiles.isEmpty else {
            if nowMs - lastMatchMs > SpeedLimitTracker.holdMs { shown = .none }
            return shown
        }
        let found = candidates(fix, accuracyMeters, tiles)
        guard let best = found.min(by: { $0.cost < $1.cost }) else {
            current = nil
            pending = nil
            if nowMs - lastMatchMs > SpeedLimitTracker.holdMs || fix.speedMph <= SpeedLimitTracker.offRoadMaxMph { shown = .none }
            return shown
        }
        let chosen = choose(best, staying: current.flatMap { now in found.first { $0.way.id == now.id } })
        if chosen.way.id != pending?.id && chosen.way.id == best.way.id { pending = nil }
        let changedRoad = current?.id != chosen.way.id
        current = chosen.way
        currentForward = chosen.forward
        lastMatchMs = nowMs
        shown = steady(limit(chosen.way, forward: chosen.forward, chosen.tile), changedRoad: changedRoad)
        return shown
    }

    private func candidates(_ fix: GeoPoint, _ accuracy: Double, _ tiles: [RoadTile]) -> [Candidate] {
        let moving = fix.bearing > 0 && fix.speedMph >= 4
        let radius = min(60, max(25, accuracy * 2 + 15))
        let sigma = min(25, max(5, accuracy * 0.6))
        var out: [Candidate] = []
        for tile in tiles {
            for way in tile.ways {
                let (meters, bearing) = RoadData.project(way, fix.lat, fix.lng)
                guard meters <= radius else { continue }
                var cost = 0.5 * (meters / sigma) * (meters / sigma)
                var forward = true
                if moving {
                    let along = abs(LiveMotionSmoother.shortestDelta(from: bearing, to: fix.bearing))
                    forward = along <= 90
                    let off = forward ? along : 180 - along
                    cost += 0.5 * (off / 25) * (off / 25)
                    // Going the wrong way down a one-way road is almost never what happened.
                    if (way.oneway == 1 && !forward) || (way.oneway == -1 && forward) { cost += 6 }
                } else if current?.id == way.id {
                    forward = currentForward
                }
                // At speed it's the road beside the parking lot, not the lot.
                if way.highway == "service" && fix.speedMph > 15 { cost += 3 }
                if let now = current, now.id != way.id { cost += tile.connected(now, way) ? 0.8 : 3 }
                out.append(Candidate(way: way, tile: tile, forward: forward, cost: cost))
            }
        }
        return out
    }

    private func choose(_ best: Candidate, staying: Candidate?) -> Candidate {
        guard let staying = staying, best.way.id != staying.way.id else { return best }
        if best.cost + SpeedLimitTracker.switchMargin >= staying.cost { return staying }
        if best.tile.connected(staying.way, best.way) { return best }
        let hits = pending?.id == best.way.id ? pending!.hits + 1 : 1
        pending = (best.way.id, hits)
        return hits >= 2 ? best : staying
    }

    private func limit(_ way: RoadWay, forward: Bool, _ tile: RoadTile) -> SpeedLimitReading {
        let name = way.name ?? way.ref
        if let mph = posted(way, forward: forward) { return SpeedLimitReading(mph: mph, source: .posted, roadName: name) }
        if way.highway != "service", let mph = inherited(way, forward: forward, tile) {
            return SpeedLimitReading(mph: mph, source: .inferred, roadName: name)
        }
        return SpeedLimitReading(mph: RoadData.estimate(way.highway), source: .estimate, roadName: name)
    }

    /// The limit of the same road up to three pieces away. Two different ones means it's unclear.
    private func inherited(_ way: RoadWay, forward: Bool, _ tile: RoadTile) -> Int? {
        guard way.name != nil || way.ref != nil else { return nil }
        func base(_ highway: String) -> String { highway.replacingOccurrences(of: "_link", with: "") }
        var seen: Set<Int64> = [way.id]
        var frontier = [way]
        for _ in 0..<3 {
            var next: [RoadWay] = []
            var found: Set<Int> = []
            for piece in frontier {
                for other in tile.neighbours(piece) where seen.insert(other.id).inserted {
                    guard RoadData.sameRoad(way, other), base(other.highway) == base(way.highway) else { continue }
                    if let mph = posted(other, forward: forward) ?? posted(other, forward: !forward) {
                        found.insert(mph)
                    } else {
                        next.append(other)
                    }
                }
            }
            if !found.isEmpty { return found.count == 1 ? found.first : nil }
            frontier = next
        }
        return nil
    }

    /// A new number on the same road has to be seen twice, so one stray match can't flash a wrong
    /// limit. A new road switches right away.
    private func steady(_ raw: SpeedLimitReading, changedRoad: Bool) -> SpeedLimitReading {
        if changedRoad || shown.mph == nil || raw.mph == shown.mph {
            change = nil
            return raw
        }
        let hits = change.map { $0.mph == raw.mph ? $0.hits + 1 : 1 } ?? 1
        if hits >= 2 {
            change = nil
            return raw
        }
        change = (raw.mph, hits)
        return SpeedLimitReading(mph: shown.mph, source: shown.source, roadName: raw.roadName)
    }
}
