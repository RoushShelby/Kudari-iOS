import Foundation

/// One second of a drive. The JSON keys match the Android app's backup file.
public struct SpeedSample: Codable, Equatable {
    public var t: Int
    public var speed: Double
    public var limit: Double
    public var accel: Double
    public var latG: Double
    public var lonG: Double
    /// False when the limit is only an estimate, which never counts as speeding.
    public var limitKnown: Bool

    public init(t: Int, speed: Double, limit: Double, accel: Double = 0, latG: Double = 0, lonG: Double = 0, limitKnown: Bool) {
        self.t = t
        self.speed = speed
        self.limit = limit
        self.accel = accel
        self.latG = latG
        self.lonG = lonG
        self.limitKnown = limitKnown
    }

    enum CodingKeys: String, CodingKey { case t, speed, limit, accel, latG, lonG, limitKnown }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = Int(c.number(.t))
        speed = c.number(.speed)
        limit = c.number(.limit, or: 45)
        accel = c.number(.accel)
        latG = c.number(.latG)
        lonG = c.number(.lonG)
        limitKnown = (try? c.decodeIfPresent(Bool.self, forKey: .limitKnown)) ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(t, forKey: .t)
        try c.encode(speed, forKey: .speed)
        try c.encode(limit, forKey: .limit)
        try c.encode(accel, forKey: .accel)
        try c.encode(latG, forKey: .latG)
        try c.encode(lonG, forKey: .lonG)
        // Left out when true, as the Android app does.
        if !limitKnown { try c.encode(false, forKey: .limitKnown) }
    }

    public var isSpeeding: Bool { limitKnown && limit > 0 && speed > limit + DriveRecorder.speedingMarginMph }
}

public struct RoutePoint: Codable, Equatable {
    public var lat: Double
    public var lng: Double
    public var speed: Double

    public init(lat: Double, lng: Double, speed: Double = 0) {
        self.lat = lat
        self.lng = lng
        self.speed = speed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lat = c.number(.lat)
        lng = c.number(.lng)
        speed = c.number(.speed)
    }

    enum CodingKeys: String, CodingKey { case lat, lng, speed }
}

/// A saved drive. It is stored and backed up with the Android app's field names, so a backup made
/// by either app can be read by the other.
public struct Trip: Codable, Equatable {
    public var id: String
    public var userId = ""
    public var title: String
    public var destinationLabel = ""
    public var distanceMeters = 0.0
    public var durationSeconds = 0
    public var maxSpeedMph = 0.0
    public var avgSpeedMph = 0.0
    public var avgAccelerationMs2 = 0.0
    public var maxAccelerationMs2 = 0.0
    public var speedLimitViolations = 0
    public var maxExcessSpeedMph = 0.0
    public var speedingDurationSeconds = 0
    public var mapStyle = "MINIMAL"
    public var lineStyle = "NEON_SOLID"
    public var lineColorKey = "AMBER"
    public var trafficSummary = ""
    /// The Garage car it was driven in, or empty.
    public var vehicleId = ""
    public var speedSamples: [SpeedSample] = []
    public var routePoints: [RoutePoint] = []
    public var createdAtMs: Int64
    public var updatedAtMs: Int64

    public static let maxSavedSamples = 3_600
    public static let maxSavedPoints = 1_800

    public init(id: String = Trip.newId(), title: String, createdAtMs: Int64, updatedAtMs: Int64? = nil) {
        self.id = id
        self.title = title
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs ?? createdAtMs
    }

    public static func newId() -> String {
        "trip_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(16)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        guard Trip.isSafeId(id) else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Unusable trip id")
        }
        userId = c.text(.userId)
        let cleaned = Trip.plainText(c.text(.title), max: 100)
        title = cleaned.isEmpty ? "Recorded Drive" : cleaned
        destinationLabel = Trip.plainText(c.text(.destinationLabel), max: 140)
        distanceMeters = c.number(.distanceMeters)
        durationSeconds = Int(c.number(.durationSeconds))
        maxSpeedMph = c.number(.maxSpeedMph)
        avgSpeedMph = c.number(.avgSpeedMph)
        avgAccelerationMs2 = c.number(.avgAccelerationMs2)
        maxAccelerationMs2 = c.number(.maxAccelerationMs2)
        speedLimitViolations = Int(c.number(.speedLimitViolations))
        maxExcessSpeedMph = c.number(.maxExcessSpeedMph)
        speedingDurationSeconds = Int(c.number(.speedingDurationSeconds))
        mapStyle = c.text(.mapStyle, or: "MINIMAL")
        lineStyle = c.text(.lineStyle, or: "NEON_SOLID")
        lineColorKey = c.text(.lineColorKey, or: "AMBER")
        trafficSummary = Trip.plainText(c.text(.trafficSummary), max: 200)
        vehicleId = Trip.plainText(c.text(.vehicleId), max: 64)
        speedSamples = (try? c.decodeIfPresent([SpeedSample].self, forKey: .speedSamples)) ?? []
        routePoints = (try? c.decodeIfPresent([RoutePoint].self, forKey: .routePoints)) ?? []
        createdAtMs = Int64(c.number(.createdAtMs))
        updatedAtMs = Int64(c.number(.updatedAtMs, or: Double(createdAtMs)))
    }

    /// The trip without its samples and route, for lists.
    public var summary: Trip {
        var copy = self
        copy.speedSamples = []
        copy.routePoints = []
        return copy
    }

    /// Ids become file names, so an imported one may only hold plain characters.
    static func isSafeId(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 80 && id.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "_" || $0 == "-"
        }
    }

    public static func plainText(_ raw: String, max: Int) -> String {
        let cleaned = raw.map { ch -> Character in
            ch == "<" || ch == ">" || ch.isNewline || ch.unicodeScalars.contains { $0.properties.generalCategory == .control }
                ? " " : ch
        }
        return String(String(cleaned).split(separator: " ").joined(separator: " ").prefix(max))
    }

    /// At most `max` items, evenly spread, always with the first and the last.
    public static func thin<T>(_ items: [T], max: Int) -> [T] {
        guard items.count > max, max > 1 else { return items }
        let step = Double(items.count - 1) / Double(max - 1)
        return (0..<max).map { items[min(items.count - 1, Int((Double($0) * step).rounded()))] }
    }
}

extension KeyedDecodingContainer {
    /// Reads a number whatever its JSON form, and treats a missing or unusable one as `fallback`.
    func number(_ key: Key, or fallback: Double = 0) -> Double {
        guard let value = (try? decodeIfPresent(Double.self, forKey: key)) ?? nil,
              value.isFinite, abs(value) < 9e15 else { return fallback }
        return value
    }

    func text(_ key: Key, or fallback: String = "") -> String {
        ((try? decodeIfPresent(String.self, forKey: key)) ?? nil) ?? fallback
    }
}

/// The Android app's backup file (`kudari_backup.json`), which this app also reads and writes.
public struct TripBackup: Encodable {
    let app = "Kudari"
    let version = 1
    let exportedAtMs: Int64
    let trips: [Trip]
    let phone: PhoneBackup?

    public init(trips: [Trip], phone: PhoneBackup? = nil, exportedAtMs: Int64) {
        self.trips = trips
        self.phone = phone
        self.exportedAtMs = exportedAtMs
    }

    public struct Contents {
        public let trips: [Trip]
        /// Entries that looked like trips but couldn't be read.
        public let skipped: Int
        /// Nil in a backup from Android, or from an iPhone that only backed up its drives.
        public let phone: PhoneBackup?
    }

    private struct File: Decodable {
        let trips: [Entry]
        let phone: PhoneBackup?
        struct Entry: Decodable {
            let trip: Trip?
            init(from decoder: Decoder) throws { trip = try? Trip(from: decoder) }
        }
    }

    /// Reads a backup, or returns nil when the file isn't one.
    public static func read(_ data: Data) -> Contents? {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        let trips = file.trips.compactMap { $0.trip }
        return Contents(trips: trips, skipped: file.trips.count - trips.count, phone: file.phone)
    }
}
