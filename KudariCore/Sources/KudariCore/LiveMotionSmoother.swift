import Foundation

/// Turns one GPS fix a second into a position, heading and speed for every frame, so the map
/// glides instead of jumping. A direct port of the Android app's LiveMotionSmoother.
///
/// Each fix becomes a target that keeps rolling forward along its bearing until the next fix.
/// What is shown chases that target smoothly; very large jumps snap instead.
/// Times are milliseconds from any clock that only moves forward.
public final class LiveMotionSmoother {
    /// Slowest speed whose GPS bearing is trusted as the direction of travel.
    public static let travelMinMph = 3.0
    private static let metersPerDegreeLat = 111_320.0

    private let positionTau: Double
    private let bearingTau: Double
    private let speedTau: Double
    private let maxExtrapolationMs: Double
    private let snapDistanceMeters: Double

    private var fixLat = 0.0
    private var fixLng = 0.0
    private var fixBearing = 0.0
    private var fixSpeedMs = 0.0
    private var fixReceivedAtMs = 0.0
    private var lastFix: GeoPoint?
    private var lastStepMs: Double?

    public private(set) var hasPosition = false
    public private(set) var lat = 0.0
    public private(set) var lng = 0.0
    public private(set) var bearing = 0.0
    public private(set) var speedMph = 0.0

    /// The car's last real direction of travel, or nil before it has moved. It stays put while
    /// parked, so "behind the car" keeps meaning the way the car was going.
    public private(set) var travelBearing: Double?

    public init(
        positionTau: Double = 0.22,
        bearingTau: Double = 0.30,
        speedTau: Double = 0.35,
        maxExtrapolationMs: Double = 1_500,
        snapDistanceMeters: Double = 250
    ) {
        self.positionTau = positionTau
        self.bearingTau = bearingTau
        self.speedTau = speedTau
        self.maxExtrapolationMs = maxExtrapolationMs
        self.snapDistanceMeters = snapDistanceMeters
    }

    /// Feeds a new GPS fix, received at `nowMs`.
    public func onFix(_ fix: GeoPoint, nowMs: Double) {
        if fix == lastFix { return }
        lastFix = fix
        let jump = hasPosition ? Geo.haversineMeters(lat, lng, fix.lat, fix.lng) : .infinity
        fixLat = fix.lat
        fixLng = fix.lng
        fixSpeedMs = max(0, fix.speedMph / SpeedUnit.mphPerMeterPerSecond)

        // Once the car has a real direction of travel, a parked phone's bearing (GPS noise that
        // can point anywhere) no longer turns the marker.
        let moving = fix.speedMph >= Self.travelMinMph
        if fix.bearing > 0 && moving {
            travelBearing = fix.bearing.truncatingRemainder(dividingBy: 360)
        }
        if (fix.bearing > 0 && (moving || travelBearing == nil)) || !hasPosition {
            fixBearing = fix.bearing
        }
        fixReceivedAtMs = nowMs
        if !hasPosition || jump > snapDistanceMeters {
            lat = fix.lat
            lng = fix.lng
            bearing = fixBearing
            speedMph = fix.speedMph
            lastStepMs = nowMs
        }
        hasPosition = true
    }

    /// Moves what is shown forward to `nowMs`. Returns false when nothing visibly changed.
    @discardableResult
    public func step(nowMs: Double) -> Bool {
        guard hasPosition else { return false }
        let dt = min(max((nowMs - (lastStepMs ?? nowMs)) / 1000, 0), 0.25)
        lastStepMs = nowMs
        if dt <= 0 { return false }

        let ahead = min(max(nowMs - fixReceivedAtMs, 0), maxExtrapolationMs) / 1000
        let travel = fixSpeedMs > 0.7 ? fixSpeedMs * ahead : 0
        let heading = Geo.radians(fixBearing)
        let cosLat = max(cos(Geo.radians(fixLat)), 0.01)
        let targetLat = fixLat + travel * cos(heading) / Self.metersPerDegreeLat
        let targetLng = fixLng + travel * sin(heading) / (Self.metersPerDegreeLat * cosLat)

        let previous = (lat: lat, lng: lng, bearing: bearing, speed: speedMph)

        let positionStep = 1 - exp(-dt / positionTau)
        lat += (targetLat - lat) * positionStep
        lng += (targetLng - lng) * positionStep
        bearing = Self.normalize(
            bearing + Self.shortestDelta(from: bearing, to: fixBearing) * (1 - exp(-dt / bearingTau))
        )
        let targetSpeed = fixSpeedMs * SpeedUnit.mphPerMeterPerSecond
        speedMph += (targetSpeed - speedMph) * (1 - exp(-dt / speedTau))
        if abs(targetSpeed - speedMph) < 0.01 { speedMph = targetSpeed }

        // About 1 cm, 0.05 degrees or 0.01 mph: below these nothing changes on screen.
        return abs(lat - previous.lat) > 1e-7
            || abs(lng - previous.lng) > 1e-7
            || abs(Self.shortestDelta(from: previous.bearing, to: bearing)) > 0.05
            || abs(speedMph - previous.speed) > 0.01
    }

    /// Forgets the position. The direction of travel is kept: losing GPS in a tunnel doesn't
    /// change which way the car faces.
    public func reset() {
        hasPosition = false
        lastFix = nil
        lastStepMs = nil
    }

    public static func shortestDelta(from: Double, to: Double) -> Double {
        var delta = (to - from).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }

    private static func normalize(_ degrees: Double) -> Double {
        let r = degrees.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }
}
