import Foundation

/// One point of a stage run: position and milliseconds since the start line.
public struct TracePoint: Codable, Equatable {
    public var lat: Double
    public var lng: Double
    public var tMs: Int64

    public init(lat: Double, lng: Double, tMs: Int64) {
        self.lat = lat
        self.lng = lng
        self.tMs = tMs
    }

    /// Where a run was at a moment, between the two points around it.
    public static func at(_ points: [TracePoint], _ tMs: Int64) -> TracePoint? {
        guard let first = points.first, let last = points.last else { return nil }
        if tMs <= first.tMs { return first }
        if tMs >= last.tMs { return last }
        var low = 0
        var high = points.count - 1
        while high - low > 1 {
            let mid = (low + high) / 2
            if points[mid].tMs <= tMs { low = mid } else { high = mid }
        }
        let (a, b) = (points[low], points[high])
        let t = b.tMs > a.tMs ? Double(tMs - a.tMs) / Double(b.tMs - a.tMs) : 0
        return TracePoint(lat: a.lat + (b.lat - a.lat) * t, lng: a.lng + (b.lng - a.lng) * t, tMs: tMs)
    }

    /// How far the latest run is behind the best (positive) at a moment of the replay.
    public static func gap(best: [TracePoint], latest: [TracePoint], at tMs: Int64) -> Int64? {
        guard best.count >= 2, latest.count >= 2, let here = at(latest, tMs) else { return nil }
        func distance(_ p: TracePoint) -> Double { Geo.haversineMeters(p.lat, p.lng, here.lat, here.lng) }
        return best.min { distance($0) < distance($1) }.map { tMs - $0.tMs }
    }
}

/// A saved rally stage: start line, finish line and, for one imported from GPX, points along the
/// way so the route keeps to the same roads. Keeps the best run for the live comparison.
public struct Stage: Codable, Equatable {
    public struct Spot: Codable, Equatable {
        public var lat: Double
        public var lng: Double

        public init(lat: Double, lng: Double) {
            self.lat = lat
            self.lng = lng
        }

        public func meters(to lat: Double, _ lng: Double) -> Double { Geo.haversineMeters(self.lat, self.lng, lat, lng) }
    }

    static let maxTrace = 400

    public var id = UUID().uuidString
    public var name: String
    public var start: Spot
    public var finish: Spot
    public var via: [Spot] = []
    public var bestMs: Int64?
    /// Milliseconds at every 50 meters of the best run.
    public var bestSplitsMs: [Int64] = []
    public var runs = 0
    public var lastMs: Int64?
    public var bestTrace: [TracePoint] = []
    public var lastTrace: [TracePoint] = []

    public init(name: String, start: Spot, finish: Spot, via: [Spot] = []) {
        self.name = name
        self.start = start
        self.finish = finish
        self.via = via
    }

    /// Keeps a finished run. Returns true when it is a new best.
    @discardableResult
    public mutating func record(_ run: StageTimer.Run) -> Bool {
        let trace = Trip.thin(run.trace, max: Stage.maxTrace)
        runs += 1
        lastMs = run.timeMs
        lastTrace = trace
        if let best = bestMs, run.timeMs >= best { return false }
        bestMs = run.timeMs
        bestSplitsMs = run.splitsMs
        bestTrace = trace
        return true
    }
}

/// Compares a run with the best one by distance driven. Negative means ahead.
final class GhostRun {
    static let splitMeters = 50.0

    private let best: [Int64]
    private(set) var splits: [Int64] = []
    private var meters = 0.0

    init(_ best: [Int64]) { self.best = best }

    func onProgress(meters moved: Double, elapsedMs: Int64) -> Int64? {
        meters += max(0, moved)
        while meters >= Double(splits.count + 1) * GhostRun.splitMeters { splits.append(elapsedMs) }
        let position = meters / GhostRun.splitMeters
        let i = Int(position)
        guard i < best.count else { return nil }
        let before = i == 0 ? 0 : best[i - 1]
        return elapsedMs - (before + Int64(Double(best[i] - before) * (position - Double(i))))
    }
}

/// Times a stage: starts at the start line, ends at the finish line. A run over the posted limit
/// finishes without a time, unless the driver chose otherwise.
public final class StageTimer {
    public static let lineMeters = 30.0
    /// This much over a posted limit, for this long in all, spoils a run.
    private static let overMph = 3.0
    private static let overAllowedMs: Int64 = 10_000
    /// A finish line close to the start doesn't end the run right away.
    private static let minRunMs: Int64 = 5_000

    public struct Run: Equatable {
        public let timeMs: Int64
        public let splitsMs: [Int64]
        public let trace: [TracePoint]
        public let overLimit: Bool
    }

    public enum Event: Equatable {
        case started
        /// The driver has just gone over the limit for too long.
        case overLimit
        case finished(Run)
    }

    public let stage: Stage
    public private(set) var startedAtMs: Int64?
    /// Difference to the best run right now; negative is ahead.
    public private(set) var deltaMs: Int64?
    public private(set) var isOverLimit = false

    private var ghost = GhostRun([])
    private var trace: [TracePoint] = []
    private var previous: GeoPoint?
    private var overMs: Int64 = 0
    /// The car must be seen off the start line before a second run, and is armed at first.
    private var armed = true

    public init(_ stage: Stage) { self.stage = stage }

    public func elapsedMs(nowMs: Int64) -> Int64? { startedAtMs.map { max(0, nowMs - $0) } }

    public func onFix(_ fix: GeoPoint, limit: ActiveLimit?) -> Event? {
        defer { previous = fix }
        guard let started = startedAtMs else {
            let atLine = stage.start.meters(to: fix.lat, fix.lng) <= StageTimer.lineMeters
            if !atLine { armed = true }
            guard armed, atLine, fix.speedMph >= 2 else { return nil }
            armed = false
            startedAtMs = fix.timestampMs
            ghost = GhostRun(stage.bestSplitsMs)
            trace = [TracePoint(lat: fix.lat, lng: fix.lng, tMs: 0)]
            deltaMs = nil
            isOverLimit = false
            overMs = 0
            return .started
        }
        let elapsed = fix.timestampMs - started
        let moved = previous.map { Geo.haversineMeters($0.lat, $0.lng, fix.lat, fix.lng) } ?? 0
        // The best run has no split for the last few meters, so the last difference stays up there.
        deltaMs = ghost.onProgress(meters: moved >= 1.5 && moved < 500 ? moved : 0, elapsedMs: elapsed) ?? deltaMs
        trace.append(TracePoint(lat: fix.lat, lng: fix.lng, tMs: elapsed))

        if elapsed > StageTimer.minRunMs, stage.finish.meters(to: fix.lat, fix.lng) <= StageTimer.lineMeters {
            startedAtMs = nil
            return .finished(Run(timeMs: elapsed, splitsMs: ghost.splits, trace: trace, overLimit: isOverLimit))
        }
        return checkLimit(fix, limit)
    }

    private func checkLimit(_ fix: GeoPoint, _ limit: ActiveLimit?) -> Event? {
        guard let limit = limit, limit.known, fix.speedMph > limit.mph + StageTimer.overMph else { return nil }
        overMs += min(2_000, max(0, fix.timestampMs - (previous?.timestampMs ?? fix.timestampMs)))
        guard !isOverLimit, overMs >= StageTimer.overAllowedMs else { return nil }
        isOverLimit = true
        return .overLimit
    }

    /// Stage time as m:ss.t, for example 2:41.7.
    public static func format(_ ms: Int64) -> String {
        let t = max(0, ms)
        return UnitFormatter.format("%d:%02d.%d", Int(t / 60_000), Int(t % 60_000 / 1000), Int(t % 1000 / 100))
    }

    /// A stage time read aloud: "2 minutes 41.7 seconds".
    public static func spoken(_ ms: Int64) -> String {
        let minutes = ms / 60_000
        let tenths = ms % 60_000 / 100
        let seconds = tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
        return (minutes > 0 ? "\(minutes) minute\(minutes == 1 ? "" : "s") " : "") + "\(seconds) seconds"
    }
}
