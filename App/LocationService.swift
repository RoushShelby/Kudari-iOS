import CoreLocation
import KudariCore

/// Full-rate GPS while the app is open.
final class LocationService: NSObject, CLLocationManagerDelegate {
    var onFix: ((GeoPoint, _ accuracyMeters: Double) -> Void)?
    /// Called with true when the person has turned location off for Kudari.
    var onDenied: ((Bool) -> Void)?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
    }

    func start() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
    }

    // iOS 13 only has this older callback; newer versions still call it.
    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        onDenied?(status == .denied || status == .restricted)
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations where location.horizontalAccuracy >= 0 {
            let point = GeoPoint(
                lat: location.coordinate.latitude,
                lng: location.coordinate.longitude,
                // iOS reports -1 when it doesn't know the speed or the direction.
                speedMph: max(0, location.speed) * SpeedUnit.mphPerMeterPerSecond,
                bearing: max(0, location.course),
                timestampMs: Int64(location.timestamp.timeIntervalSince1970 * 1000)
            )
            onFix?(point, location.horizontalAccuracy)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // A missing fix is temporary: iOS keeps trying and calls back when it has one.
        NSLog("Kudari location: %@", error.localizedDescription)
    }
}
