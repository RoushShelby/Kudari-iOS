import KudariCore
import MapLibre
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The drive screen: map, car marker and live speed.
final class DriveMapViewController: UIViewController {
    private static let drivingZoom = 16.0
    private static let gestures: MLNCameraChangeReason = [
        .gesturePan, .gesturePinch, .gestureRotate, .gestureZoomIn, .gestureZoomOut,
        .gestureOneFingerZoom, .gestureTilt
    ]

    private let location = LocationService()
    private let smoother = LiveMotionSmoother()
    private let follow = BehindCarFollow()

    private var mapView: MLNMapView!
    private let marker = CarMarkerView()
    private let speedCard = SpeedCardView()
    private let recenterButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)

    private var displayLink: CADisplayLink?
    private var following = true
    private var hasCentered = false
    private var fingerDown = false
    private var lastTouchMs = 0.0
    private var accuracyMeters: Double?
    private var locationDenied = false
    private var mapFailed = false
    private var frames = 0
    private var framesSinceMs = 0.0

    // MARK: Setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setUpMap()
        setUpControls()

        location.onFix = { [weak self] fix, accuracy in self?.receive(fix, accuracy: accuracy) }
        location.onDenied = { [weak self] denied in
            self?.locationDenied = denied
            self?.settingsButton.isHidden = !denied
            self?.showStatus(fps: nil)
        }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(pause), name: UIApplication.didEnterBackgroundNotification, object: nil)
        location.start()
        showStatus(fps: nil)
    }

    private func setUpMap() {
        mapView = MLNMapView(frame: view.bounds, styleJSON: theme.styleJSON)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.delegate = self
        mapView.automaticallyAdjustsContentInset = false
        mapView.logoView.isHidden = true
        mapView.attributionButtonPosition = .topLeft
        mapView.compassViewPosition = .topRight
        mapView.tintColor = Theme.accent
        mapView.setCenter(CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35), zoomLevel: 3, animated: false)
        view.addSubview(mapView)

        marker.isHidden = true
        view.addSubview(marker)

        // Watches for fingers without taking touches away from the map.
        let touch = TouchWatcher { [weak self] down in
            self?.fingerDown = down
            self?.lastTouchMs = Self.nowMs
        }
        mapView.addGestureRecognizer(touch)
    }

    private func setUpControls() {
        recenterButton.setImage(
            UIImage(systemName: "location.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)),
            for: .normal
        )
        recenterButton.tintColor = Theme.accent
        recenterButton.backgroundColor = .secondarySystemGroupedBackground
        recenterButton.layer.cornerRadius = 25
        recenterButton.layer.shadowOpacity = 0.2
        recenterButton.layer.shadowRadius = 6
        recenterButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        recenterButton.accessibilityLabel = "Center on my position"
        recenterButton.addTarget(self, action: #selector(recenter), for: .touchUpInside)
        recenterButton.isHidden = true

        settingsButton.setTitle("Turn on location in Settings", for: .normal)
        settingsButton.titleLabel?.font = Theme.bodyFont(size: 16)
        settingsButton.setTitleColor(.white, for: .normal)
        settingsButton.backgroundColor = Theme.accent
        settingsButton.layer.cornerRadius = 14
        settingsButton.contentEdgeInsets = UIEdgeInsets(top: 14, left: 20, bottom: 14, right: 20)
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
        settingsButton.isHidden = true

        for control in [speedCard, recenterButton, settingsButton] as [UIView] {
            control.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(control)
        }
        let safe = view.safeAreaLayoutGuide
        let fullWidth = speedCard.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -24)
        fullWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            speedCard.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            speedCard.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
            speedCard.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
            fullWidth,
            recenterButton.trailingAnchor.constraint(equalTo: speedCard.trailingAnchor),
            recenterButton.bottomAnchor.constraint(equalTo: speedCard.topAnchor, constant: -12),
            recenterButton.widthAnchor.constraint(equalToConstant: 50),
            recenterButton.heightAnchor.constraint(equalToConstant: 50),
            settingsButton.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            settingsButton.centerYAnchor.constraint(equalTo: safe.centerYAnchor)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Room for the status bar and the card, plus extra on top so the car sits low on the
        // screen and most of the map shows the road ahead.
        let inset = UIEdgeInsets(
            top: view.safeAreaInsets.top + view.bounds.height * 0.25,
            left: 0,
            bottom: view.bounds.height - speedCard.frame.minY,
            right: 0
        )
        if mapView.contentInset != inset {
            mapView.setContentInset(inset, animated: false, completionHandler: nil)
            // MapLibre moves its compass and info button down by the inset. Undo that, so they
            // stay in the top corners just under the status bar.
            let margin = CGPoint(x: 8, y: 8 + view.safeAreaInsets.top - inset.top)
            mapView.attributionButtonMargins = margin
            mapView.compassViewMargins = margin
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            mapView.styleJSON = theme.styleJSON
        }
    }

    private var theme: MapTheme { traitCollection.userInterfaceStyle == .dark ? .dark : .light }

    // MARK: Position

    private static var nowMs: Double { CACurrentMediaTime() * 1000 }

    private func receive(_ fix: GeoPoint, accuracy: Double) {
        accuracyMeters = accuracy
        smoother.onFix(fix, nowMs: Self.nowMs)
        if !hasCentered {
            hasCentered = true
            marker.isHidden = false
            mapView.setCenter(coordinate, zoomLevel: Self.drivingZoom, animated: false)
            draw()
        }
    }

    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: smoother.lat, longitude: smoother.lng)
    }

    @objc private func frame() {
        let now = Self.nowMs
        countFrame(now)
        guard hasCentered else { return }

        let changed = smoother.step(nowMs: now)
        follow.onSpeed(smoother.speedMph, nowMs: now)
        if BehindCarFollow.shouldAutoRecenter(
            following: following, behindCar: follow.moving, hasLocation: true,
            fingerDown: fingerDown, lastTouchMs: lastTouchMs, nowMs: now
        ) {
            recenter()
        }
        if changed { draw() }
    }

    private func draw() {
        speedCard.show(speedMph: smoother.speedMph)
        if following {
            let heading = follow.moving ? smoother.bearing : mapView.direction
            mapView.setCenter(coordinate, zoomLevel: mapView.zoomLevel, direction: heading, animated: false)
        }
        placeMarker()
    }

    private func placeMarker() {
        guard hasCentered else { return }
        marker.center = mapView.convert(coordinate, toPointTo: view)
        let turn = (smoother.bearing - mapView.direction) * .pi / 180
        marker.transform = CGAffineTransform(rotationAngle: CGFloat(turn))
    }

    @objc private func recenter() {
        following = true
        recenterButton.isHidden = true
        guard hasCentered else { return }
        if mapView.zoomLevel < 13 { mapView.zoomLevel = Self.drivingZoom }
        draw()
    }

    // MARK: Status

    private func countFrame(_ now: Double) {
        if framesSinceMs == 0 { framesSinceMs = now }
        frames += 1
        let elapsed = now - framesSinceMs
        if elapsed >= 1000 {
            showStatus(fps: Int((Double(frames) * 1000 / elapsed).rounded()))
            frames = 0
            framesSinceMs = now
        }
    }

    /// This is a test build, so the card also shows how the map and the GPS are doing.
    private func showStatus(fps: Int?) {
        var lines: [String] = []
        if locationDenied {
            lines.append("Location is off")
        } else if let accuracy = accuracyMeters {
            lines.append("GPS ±\(Int(accuracy.rounded())) m")
        } else {
            lines.append("Finding GPS…")
        }
        if mapFailed { lines.append("Map didn't load") }
        if let fps = fps { lines.append("\(fps) fps") }
        lines.append("iOS \(UIDevice.current.systemVersion)")
        speedCard.show(status: lines.joined(separator: "\n"))
    }

    // MARK: App state

    @objc private func resume() {
        UIApplication.shared.isIdleTimerDisabled = true
        guard displayLink == nil else { return }
        frames = 0
        framesSinceMs = 0
        location.start()
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func pause() {
        UIApplication.shared.isIdleTimerDisabled = false
        displayLink?.invalidate()
        displayLink = nil
        // This build doesn't record drives yet, so there's no reason to use GPS in the background.
        location.stop()
    }

    @objc private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

extension DriveMapViewController: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
        stopFollowing(ifGesture: reason)
    }

    func mapView(_ mapView: MLNMapView, regionIsChangingWith reason: MLNCameraChangeReason) {
        stopFollowing(ifGesture: reason)
        placeMarker()
    }

    func mapView(_ mapView: MLNMapView, regionDidChangeWith reason: MLNCameraChangeReason, animated: Bool) {
        placeMarker()
    }

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
        mapFailed = false
    }

    func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
        NSLog("Kudari map: %@", error.localizedDescription)
        mapFailed = true
    }

    private func stopFollowing(ifGesture reason: MLNCameraChangeReason) {
        guard !reason.isDisjoint(with: Self.gestures) else { return }
        following = false
        recenterButton.isHidden = !hasCentered
    }
}

/// Reports when fingers touch and leave the map, and never claims the touch itself.
private final class TouchWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private let onChange: (Bool) -> Void

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { onChange(true) }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { onChange(true) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }

    private func lifted(_ event: UIEvent) {
        let stillDown = event.allTouches?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        onChange(stillDown)
        if !stillDown { state = .failed }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
}
