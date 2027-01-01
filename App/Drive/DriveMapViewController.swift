import KudariCore
import MapLibre
import UIKit

/// The drive screen: map, car, next turn, speed, and the controls of a drive.
final class DriveMapViewController: UIViewController {
    private static let drivingZoom = 16.0
    private static let gestures: MLNCameraChangeReason = [
        .gesturePan, .gesturePinch, .gestureRotate, .gestureZoomIn, .gestureZoomOut,
        .gestureOneFingerZoom, .gestureTilt
    ]
    /// How far the 3D view tilts, in degrees.
    private static let tilt: CGFloat = 58
    private static let trailMs = 2_000.0

    private let session = DriveSession.shared
    private let smoother = LiveMotionSmoother()
    private let follow = BehindCarFollow()

    private var mapView: MLNMapView!
    private let lines = MapLines()
    private let scenery = RallyScenery()
    private let signs = ControlSigns()
    private var sceneryMs = 0.0
    private let marker = CarMarkerView()
    private let card = DriveCardView()
    private let guidanceView = GuidanceView()
    private let toast = ToastView()
    private let topShade = TopShade()
    private lazy var searchButton = makeSearchButton()
    private lazy var recenterButton = MapButton("location.fill", label: "Center on my position", hasGlass: false) { [weak self] in self?.recenter() }
    private lazy var voiceButton = MapButton("speaker.2.fill", label: "Voice", hasGlass: false) { [weak self] in self?.nextVoiceMode() }
    private lazy var mapButtons = MapButtons([recenterButton, voiceButton])
    private lazy var settingsButton = ActionButton("Turn on location in Settings") {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    private var displayLink: CADisplayLink?
    private var following = true
    private var hasCentered = false
    private var fingerDown = false
    private var lastTouchMs = 0.0
    private var frames = 0
    private var slowSeconds = 0
    private var framesSinceMs = 0.0
    private var trailDrawnMs = 0.0
    private var shownStyle = ""
    /// The saved map being shown, nil for the one from the internet.
    private var savedTiles: String?
    private var shownRoutes: [Route] = []
    private var shownRoute = -1
    private var pins: [MLNPointAnnotation] = []

    // MARK: Setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setUpMap()
        setUpControls()

        card.onSign = { [weak self] in self?.changeLimit() }
        session.onFix = { [weak self] in self?.receive($0) }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(refresh), name: DriveSession.changed, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: Preferences.changed, object: nil)
        center.addObserver(self, selector: #selector(refresh), name: GarageStore.changed, object: nil)
        center.addObserver(self, selector: #selector(showMessage), name: DriveSession.message, object: nil)
        center.addObserver(self, selector: #selector(showCompleted), name: DriveSession.completed, object: nil)
        center.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(pause), name: UIApplication.didEnterBackgroundNotification, object: nil)
        // The first style is ready before the map has a delegate to tell.
        if let style = mapView.style, !style.layers.isEmpty { styleLoaded(style) }
        refresh()
        // Made again for a new color, it goes straight to where the phone is.
        if let fix = session.fix { receive(fix) }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if UIApplication.shared.applicationState != .background { resume() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // The map needs no frames while another tab is open. The drive itself goes on.
        pause()
    }

    private func setUpMap() {
        shownStyle = styleKey
        mapView = MLNMapView(frame: view.bounds, styleJSON: styleJSON)
        mapView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        mapView.delegate = self
        mapView.automaticallyAdjustsContentInset = false
        mapView.logoView.isHidden = true
        mapView.attributionButtonPosition = .bottomLeft
        mapView.compassViewPosition = .topRight
        mapView.tintColor = Theme.accent
        mapView.setCenter(CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35), zoomLevel: 3, animated: false)
        view.addSubview(mapView)

        marker.isHidden = true
        view.addSubview(marker)

        // Watches for fingers without taking touches away from the map.
        mapView.addGestureRecognizer(TouchWatcher { [weak self] down in
            self?.fingerDown = down
            self?.lastTouchMs = Self.nowMs
        })
        mapView.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(heldMap)))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tappedMap))
        // Two taps zoom in.
        for case let other as UITapGestureRecognizer in mapView.gestureRecognizers ?? [] where other.numberOfTapsRequired > 1 { tap.require(toFail: other) }
        mapView.addGestureRecognizer(tap)
    }

    private func makeSearchButton() -> UIButton {
        let button = ActionButton("Where to?", icon: "magnifyingglass", color: .clear, textColor: .label) { [weak self] in
            self?.openSearch()
        }
        button.contentHorizontalAlignment = .leading
        button.makeGlass()
        return button
    }

    private func setUpControls() {
        recenterButton.isHidden = true
        settingsButton.isHidden = true
        guidanceView.isHidden = true
        view.addSubview(topShade)
        for control in [card, guidanceView, searchButton, mapButtons, settingsButton, toast] as [UIView] {
            control.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(control)
        }
        let safe = view.safeAreaLayoutGuide
        // As wide as the screen in portrait, at the left side in landscape.
        func widths(_ item: UIView) -> [NSLayoutConstraint] {
            let full = item.widthAnchor.constraint(equalTo: safe.widthAnchor, constant: -24)
            full.priority = .defaultHigh
            return [full, item.widthAnchor.constraint(lessThanOrEqualToConstant: 400), item.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12)]
        }
        NSLayoutConstraint.activate(widths(card) + [
            card.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -10),
            guidanceView.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            guidanceView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            searchButton.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            searchButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            mapButtons.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            settingsButton.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            settingsButton.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            toast.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: card.topAnchor, constant: -12),
            toast.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -150)
        ])
        // They all lie on the map and never on each other.
        GlassView.share(in: view, as: "map")
        arrange()
    }

    private lazy var portrait = [
        mapButtons.bottomAnchor.constraint(equalTo: card.topAnchor, constant: -10),
        guidanceView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
        searchButton.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12)
    ]
    private lazy var landscape = [
        mapButtons.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -10),
        guidanceView.leadingAnchor.constraint(equalTo: card.trailingAnchor, constant: 10),
        searchButton.leadingAnchor.constraint(equalTo: card.trailingAnchor, constant: 10),
        card.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor, multiplier: 0.46)
    ]

    private var isWide: Bool { view.bounds.width > view.bounds.height }

    /// In portrait the card is at the bottom, under everything else. In landscape it is at the left,
    /// with the rest beside it.
    private func arrange() {
        let (wanted, other) = isWide ? (landscape, portrait) : (portrait, landscape)
        guard !wanted[0].isActive else { return }
        NSLayoutConstraint.deactivate(other)
        NSLayoutConstraint.activate(wanted)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        arrange()
        topShade.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: view.safeAreaInsets.top > 0 ? view.safeAreaInsets.top + 14 : 0)
        defer { placeCompass() }
        // The car sits low in the part of the map that nothing covers, so most of it is road ahead.
        let safe = view.safeAreaInsets
        let inset: UIEdgeInsets
        if isWide {
            inset = UIEdgeInsets(top: view.bounds.height * 0.45, left: card.frame.maxX, bottom: safe.bottom, right: 0)
        } else {
            let bottom = view.bounds.height - card.frame.minY
            inset = UIEdgeInsets(top: safe.top + max(0, view.bounds.height - bottom - safe.top) * 0.4, left: 0, bottom: bottom, right: 0)
        }
        guard mapView.contentInset != inset else { return }
        mapView.setContentInset(inset, animated: false, completionHandler: nil)
    }

    /// MapLibre moves its compass by the content inset. This puts it back in its corner, under the
    /// search bar or the next turn.
    private func placeCompass() {
        let covered = guidanceView.isHidden ? searchButton.frame.maxY : guidanceView.frame.maxY
        let margins = CGPoint(x: 12, y: covered + 10 - mapView.contentInset.top)
        if mapView.compassViewMargins != margins { mapView.compassViewMargins = margins }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateStyle()
    }

    private var styleJSON: String {
        Preferences.mapLook.styleJSON(dark: traitCollection.userInterfaceStyle == .dark, buildings3D: Preferences.tiltedMap, tiles: savedTiles, places: true)
    }

    private var styleKey: String {
        "\(Preferences.mapLook.rawValue) \(traitCollection.userInterfaceStyle.rawValue) \(Preferences.tiltedMap) \(savedTiles ?? "")"
    }

    private func updateStyle() {
        // Aerial pictures are dark by day too, so the glass on them is as well.
        let style: UIUserInterfaceStyle = Preferences.mapLook == .satellite ? .dark : .unspecified
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
        let saved = OfflineMaps.shared.tiles(at: session.fix?.coordinate)
        // A short moment of internet during a drive doesn't switch maps back and forth.
        savedTiles = session.isOffline || (session.isDriving && saved == savedTiles) ? saved : nil
        let wanted = styleKey
        guard mapView != nil, wanted != shownStyle else { return }
        shownStyle = wanted
        mapView.styleJSON = styleJSON
    }

    // MARK: What the session says

    @objc private func refresh() {
        updateStyle()
        if let style = mapView.style { MapPlaces.show(on: style) }
        if following { tilt(Preferences.tiltedMap) }
        marker.show(GarageStore.shared.showsCarOnMap ? GarageStore.shared.activeCar : nil)
        card.refresh()
        settingsButton.isHidden = !session.isLocationDenied
        if let guidance = session.guidance {
            guidanceView.show(guidance, rally: session.stage != nil || Preferences.voiceStyle == .paceNotes)
        }
        Motion.show(guidanceView, session.guidance != nil)
        if searchButton.isHidden != (session.guidance != nil) {
            Motion.show(searchButton, session.guidance == nil)
            view.setNeedsLayout()
        }
        let mode = Preferences.voiceMode
        let icons: [VoiceMode: String] = [.directions: "speaker.2.fill", .alertsOnly: "exclamationmark.bubble.fill", .off: "speaker.slash.fill"]
        voiceButton.show(icons[mode] ?? "speaker.2.fill", label: "Voice: \(mode.label)")
        showRoutes()
        signs.show(RouteControls.perJunction(session.controls), on: mapView.style)
        showTrail()
    }

    @objc private func showMessage(_ note: Notification) {
        if let text = note.object as? String { toast.show(text) }
    }

    @objc private func showCompleted(_ note: Notification) {
        guard let trip = note.object as? Trip else { return }
        guard view.window != nil, presentedViewController == nil, tabBarController?.presentedViewController == nil else {
            toast.show("Drive saved")
            return
        }
        present(UINavigationController(rootViewController: DriveCompleteViewController(trip)), animated: true)
    }

    private func showRoutes() {
        guard session.routes != shownRoutes || session.selectedRoute != shownRoute || session.routes.isEmpty != pins.isEmpty else { return }
        let isNew = session.routes != shownRoutes
        shownRoutes = session.routes
        shownRoute = session.selectedRoute
        let others = shownRoutes.enumerated().filter { $0.offset != shownRoute }.map { $0.element.points.map { $0.coordinate } }
        let chosen = session.route?.points.map { $0.coordinate } ?? []
        lines.set("route-others", parts: others, color: .systemGray, width: 5, on: mapView)
        lines.set("route-edge", chosen, color: .white, width: 10, on: mapView)
        lines.set("route", chosen, color: UIColor(rgb: 0x2563EB), width: 7, on: mapView)
        showPins(end: chosen.last)
        scenery.showFinish(of: session.route, on: mapView.style)
        if isNew && !session.isDriving && !chosen.isEmpty {
            following = false
            mapButtons.show(recenterButton, hasCentered)
            // The card has just grown to fit the route, and its new inset would stop the camera's move.
            view.setNeedsLayout()
            view.layoutIfNeeded()
            tilt(false)
            // The content inset already keeps the route clear of the card.
            mapView.show(shownRoutes.flatMap { $0.points.map { $0.coordinate } },
                         padding: UIEdgeInsets(
                            // Room for the search bar and for the pin that stands on the finish.
                            top: searchButton.frame.maxY + 45 - mapView.contentInset.top, left: 30, bottom: 30, right: 30
                         ), animated: true)
        } else if isNew && chosen.isEmpty {
            recenter()
        }
    }

    private func showPins(end: CLLocationCoordinate2D?) {
        if !pins.isEmpty { mapView.removeAnnotations(pins) }
        pins = []
        guard let end = end else { return }
        let finish = MLNPointAnnotation()
        finish.coordinate = end
        finish.title = session.destination?.name
        pins = [finish]
        if let stage = session.stage {
            let start = MLNPointAnnotation()
            start.coordinate = CLLocationCoordinate2D(latitude: stage.start.lat, longitude: stage.start.lng)
            start.title = "Stage start"
            pins.append(start)
        }
        mapView.addAnnotations(pins)
    }

    /// The line behind the car. Redrawing it is the heaviest part of the map, so not on every fix.
    private func showTrail() {
        let now = Self.nowMs
        guard now - trailDrawnMs >= Self.trailMs else { return }
        trailDrawnMs = now
        let route = session.isDriving ? session.recorder.path : []
        let path = route.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
        let color = Preferences.trailColor.color
        // Under the line, the line, then what lies on top of it.
        var under = (color: UIColor.white, width: 0.0), line = (color: color, width: 6.0, dash: [Double]()), core = 0.0
        var steps: [[[CLLocationCoordinate2D]]] = []
        switch Preferences.trailStyle {
        case .neon: under = (color.withAlphaComponent(0.28), 13)
        case .speed:
            under = (.white, 8.5)
            line.width = 0
            steps = SpeedSteps.split(route)
        case .dash:
            under = (UIColor.white.withAlphaComponent(0.85), 8.5)
            line.dash = [3.2, 1.8]
        case .dots:
            under = (color.withAlphaComponent(0.25), 4)
            line = (color, 7.5, [0.01, 2.1])
        case .rail:
            line.width = 10
            core = 4
        }
        lines.set("trail-under", under.width > 0 ? path : [], color: under.color, width: under.width, on: mapView)
        lines.set("trail", line.width > 0 ? path : [], color: line.color, width: line.width, dash: line.dash, on: mapView)
        lines.set("trail-core", core > 0 ? path : [], color: .white, width: core, on: mapView)
        for (i, step) in SpeedSteps.colors.enumerated() {
            lines.set("trail-\(i)", parts: steps.isEmpty ? [] : steps[i], color: UIColor(rgb: step), width: 6, on: mapView)
        }
    }

    // MARK: Actions

    /// With words from a link, it searches for them right away.
    func openSearch(for words: String? = nil) {
        let isMoving = !DriveRules.searchAllowed(passenger: false, speedMph: session.speedMph)
        let search = SearchViewController(near: session.fix.map { Stage.Spot(lat: $0.lat, lng: $0.lng) }, handsFree: isMoving) { [weak self] place in
            self?.session.go(to: place)
        }
        if let words = words { search.type(words) }
        present(UINavigationController(rootViewController: search), animated: true)
    }

    private func nextVoiceMode() {
        Preferences.voiceMode = Preferences.voiceMode.next
        toast.show("Voice: \(Preferences.voiceMode.label)")
    }

    private var stageStart: Stage.Spot?

    @objc private func heldMap(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, !session.isDriving else { return }
        let at = press.location(in: mapView)
        let spot = mapView.convert(at, toCoordinateFrom: mapView)
        let here = Stage.Spot(lat: spot.latitude, lng: spot.longitude)
        let menu = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "Drive here", style: .default) { [weak self] _ in
            self?.session.go(to: Place(name: "Dropped pin", lat: here.lat, lng: here.lng))
        })
        menu.addAction(UIAlertAction(title: "Start a stage here", style: .default) { [weak self] _ in
            self?.stageStart = here
            self?.toast.show("Stage start set. Now hold the map where the stage ends.")
        })
        if let start = stageStart {
            menu.addAction(UIAlertAction(title: "End the stage here", style: .default) { [weak self] _ in self?.saveStage(from: start, to: here) })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.sourceView = mapView
        menu.popoverPresentationController?.sourceRect = CGRect(origin: at, size: .zero)
        present(menu, animated: true)
    }

    /// A gas station, a cafe or another place on the map.
    @objc private func tappedMap(_ tap: UITapGestureRecognizer) { showPlace(at: tap.location(in: mapView)) }

    /// False when there is no place to go to.
    @discardableResult
    func showPlace(at: CGPoint) -> Bool {
        guard !session.isDriving, let (place, kind) = MapPlaces.place(at: at, on: mapView) else { return false }
        UISelectionFeedbackGenerator().selectionChanged()
        let away = session.fix.map { Geo.haversineMeters($0.lat, $0.lng, place.lat, place.lng) }
            .map { ", \(UnitFormatter.distance($0, metric: Preferences.metric)) away" } ?? ""
        let menu = UIAlertController(title: place.name, message: kind + away, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "Directions", style: .default) { [weak self] _ in self?.session.go(to: place) })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.sourceView = mapView
        menu.popoverPresentationController?.sourceRect = CGRect(origin: at, size: .zero)
        present(menu, animated: true)
        return true
    }

    private func saveStage(from start: Stage.Spot, to finish: Stage.Spot) {
        guard start.meters(to: finish.lat, finish.lng) > StageTimer.lineMeters * 3 else {
            toast.show("The end is too close to the start.")
            return
        }
        askForText("Name this stage", value: "Stage \(StageStore.shared.stages.count + 1)", button: "Save") { [weak self] name in
            let stage = Stage(name: Trip.plainText(name, max: 60), start: start, finish: finish)
            StageStore.shared.save(stage)
            self?.stageStart = nil
            self?.session.go(to: stage)
        }
    }

    // MARK: Moving map

    private static var nowMs: Double { CACurrentMediaTime() * 1000 }

    private func receive(_ fix: GeoPoint) {
        smoother.onFix(fix, nowMs: Self.nowMs)
        if !hasCentered {
            hasCentered = true
            marker.isHidden = false
            mapView.setCenter(coordinate, zoomLevel: Self.drivingZoom, animated: false)
            if following { tilt(Preferences.tiltedMap) }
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
        if now - sceneryMs >= 1000 {
            sceneryMs = now
            scenery.update(mapView, around: sceneryCenter, nowMs: now)
        }
    }

    /// Ahead of the car, where the tilted camera looks, or the middle of a map that was moved by hand.
    private var sceneryCenter: CLLocationCoordinate2D {
        guard following else { return mapView.centerCoordinate }
        let angle = mapView.direction * .pi / 180, ahead = 110.0
        return CLLocationCoordinate2D(
            latitude: smoother.lat + ahead * cos(angle) / 111_320,
            longitude: smoother.lng + ahead * sin(angle) / (111_320 * max(0.01, cos(smoother.lat * .pi / 180)))
        )
    }

    private func draw() {
        card.show(speedMph: smoother.speedMph)
        if following {
            let heading = follow.moving ? smoother.bearing : mapView.direction
            mapView.setCenter(coordinate, zoomLevel: mapView.zoomLevel, direction: heading, animated: false)
        }
        placeMarker()
    }

    /// Tilts the camera to look ahead, or back to straight down, without changing the zoom.
    private func tilt(_ on: Bool) {
        let camera = mapView.camera
        let pitch = on ? Self.tilt : 0
        guard hasCentered, abs(camera.pitch - pitch) > 1 else { return }
        let (center, zoom, direction) = (mapView.centerCoordinate, mapView.zoomLevel, mapView.direction)
        camera.pitch = pitch
        mapView.setCamera(camera, animated: false)
        mapView.setCenter(center, zoomLevel: zoom, direction: direction, animated: false)
    }

    private func placeMarker() {
        guard hasCentered else { return }
        marker.center = mapView.convert(coordinate, toPointTo: view)
        marker.turn(to: smoother.bearing - mapView.direction)
    }

    /// Lets the driver put a wrong limit right, but not while moving.
    private func changeLimit() {
        guard (session.fix?.speedMph ?? 0) < 4 else { return toast.show("Stop first to change a wrong limit.") }
        let unit = Preferences.unit
        let shown = unit == .mph ? Array(stride(from: 5, through: 85, by: 5)) : Array(stride(from: 10, through: 140, by: 10))
        let now = session.limit?.mph.map { unit.display(mph: Double($0)) }
        let isFixed = session.isLimitFixed
        let options = (isFixed ? ["Use the map's limit"] : []) + shown.map { "\($0) \(unit.label)" }
        let picked = now.flatMap { shown.firstIndex(of: $0) }.map { $0 + (isFixed ? 1 : 0) }
        let list = ChoiceViewController("Speed limit here", options, picked: picked) { [weak self] row in
            let index = row - (isFixed ? 1 : 0)
            self?.session.fixLimit(mph: index < 0 ? nil : unit == .mph ? shown[index] : Int((Double(shown[index]) / 1.609344).rounded()))
            self?.dismiss(animated: true)
        }
        list.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(closeSheet))
        present(UINavigationController(rootViewController: list), animated: true)
    }

    @objc private func closeSheet() { dismiss(animated: true) }

    private func recenter() {
        following = true
        mapButtons.show(recenterButton, false)
        guard hasCentered else { return }
        if mapView.zoomLevel < 13 { mapView.zoomLevel = Self.drivingZoom }
        tilt(Preferences.tiltedMap)
        draw()
    }

    private func countFrame(_ now: Double) {
        if framesSinceMs == 0 { framesSinceMs = now }
        frames += 1
        let elapsed = now - framesSinceMs
        if elapsed >= 1000 {
            let fps = Int((Double(frames) * 1000 / elapsed).rounded())
            card.fps = fps
            easeGlass(fps)
            frames = 0
            framesSinceMs = now
        }
    }

    /// Bent glass is the first thing to go when the phone can't keep the map smooth.
    private func easeGlass(_ fps: Int) {
        #if !targetEnvironment(simulator)
        slowSeconds = fps < 52 ? slowSeconds + 1 : 0
        if slowSeconds >= 6, GlassStyle.isOn, GlassStyle.bend > 0 { GlassStyle.isPlain = true }
        #endif
    }

    @objc private func resume() {
        guard displayLink == nil, isViewLoaded, tabBarController?.selectedViewController === self else { return }
        frames = 0
        framesSinceMs = 0
        trailDrawnMs = 0
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        displayLink = link
        refresh()
    }

    @objc private func pause() {
        displayLink?.invalidate()
        displayLink = nil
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

    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) { styleLoaded(style) }

    private func styleLoaded(_ style: MLNStyle) {
        if style.source(withIdentifier: "rally-scenery") != nil {
            RallyScenery.addPictures(to: style, dark: traitCollection.userInterfaceStyle == .dark)
        }
        MapPlaces.show(on: style)
        lines.redraw(on: style)
        signs.draw(on: style)
        scenery.styleLoaded(style, route: session.route)
    }

    func mapView(_ mapView: MLNMapView, didFailToLoadImage imageName: String) -> UIImage? { MapPlaces.picture(named: imageName) }

    func mapView(_ mapView: MLNMapView, annotationCanShowCallout annotation: MLNAnnotation) -> Bool { true }

    func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
        NSLog("Kudari map: %@", error.localizedDescription)
        toast.show(session.isOffline ? "No saved map here. Drives are still recorded." : "The map didn't load. Check the connection.")
    }

    private func stopFollowing(ifGesture reason: MLNCameraChangeReason) {
        guard !reason.isDisjoint(with: Self.gestures) else { return }
        following = false
        mapButtons.show(recenterButton, hasCentered)
    }
}

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lng) }
}
