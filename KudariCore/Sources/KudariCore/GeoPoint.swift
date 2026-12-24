import Foundation

/// One GPS fix. `bearing` 0 means "unknown", the same as in the Android app.
public struct GeoPoint: Equatable {
    public var lat: Double
    public var lng: Double
    public var speedMph: Double
    public var bearing: Double
    public var timestampMs: Int64

    public init(lat: Double, lng: Double, speedMph: Double = 0, bearing: Double = 0, timestampMs: Int64 = 0) {
        self.lat = lat
        self.lng = lng
        self.speedMph = speedMph
        self.bearing = bearing
        self.timestampMs = timestampMs
    }
}

public enum Geo {
    /// Straight-line distance over the ground, in meters.
    public static func haversineMeters(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let r = 6_371_000.0
        let dLat = radians(lat2 - lat1)
        let dLng = radians(lng2 - lng1)
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(radians(lat1)) * cos(radians(lat2)) * sin(dLng / 2) * sin(dLng / 2)
        return r * 2 * atan2(sqrt(a), sqrt(1 - a))
    }

    /// The direction from one point to another nearby, in degrees clockwise from north.
    static func bearing(_ lat1: Double, _ lng1: Double, _ lat2: Double, _ lng2: Double) -> Double {
        let degrees = atan2((lng2 - lng1) * cos(radians(lat2)), lat2 - lat1) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
}
