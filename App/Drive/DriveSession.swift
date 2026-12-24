import CoreLocation
import KudariCore
import Network
import UIKit

/// Everything about the drive in progress: position, recording, route, stage, speed limit, voice.
/// The screens read it and call it; it posts `changed` when there is something new to show.
/// Main thread only.
final class DriveSession {
    static let shared = DriveSession()
    static let changed = Notification.Name("KudariDriveChanged")
    /// Posted with a short text as its object.
    /// The driver ended a drive and it is saved. The object is the trip.
    static let completed = Notification.Name("KudariDriveCompleted")
    static let message = Notification.Name("KudariDriveMessage")

    private static let checkpointSeconds = 15
    private static let awakeAfterMovingMs: Int64 = 5 * 60_000

    let recorder = DriveRecorder()
    let gMeter = GMeter()

    private(set) var fix: GeoPoint?
    private(set) var accuracyMeters: Double?
    private(set) var isLocationDenied = false
    private(set) var limit: SpeedLimitReading?
    private(set) var isOffline = false
    /// On a phone's hotspot, where internet can cost money.
    private(set) var isOnHotspot = false

    private(set) var destination: Place?
    private(set) var routes: [Route] = []
    private(set) var selectedRoute = 0
    /// The lights and stop signs on the route.
    private(set) var controls: [RouteControl] = []
    private var controlsRoute: Route?
    private(set) var isFindingRoute = false
    private(set) var routeError: String?
    private(set) var follower: RouteFollower?

    private(set) var stage: Stage?
    private(set) var stageTimer: StageTimer?

    /// Called for every fix, for the moving map.
    var onFix: ((GeoPoint) -> Void)?

    private let location = LocationService()
    private let motion = MotionService()
    private let voice = VoiceSpeaker()
    private let planner = VoicePromptPlanner()
    private let autoDrive = AutoDriveDetector()
    private let router = RouteService()
    private let roads = RoadTileStore.shared
    private let limits = SpeedLimitTracker()
    private let connection = NWPathMonitor()
    private var clock: Timer?
    private var openedAt = Date()
    private var lastMovingMs: Int64 = 0
    private var lastCheckpointSecond = 0
    private var wasSpeeding = false
    /// A route was asked for before the first GPS fix.
    private var wantsRoute = false

    var isDriving: Bool { recorder.state != .idle }
    var hasPlan: Bool { destination != nil || stage != nil }
    var speedMph: Double { fix?.speedMph ?? 0 }
    var route: Route? { routes.indices.contains(selectedRoute) ? routes[selectedRoute] : nil }
    var guidance: Guidance? { isDriving ? follower?.guidance : nil }

    private init() {
        limits.fixes = Storage.read([Int64: Int].self, from: DriveSession.limitFixes) ?? [:]
        location.onFix = { [weak self] in self?.receive($0, accuracy: $1) }
        location.onDenied = { [weak self] denied in
            self?.isLocationDenied = denied
            self?.notify()
        }
        connection.pathUpdateHandler = { [weak self] path in
            self?.isOnHotspot = path.isExpensive
            self?.connectionChanged(online: path.status == .satisfied)
        }
        connection.start(queue: .main)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(opened), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(closed), name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(closing), name: UIApplication.willTerminateNotification, object: nil)
        center.addObserver(self, selector: #selector(lowMemory), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        center.addObserver(self, selector: #selector(preferencesChanged), name: Preferences.changed, object: nil)
    }

    // MARK: App state

    /// What keeps the app from working fully right now, in a few words.
    var notice: String? {
        if isLocationDenied { return nil }
        if fix == nil && Date().timeIntervalSince(openedAt) > 5 {
            return "Finding GPS. This can take a few minutes under open sky."
        }
        return isOffline ? "Offline. Recording works, but search and new routes need internet." : nil
    }

    private func connectionChanged(online: Bool) {
        let cameBack = online && isOffline
        defer { if cameBack { RoadBookStore.shared.update() } }
        isOffline = !online
        // A route that couldn't load, or is still missing the car, gets another try.
        if cameBack && !isFindingRoute && destination != nil && (routes.isEmpty || follower?.isOffRoute == true) {
            findRoute(isReroute: !routes.isEmpty)
        }
        notify()
    }

    @objc func opened() {
        guard Preferences.isSetUp else { return }
        openedAt = Date()
        location.start()
        guard clock == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    @objc private func closed() {
        UIApplication.shared.isIdleTimerDisabled = false
        // Only a recording drive needs GPS with the screen off.
        guard recorder.state != .recording else { return }
        location.stop()
        clock?.invalidate()
        clock = nil
        autoDrive.reset()
    }

    @objc private func closing() { checkpoint() }
    @objc private func lowMemory() { roads.clearMemory() }

    @objc private func preferencesChanged() {
        if !Preferences.voiceMode.speaksDirections { voice.stop() }
        notify()
    }

    private func notify() { NotificationCenter.default.post(name: DriveSession.changed, object: nil) }

    func say(_ text: String) { NotificationCenter.default.post(name: DriveSession.message, object: text) }

    // MARK: Every fix, every second

    private func receive(_ new: GeoPoint, accuracy: Double) {
        let moved = fix.map { Geo.haversineMeters($0.lat, $0.lng, new.lat, new.lng) } ?? 0
        fix = new
        accuracyMeters = accuracy
        if new.speedMph > DriveRules.movingMph { lastMovingMs = Clock.nowMs }

        gMeter.onFix(new)
        // The route first, because the speed limit looks at the road ahead on it.
        followRoute(new, accuracy)
        updateLimit(new, accuracy)
        recorder.limit = limit?.active
        recorder.onFix(new, accuracyMeters: accuracy)
        if recorder.state == .recording { recorder.onG(lateral: gMeter.lateral, longitudinal: gMeter.longitudinal) }
        timeStage(new)
        warnAboutSpeed()
        recorder.tick(nowMs: Clock.nowMs)

        if Preferences.autoDrive {
            let action = autoDrive.onFix(
                speedMph: new.speedMph, movedMeters: moved < 500 ? moved : 0,
                recording: recorder.state == .recording, paused: recorder.state == .paused, nowMs: Clock.nowMs
            )
            if action == .start { startDrive(auto: true) }
            if action == .stop { stopDrive(auto: true) }
        }
        if wantsRoute { findRoute() }
        onFix?(new)
        notify()
    }

    private func tick() {
        recorder.tick(nowMs: Clock.nowMs)
        let second = recorder.elapsedSeconds(nowMs: Clock.nowMs)
        if recorder.state == .recording && second - lastCheckpointSecond >= DriveSession.checkpointSeconds {
            lastCheckpointSecond = second
            checkpoint()
        }
        if UIApplication.shared.applicationState == .active {
            let recentlyMoving = lastMovingMs > 0 && Clock.nowMs - lastMovingMs <= DriveSession.awakeAfterMovingMs
            UIApplication.shared.isIdleTimerDisabled = isDriving || hasPlan || recentlyMoving
        }
        notify()
    }

    private static let limitFixes = Storage.folder("Roads").appendingPathComponent("limit-fixes.json")

    /// Changes the limit of the road the car is on for every later drive. With nil, the map's counts again.
    func fixLimit(mph: Int?) {
        guard let fix = fix, limits.fix(mph: mph, tiles: roads.tiles(around: fix.lat, fix.lng)) else { return }
        do { try Storage.write(limits.fixes, to: DriveSession.limitFixes) } catch { say("The limit couldn't be saved. Is the phone full?") }
        updateLimit(fix, 10)
        recorder.limit = limit?.active
        notify()
    }

    var isLimitFixed: Bool { limits.isFixed }

    private func updateLimit(_ fix: GeoPoint, _ accuracy: Double) {
        let here = roads.tiles(around: fix.lat, fix.lng)
        limit = limits.onFix(fix, accuracyMeters: accuracy, tiles: here, nowMs: Clock.nowMs)
        // Load the roads a kilometer ahead too, so they are ready when the car gets there.
        if let ahead = pointAhead(of: fix, meters: 1200) { _ = roads.tiles(around: ahead.lat, ahead.lng) }
    }

    private func pointAhead(of fix: GeoPoint, meters: Double) -> GeoPoint? {
        guard fix.speedMph >= 4 else { return nil }
        if let follower = follower, !follower.isOffRoute, let along = follower.alongMeters {
            return follower.tracker.point(at: along + meters)
        }
        guard fix.bearing > 0 else { return nil }
        let angle = fix.bearing * .pi / 180
        return GeoPoint(
            lat: fix.lat + meters * cos(angle) / 111_320,
            lng: fix.lng + meters * sin(angle) / (111_320 * max(0.01, cos(fix.lat * .pi / 180)))
        )
    }

    private func warnAboutSpeed() {
        defer { wasSpeeding = recorder.isSpeeding }
        guard recorder.isSpeeding, !wasSpeeding, Preferences.speedAlert, let mph = limit?.mph else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        if Preferences.voiceMode.speaksAlerts {
            voice.speak("Over the limit. It's \(Preferences.unit.display(mph: Double(mph))) here.", rally: false)
        }
    }

    // MARK: Recording

    func startDrive(auto: Bool = false) {
        guard recorder.state == .idle else { return }
        autoDrive.reset()
        planner.reset()
        lastCheckpointSecond = 0
        recorder.start(nowMs: Clock.nowMs, at: fix)
        location.inBackground = true
        motion.start { [weak self] gravity, acceleration in
            guard let self = self else { return }
            self.gMeter.onMotion(gravity: gravity, userAcceleration: acceleration, speedMph: self.speedMph)
            self.recorder.onG(lateral: self.gMeter.lateral, longitudinal: self.gMeter.longitudinal)
        }
        startFollowing()
        if auto { say("Drive started by itself") }
        notify()
    }

    func pauseDrive() {
        recorder.pause(nowMs: Clock.nowMs)
        checkpoint()
        notify()
    }

    func resumeDrive() {
        recorder.resume(nowMs: Clock.nowMs)
        notify()
    }

    /// Ends the drive, saves it and ends the route with it.
    func stopDrive(auto: Bool = false) {
        guard isDriving else { return }
        if !auto { autoDrive.onManualStop(speedMph: speedMph) }
        let id = recorder.tripId
        let trip = recorder.finish(title: title, destination: destination?.name ?? "", nowMs: Clock.nowMs)
        motion.stop()
        voice.stop()
        location.inBackground = false
        clearPlan()
        if UIApplication.shared.applicationState == .background { closed() }

        guard let finished = trip else {
            // A checkpoint may already have written the start of it.
            TripStore.shared.delete(id)
            say("Drive too short to save")
            return
        }
        save(finished, auto: auto)
    }

    private func save(_ finished: Trip, auto: Bool, retry: Bool = true) {
        var trip = finished
        trip.vehicleId = GarageStore.shared.activeCar?.id ?? ""
        TripStore.shared.save(trip) { saved in
            if saved {
                // The page after a drive says it all. Without it, a message does.
                if !auto && UIApplication.shared.applicationState == .active {
                    NotificationCenter.default.post(name: DriveSession.completed, object: trip)
                } else {
                    self.sayEarned(trip, auto ? "Parked: drive ended and saved" : "Drive saved")
                }
            } else if retry {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.save(trip, auto: auto, retry: false) }
            } else {
                self.say("This drive couldn't be saved. Is the phone full?")
            }
        }
    }

    /// Says that the drive was saved, with the XP it earned its car.
    private func sayEarned(_ trip: Trip, _ message: String) {
        guard !trip.vehicleId.isEmpty else {
            say(message)
            return
        }
        GarageStore.shared.reward(for: trip.id) { reward in
            var text = message
            if let reward = reward {
                text += ". +\(reward.xp.total) XP"
                if let rank = reward.newRank {
                    text += ". New rank: \(rank.label)!"
                } else if reward.leveledUp {
                    text += ". Level \(reward.after.level)!"
                }
            }
            self.say(text)
        }
    }

    private var title: String {
        if let stage = stage { return "Stage: \(stage.name)" }
        if let place = destination { return "Drive to \(place.name)" }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "MMM d, h:mm a"
        return "Drive, " + format.string(from: Date())
    }

    /// Saves the drive so far, so a crash loses at most a few seconds.
    private func checkpoint() {
        guard isDriving else { return }
        var trip = recorder.trip(title: title + " (unfinished)", destination: destination?.name ?? "", nowMs: Clock.nowMs)
        trip.vehicleId = GarageStore.shared.activeCar?.id ?? ""
        guard !DriveRules.tooShortToSave(seconds: trip.durationSeconds, meters: trip.distanceMeters) else { return }
        TripStore.shared.save(trip)
    }

    // MARK: Route

    func go(to place: Place) {
        clearPlan()
        destination = place
        PlaceStore.shared.addRecent(place)
        findRoute()
    }

    func go(to stage: Stage) {
        clearPlan()
        self.stage = stage
        stageTimer = StageTimer(stage)
        destination = Place(name: stage.name, lat: stage.finish.lat, lng: stage.finish.lng)
        findRoute()
    }

    func selectRoute(_ index: Int) {
        guard routes.indices.contains(index) else { return }
        selectedRoute = index
        loadControls()
        if isDriving { startFollowing() }
        notify()
    }

    func clearPlan() {
        router.cancel()
        destination = nil
        stage = nil
        stageTimer = nil
        routes = []
        selectedRoute = 0
        loadControls()
        follower = nil
        isFindingRoute = false
        routeError = nil
        wantsRoute = false
        planner.reset()
        notify()
    }

    func retryRoute() { findRoute() }

    private func findRoute(isReroute: Bool = false) {
        guard let destination = destination else { return }
        guard let here = fix else {
            wantsRoute = true
            routeError = "Waiting for GPS…"
            notify()
            return
        }
        wantsRoute = false
        isFindingRoute = true
        routeError = nil
        notify()

        let stops = [Stage.Spot(lat: here.lat, lng: here.lng)] + stageStops(from: here)
            + [Stage.Spot(lat: destination.lat, lng: destination.lng)]
        router.find(stops, avoidTolls: Preferences.avoidTolls) { answer in
            self.isFindingRoute = false
            if let answer = answer {
                self.routes = answer.routes
                self.selectedRoute = 0
                self.loadControls()
                if self.isDriving { self.startFollowing() }
                if answer.tollsUnavoidable && !isReroute { self.say("No way there without a toll road") }
            } else if !isReroute {
                self.routeError = self.isOffline
                    ? "Offline. The route loads when there's internet."
                    : "Couldn't find a route. Check the connection and try again."
            }
            self.notify()
        }
    }

    /// The stage's start line and way points that are still ahead of the car.
    private func stageStops(from here: GeoPoint) -> [Stage.Spot] {
        guard let stage = stage else { return [] }
        if stageTimer?.startedAtMs == nil {
            return (stage.start.meters(to: here.lat, here.lng) > 60 ? [stage.start] : []) + stage.via
        }
        // Mid-stage: carry on from the way point after the nearest one.
        let distances = stage.via.map { $0.meters(to: here.lat, here.lng) }
        guard let nearest = distances.indices.min(by: { distances[$0] < distances[$1] }) else { return [] }
        return Array(stage.via.dropFirst(nearest + 1))
    }

    /// Looks up the lights and stop signs on the route, for the map and the spoken turns.
    private func loadControls() {
        guard route != controlsRoute else { return }
        controlsRoute = route
        controls = []
        if let route = route { askForControls(route, waits: [15, 60]) }
    }

    private func askForControls(_ route: Route, waits: [Double]) {
        guard let query = RouteControls.query(route.points) else { return }
        roads.ask(query, read: { RouteControls.parse($0, along: route.points) }, then: { [weak self] found in
            guard let self = self, self.controlsRoute == route else { return }
            guard let found = found else {
                // The free map servers are often busy for a moment.
                guard let wait = waits.first else { return }
                return DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                    if self?.controlsRoute == route { self?.askForControls(route, waits: Array(waits.dropFirst())) }
                }
            }
            self.controls = found
            self.follower?.tracker.controls = found
            self.notify()
        })
    }

    private func startFollowing() {
        guard let route = route else {
            follower = nil
            return
        }
        follower = RouteFollower(route: route, stageCorners: stage != nil, reroutedAtMs: fix?.timestampMs ?? 0)
        follower?.tracker.controls = controls
        if let fix = fix { followRoute(fix, accuracyMeters ?? 10) }
    }

    private func followRoute(_ fix: GeoPoint, _ accuracy: Double) {
        guard isDriving, let follower = follower else { return }
        let needsNewRoute = follower.onFix(fix, accuracyMeters: accuracy)

        let rally = stage != nil || Preferences.voiceStyle == .paceNotes
        // The planner also runs while muted, so turning the voice on doesn't replay a past corner.
        let phrase = planner.next(
            follower.guidance, speedMph: fix.speedMph, metric: Preferences.metric, rally: rally,
            timing: Preferences.calloutTiming, nowMs: Clock.nowMs
        )
        if let phrase = phrase, Preferences.voiceMode.speaksDirections { voice.speak(phrase, rally: rally) }

        if follower.hasArrived && stage == nil {
            say("You have arrived")
            clearPlan()
        } else if needsNewRoute && !isFindingRoute {
            findRoute(isReroute: true)
        }
    }

    // MARK: Stage

    private func timeStage(_ fix: GeoPoint) {
        guard isDriving, let timer = stageTimer, let event = timer.onFix(fix, limit: limit?.active) else { return }
        let speaks = Preferences.voiceMode.speaksDirections
        switch event {
        case .started:
            if speaks { voice.speak("Go!", rally: true) }
        case .overLimit:
            say(Preferences.timeStagesOverLimit
                ? "Over the posted limit. Slow down."
                : "Over the posted limit: this run will finish without a time.")
        case .finished(let run):
            finishStage(run, speaks: speaks)
        }
    }

    private func finishStage(_ run: StageTimer.Run, speaks: Bool) {
        guard var saved = stage else { return }
        clearPlan()
        guard !run.overLimit || Preferences.timeStagesOverLimit else {
            say("Stage finished but not timed: you went over the posted limit.")
            return
        }
        let before = saved.bestMs
        let isBest = saved.record(run)
        // Only stages that are still in the list keep their runs.
        if StageStore.shared.stage(saved.id) != nil { StageStore.shared.save(saved) }
        var text = "Stage time \(StageTimer.format(run.timeMs))"
        if let before = before {
            let gap = StageTimer.format(abs(run.timeMs - before))
            text += isBest ? ". New best by \(gap)!" : " (+\(gap) on your best)"
        }
        say(text)
        if speaks { voice.speak("Stage time \(StageTimer.spoken(run.timeMs)).", rally: true) }
    }

    func testVoice() {
        let rally = Preferences.voiceStyle == .paceNotes
        voice.speak(rally ? "150, 4 left into square right." : "In half a mile, turn left onto Main Street.", rally: rally)
    }
}
