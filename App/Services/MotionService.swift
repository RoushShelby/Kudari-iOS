import CoreMotion
import KudariCore

/// The phone's motion sensor, for the g meter.
final class MotionService {
    private let manager = CMMotionManager()

    func start(_ onReading: @escaping (_ gravity: Vector3, _ acceleration: Vector3) -> Void) {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 0.1
        manager.startDeviceMotionUpdates(to: .main) { motion, _ in
            guard let m = motion else { return }
            onReading(
                Vector3(m.gravity.x, m.gravity.y, m.gravity.z),
                Vector3(m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z)
            )
        }
    }

    func stop() { manager.stopDeviceMotionUpdates() }
}
