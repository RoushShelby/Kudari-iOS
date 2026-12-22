/// Decides when the map sits behind the car (heading up, car low on the screen) and when it goes
/// back there by itself. A port of the Android app's BehindCarFollow.
///
/// Once the car has moved, the driving view holds through lights and traffic and only lets go
/// after `releaseAfterStoppedMs` of standing still.
public final class BehindCarFollow {
    /// How long the map waits after the last touch before it goes back behind the car.
    public static let autoRecenterIdleMs = 3_000.0

    private let engageMph: Double
    private let stoppedMph: Double
    private let releaseAfterStoppedMs: Double
    private var stoppedSinceMs: Double?

    public private(set) var moving = false

    public init(engageMph: Double = 8, stoppedMph: Double = 3, releaseAfterStoppedMs: Double = 120_000) {
        self.engageMph = engageMph
        self.stoppedMph = stoppedMph
        self.releaseAfterStoppedMs = releaseAfterStoppedMs
    }

    @discardableResult
    public func onSpeed(_ speedMph: Double, nowMs: Double) -> Bool {
        if speedMph >= engageMph {
            moving = true
            stoppedSinceMs = nil
        } else if speedMph >= stoppedMph {
            stoppedSinceMs = nil
        } else if moving {
            let since = stoppedSinceMs ?? nowMs
            stoppedSinceMs = since
            if nowMs - since >= releaseAfterStoppedMs {
                moving = false
                stoppedSinceMs = nil
            }
        }
        return moving
    }

    public static func shouldAutoRecenter(
        following: Bool,
        behindCar: Bool,
        hasLocation: Bool,
        fingerDown: Bool,
        lastTouchMs: Double,
        nowMs: Double,
        idleMs: Double = autoRecenterIdleMs
    ) -> Bool {
        !following && behindCar && hasLocation && !fingerDown && nowMs - lastTouchMs >= idleMs
    }
}
