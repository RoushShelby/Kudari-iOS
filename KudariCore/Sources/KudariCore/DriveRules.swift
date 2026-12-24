/// Small rules about drives, the same as in the Android app.
public enum DriveRules {
    public static let minSaveSeconds = 10
    public static let minSaveMeters = 50.0
    /// Above this speed the car counts as moving.
    public static let movingMph = 5.0

    /// True when a finished drive is too short or too small to keep.
    public static func tooShortToSave(seconds: Int, meters: Double) -> Bool {
        seconds < minSaveSeconds || meters < minSaveMeters
    }

    /// Typing a search is for a stopped car, or for a passenger.
    public static func searchAllowed(passenger: Bool, speedMph: Double) -> Bool {
        passenger || speedMph <= movingMph
    }
}

/// Starts a drive when the car has clearly started driving, and ends it after the car has been
/// parked a while. Feed it every GPS fix.
///
/// Start: faster than 12 mph for 20 seconds, covering at least 200 meters. Stop: slower than 3 mph
/// for five minutes, so lights and traffic don't end the drive. A paused drive is never ended.
public final class AutoDriveDetector {
    public enum Action { case none, start, stop }

    private let startMph = 12.0
    private let startHoldMs: Int64 = 20_000
    private let startMeters = 200.0
    private let stoppedMph = 3.0
    private let stopAfterMs: Int64 = 5 * 60_000

    private var fastSinceMs: Int64?
    private var fastMeters = 0.0
    private var stoppedSinceMs: Int64?
    /// After the driver ends a drive by hand, don't start another until the car has stopped.
    private var suppressUntilStopped = false

    public init() {}

    public func reset() {
        fastSinceMs = nil
        fastMeters = 0
        stoppedSinceMs = nil
    }

    public func onManualStop(speedMph: Double) {
        reset()
        suppressUntilStopped = speedMph > stoppedMph
    }

    public func onFix(speedMph: Double, movedMeters: Double, recording: Bool, paused: Bool, nowMs: Int64) -> Action {
        if speedMph < stoppedMph { suppressUntilStopped = false }
        if !recording && !paused {
            stoppedSinceMs = nil
            if suppressUntilStopped { return .none }
            if speedMph >= startMph {
                if fastSinceMs == nil {
                    fastSinceMs = nowMs
                    fastMeters = 0
                }
                fastMeters += movedMeters
                if nowMs - (fastSinceMs ?? nowMs) >= startHoldMs && fastMeters >= startMeters {
                    reset()
                    return .start
                }
            } else if speedMph < startMph * 0.5 {
                fastSinceMs = nil
                fastMeters = 0
            }
            return .none
        }
        fastSinceMs = nil
        fastMeters = 0
        if paused || speedMph >= stoppedMph {
            stoppedSinceMs = nil
            return .none
        }
        let since = stoppedSinceMs ?? nowMs
        stoppedSinceMs = since
        if nowMs - since >= stopAfterMs {
            stoppedSinceMs = nil
            return .stop
        }
        return .none
    }
}
