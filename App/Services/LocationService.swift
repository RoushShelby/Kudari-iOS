import CoreLocation
import KudariCore

/// Full-rate GPS. It keeps running with the screen off only while `inBackground` is set.
final class LocationService: NSObject, CLLocationManagerDelegate {
    var onFix: ((GeoPoint, _ accuracyMeters: Double) -> Void)?
    /// Called with true when the person has turned location off for Kudari.
    var onDenied: ((Bool) -> Void)?

    private let manager = CLLocationManager()

    /// Set while a drive is recording. iOS then shows its blue location bar.
    var inBackground = false {
        didSet {
            manager.allowsBackgroundLocationUpdates = inBackground
            manager.showsBackgroundLocationIndicator = inBackground
        }
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    // iOS 13 only has this older callback; newer versions still call it.
    func locationManager(_ manager: CLLocationManager, didChangeAuthorization status: CLAuthorizationStatus) {
        onDenied?(status == .denied || status == .restricted)
        if status == .authorizedWhenInUse || status == .authorizedAlways { manager.startUpdatingLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for location in locations where location.horizontalAccuracy >= 0 {
            // iOS first hands over the last known position, which can be hours old.
            guard abs(location.timestamp.timeIntervalSinceNow) < 10 else { continue }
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
