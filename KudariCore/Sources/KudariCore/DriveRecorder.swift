import Foundation

/// The limit in force for one moment of a drive.
public struct ActiveLimit: Equatable {
    public var mph: Double
    /// False for an estimate by road type, which never counts as speeding.
    public var known: Bool

    public init(mph: Double, known: Bool) {
        self.mph = mph
        self.known = known
    }
}

/// Turns GPS fixes into a recorded drive: distance, speeds, g-forces, time over the limit, the
/// route line and one sample a second. Times come from the caller, so it is easy to test, and the
/// clock keeps counting correctly when iOS delays a timer.
public final class DriveRecorder {
    public enum State { case idle, recording, paused }

    /// This much over a known limit, for two fixes in a row, counts as speeding.
    public static let speedingMarginMph = 1.5
    private static let freshFixMs: Int64 = 5_000
    static let maxSamples = 14_400
    static let maxPoints = 7_200
    /// A fix vaguer than this says too little about where the car went.
    static let worstAccuracyMeters = 65.0

    public private(set) var state = State.idle
    public private(set) var tripId = Trip.newId()
    public private(set) var startedAtMs: Int64 = 0
    public private(set) var distanceMeters = 0.0
    public private(set) var maxSpeedMph = 0.0
    public private(set) var violations = 0
    public private(set) var maxExcessMph = 0.0
    public private(set) var speedingSeconds = 0
    public private(set) var isSpeeding = false
    public private(set) var maxG = 0.0
    public private(set) var path: [RoutePoint] = []
    public private(set) var samples: [SpeedSample] = []

    /// Set by the caller whenever they change; the next sample uses them.
    public var limit: ActiveLimit?
    public private(set) var lateralG = 0.0
    public private(set) var longitudinalG = 0.0

    private var countedMs: Int64 = 0
    private var runningSinceMs: Int64?
    private var lastSampleSecond = 0
    private var previous: GeoPoint?
    private var speedMph = 0.0
    private var gSum = 0.0
    private var gCount = 0
    private var overLimitFixes = 0
    private var lastFixMs: Int64 = 0

    public init() {}

    /// The distance over the time, so that seconds without a fix don't tilt it.
    private func averageSpeedMph(nowMs: Int64) -> Double {
        let seconds = Double(countedMs + (runningSinceMs.map { max(0, nowMs - $0) } ?? 0)) / 1000
        return seconds > 0 ? min(maxSpeedMph, distanceMeters / seconds * SpeedUnit.mphPerMeterPerSecond) : 0
    }

    public func elapsedSeconds(nowMs: Int64) -> Int {
        Int((countedMs + (runningSinceMs.map { max(0, nowMs - $0) } ?? 0)) / 1000)
    }

    public func start(nowMs: Int64, at point: GeoPoint?) {
        state = .recording
        tripId = Trip.newId()
        startedAtMs = nowMs
        distanceMeters = 0
        maxSpeedMph = 0
        violations = 0
        maxExcessMph = 0
        speedingSeconds = 0
        isSpeeding = false
        maxG = 0
        path = []
        samples = []
        countedMs = 0
        runningSinceMs = nowMs
        lastSampleSecond = 0
        previous = nil
        gSum = 0
        gCount = 0
        overLimitFixes = 0
        if let point = point {
            speedMph = point.speedMph
            previous = point
            path = [RoutePoint(lat: point.lat, lng: point.lng, speed: point.speedMph)]
        }
    }

    public func pause(nowMs: Int64) {
        guard state == .recording else { return }
        countedMs += max(0, nowMs - (runningSinceMs ?? nowMs))
        runningSinceMs = nil
        state = .paused
        isSpeeding = false
        // Ground covered while paused isn't part of the drive.
        previous = nil
    }

    public func resume(nowMs: Int64) {
        guard state == .paused else { return }
        runningSinceMs = nowMs
        state = .recording
    }

    /// Feeds one GPS fix. Returns the meters the car moved since the last one.
    @discardableResult
    public func onFix(_ fix: GeoPoint, accuracyMeters: Double) -> Double {
        guard state == .recording, accuracyMeters <= DriveRecorder.worstAccuracyMeters else { return 0 }
        var moved = 0.0
        if let last = previous {
            let meters = Geo.haversineMeters(last.lat, last.lng, fix.lat, fix.lng)
            // Under 1.5 m is a parked car's GPS wandering; over 500 m is a jump. A wandering fix
            // doesn't move the reference point, so a slow crawl still adds up.
            if meters >= 500 {
                previous = fix
            } else if meters >= 1.5 {
                moved = meters
                previous = fix
            }
        } else {
            previous = fix
        }
        distanceMeters += moved
        speedMph = fix.speedMph
        lastFixMs = fix.timestampMs
        maxSpeedMph = max(maxSpeedMph, fix.speedMph)
        checkSpeeding()
        addToPath(fix)
        return moved
    }

    private func addToPath(_ fix: GeoPoint) {
        if let last = path.last, Geo.haversineMeters(last.lat, last.lng, fix.lat, fix.lng) < 2 { return }
        path.append(RoutePoint(lat: fix.lat, lng: fix.lng, speed: fix.speedMph))
        // Keep the whole route on very long drives by dropping every second point.
        if path.count > DriveRecorder.maxPoints { path = Trip.thin(path, max: DriveRecorder.maxPoints / 2) }
    }

    private func checkSpeeding() {
        guard let limit = limit, limit.known, limit.mph > 0,
              speedMph > limit.mph + DriveRecorder.speedingMarginMph else {
            overLimitFixes = 0
            isSpeeding = false
            return
        }
        overLimitFixes += 1
        guard overLimitFixes >= 2 else { return }
        if !isSpeeding {
            isSpeeding = true
            violations += 1
        }
        maxExcessMph = max(maxExcessMph, speedMph - limit.mph)
    }

    /// The car's g-force right now, right and forward positive.
    public func onG(lateral: Double, longitudinal: Double) {
        lateralG = lateral
        longitudinalG = longitudinal
        guard state == .recording else { return }
        let total = (lateral * lateral + longitudinal * longitudinal).squareRoot()
        maxG = max(maxG, total)
        gSum += total
        gCount += 1
    }

    /// Call about once a second. Adds the samples that are due, also after a delayed timer.
    public func tick(nowMs: Int64) {
        guard state == .recording else { return }
        let second = elapsedSeconds(nowMs: nowMs)
        guard second > lastSampleSecond else { return }
        // In a tunnel the last known speed says nothing about now.
        if isSpeeding, nowMs - lastFixMs <= DriveRecorder.freshFixMs { speedingSeconds += min(5, second - lastSampleSecond) }
        lastSampleSecond = second
        samples.append(SpeedSample(
            t: second,
            speed: speedMph,
            limit: limit?.mph ?? 0,
            accel: (lateralG * lateralG + longitudinalG * longitudinalG).squareRoot() * UnitFormatter.gravityMs2,
            latG: lateralG,
            lonG: longitudinalG,
            limitKnown: limit?.known ?? false
        ))
        if samples.count > DriveRecorder.maxSamples {
            samples = Trip.thin(samples, max: DriveRecorder.maxSamples / 2)
        }
    }

    /// The drive so far as a trip, for saving. The id stays the same for the whole drive, so each
    /// save replaces the one before.
    public func trip(title: String, destination: String = "", summary: String = "Live GPS Free Drive", nowMs: Int64) -> Trip {
        var trip = Trip(id: tripId, title: title, createdAtMs: startedAtMs, updatedAtMs: nowMs)
        trip.destinationLabel = destination
        trip.trafficSummary = summary
        trip.distanceMeters = distanceMeters
        trip.durationSeconds = elapsedSeconds(nowMs: nowMs)
        trip.maxSpeedMph = maxSpeedMph
        trip.avgSpeedMph = averageSpeedMph(nowMs: nowMs)
        trip.avgAccelerationMs2 = gCount > 0 ? gSum / Double(gCount) * UnitFormatter.gravityMs2 : 0
        trip.maxAccelerationMs2 = maxG * UnitFormatter.gravityMs2
        trip.speedLimitViolations = violations
        trip.maxExcessSpeedMph = maxExcessMph
        trip.speedingDurationSeconds = speedingSeconds
        trip.speedSamples = Trip.thin(samples, max: Trip.maxSavedSamples)
        trip.routePoints = Trip.thin(path, max: Trip.maxSavedPoints)
        return trip
    }

    /// Ends the drive. Returns nil when it is too short to keep.
    public func finish(title: String, destination: String = "", summary: String = "Live GPS Free Drive", nowMs: Int64) -> Trip? {
        guard state != .idle else { return nil }
        pause(nowMs: nowMs)
        let result = trip(title: title, destination: destination, summary: summary, nowMs: nowMs)
        state = .idle
        lateralG = 0
        longitudinalG = 0
        return DriveRules.tooShortToSave(seconds: result.durationSeconds, meters: result.distanceMeters) ? nil : result
    }
}
