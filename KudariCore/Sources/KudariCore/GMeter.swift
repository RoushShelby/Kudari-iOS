import Foundation

public struct Vector3: Equatable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    func dot(_ o: Vector3) -> Double { x * o.x + y * o.y + z * o.z }
    func cross(_ o: Vector3) -> Vector3 { Vector3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x) }
    func plus(_ o: Vector3, times k: Double) -> Vector3 { Vector3(x + o.x * k, y + o.y * k, z + o.z * k) }
    var length: Double { dot(self).squareRoot() }
    var unit: Vector3 {
        let l = length
        return l > 1e-9 ? Vector3(x / l, y / l, z / l) : self
    }
}

/// The car's g-force from the phone's motion sensor and GPS.
///
/// The phone can sit upright, sideways or flat in its mount: gravity says which way is up, and the
/// screen is taken to face the driver. GPS (speeding up, slowing down, turning) is mixed in to
/// steady the reading. Right and forward are positive.
public final class GMeter {
    /// Readings below this are the engine and the road, not the car's movement.
    private static let deadbandG = 0.012
    private static let limitG = 2.5
    private static let stoppedMph = 2.0

    public private(set) var lateral = 0.0
    public private(set) var longitudinal = 0.0

    private var smoothLateral = 0.0
    private var smoothLongitudinal = 0.0
    private var gpsLateral = 0.0
    private var gpsLongitudinal = 0.0
    private var previous: GeoPoint?
    private var hasSensor = false

    public init() {}

    public func onFix(_ fix: GeoPoint) {
        defer { previous = fix }
        guard let last = previous else { return }
        let seconds = max(0.25, Double(fix.timestampMs - last.timestampMs) / 1000)
        guard seconds < 5 else {
            gpsLateral = 0
            gpsLongitudinal = 0
            return
        }
        let before = last.speedMph / SpeedUnit.mphPerMeterPerSecond
        let now = fix.speedMph / SpeedUnit.mphPerMeterPerSecond
        gpsLongitudinal = clamp((now - before) / seconds / UnitFormatter.gravityMs2, 2)
        let speed = (before + now) / 2
        if speed > 1.5 && last.bearing > 0 && fix.bearing > 0 {
            let turn = LiveMotionSmoother.shortestDelta(from: last.bearing, to: fix.bearing) * .pi / 180
            gpsLateral = clamp(speed * turn / seconds / UnitFormatter.gravityMs2, 2)
        } else {
            gpsLateral = 0
        }
        if !hasSensor { publish(gpsLateral, gpsLongitudinal, speedMph: fix.speedMph) }
    }

    /// `gravity` and `userAcceleration` as iOS reports them, in g along the phone's own axes. iOS
    /// gives both with the sign of gravity's pull, so the phone's real acceleration is the negative
    /// of `userAcceleration`.
    public func onMotion(gravity: Vector3, userAcceleration: Vector3, speedMph: Double) {
        guard gravity.length > 0.5 else { return }
        hasSensor = true
        let up = Vector3(-gravity.x, -gravity.y, -gravity.z).unit
        let screen = Vector3(0, 0, 1)
        // Upright, the driver looks into the screen. Flat, the top edge of the phone points ahead.
        let ahead = abs(screen.dot(up)) > 0.85 ? Vector3(0, 1, 0) : Vector3(0, 0, -1)
        let forward = ahead.plus(up, times: -ahead.dot(up)).unit
        let right = forward.cross(up)
        smoothLateral = smoothLateral * 0.72 - userAcceleration.dot(right) * 0.28
        smoothLongitudinal = smoothLongitudinal * 0.72 - userAcceleration.dot(forward) * 0.28

        let lat = abs(gpsLateral) > 0.06 ? smoothLateral * 0.65 + gpsLateral * 0.35 : smoothLateral
        let lon = abs(gpsLongitudinal) > 0.06 ? smoothLongitudinal * 0.65 + gpsLongitudinal * 0.35 : smoothLongitudinal
        publish(lat, lon, speedMph: speedMph)
    }

    /// In a standing car any reading is the phone being picked up, so it shows zero.
    private func publish(_ lat: Double, _ lon: Double, speedMph: Double) {
        guard speedMph >= GMeter.stoppedMph, (lat * lat + lon * lon).squareRoot() >= GMeter.deadbandG else {
            lateral = 0
            longitudinal = 0
            return
        }
        lateral = clamp(lat, GMeter.limitG)
        longitudinal = clamp(lon, GMeter.limitG)
    }

    private func clamp(_ value: Double, _ limit: Double) -> Double { min(limit, max(-limit, value)) }
}
