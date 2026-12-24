import XCTest
@testable import KudariCore

final class DriveRecordingTests: XCTestCase {
    // MARK: Auto start and stop

    private func feed(
        _ d: AutoDriveDetector, _ mph: Double, seconds: Int, recording: Bool, from: Int64, paused: Bool = false
    ) -> (AutoDriveDetector.Action, Int64) {
        var t = from
        var last = AutoDriveDetector.Action.none
        for _ in 0..<seconds {
            t += 1000
            let action = d.onFix(speedMph: mph, movedMeters: mph * 0.44704, recording: recording, paused: paused, nowMs: t)
            if action != .none { last = action }
        }
        return (last, t)
    }

    func testStartsAfterSustainedDrivingButNotWalking() {
        XCTAssertEqual(feed(AutoDriveDetector(), 30, seconds: 25, recording: false, from: 0).0, .start)
        XCTAssertEqual(feed(AutoDriveDetector(), 4, seconds: 300, recording: false, from: 0).0, .none)
    }

    func testStopsAfterFiveMinutesParkedButNotAtALight() {
        let d = AutoDriveDetector()
        let (light, t) = feed(d, 0, seconds: 90, recording: true, from: 0)
        XCTAssertEqual(light, .none)
        let (_, t2) = feed(d, 25, seconds: 10, recording: true, from: t)
        XCTAssertEqual(feed(d, 0, seconds: 301, recording: true, from: t2).0, .stop)
    }

    func testPausedDrivesAreNeverEnded() {
        XCTAssertEqual(feed(AutoDriveDetector(), 0, seconds: 900, recording: false, from: 0, paused: true).0, .none)
    }

    func testManualStopWhileMovingWaitsForAStop() {
        let d = AutoDriveDetector()
        d.onManualStop(speedMph: 30)
        let (first, t) = feed(d, 30, seconds: 60, recording: false, from: 0)
        XCTAssertEqual(first, .none)
        _ = feed(d, 0, seconds: 2, recording: false, from: t)
        XCTAssertEqual(feed(d, 30, seconds: 25, recording: false, from: t + 2000).0, .start)
    }

    // MARK: Recorder

    /// Drives north at a steady speed, one fix a second.
    private func drive(_ r: DriveRecorder, mph: Double, seconds: Int, from: Int64, lat: Double) -> (Int64, Double) {
        var now = from
        var lat = lat
        for _ in 0..<seconds {
            now += 1000
            lat += mph * 0.44704 / 111_195
            r.onFix(GeoPoint(lat: lat, lng: -97.8, speedMph: mph, bearing: 1, timestampMs: now), accuracyMeters: 5)
            r.tick(nowMs: now)
        }
        return (now, lat)
    }

    func testLostGpsDoesNotTiltTheAverageOrTheTimeOverTheLimit() throws {
        let r = DriveRecorder()
        r.start(nowMs: 0, at: GeoPoint(lat: 30, lng: -97.8))
        r.limit = ActiveLimit(mph: 30, known: true)
        var (now, _) = drive(r, mph: 45, seconds: 30, from: 0, lat: 30)
        for _ in 0..<30 {
            now += 1000
            r.tick(nowMs: now)
        }
        let trip = try XCTUnwrap(r.finish(title: "Test", nowMs: now))
        XCTAssertEqual(trip.avgSpeedMph, 22.5, accuracy: 0.1)
        XCTAssertEqual(trip.speedingDurationSeconds, 34)
    }

    func testRecordsDistanceSpeedAndSamples() throws {
        let r = DriveRecorder()
        r.start(nowMs: 0, at: GeoPoint(lat: 30, lng: -97.8))
        let (now, _) = drive(r, mph: 45, seconds: 60, from: 0, lat: 30)
        let trip = try XCTUnwrap(r.finish(title: "Test", nowMs: now))
        XCTAssertEqual(trip.distanceMeters, 45 * 0.44704 * 60, accuracy: 5)
        XCTAssertEqual(trip.durationSeconds, 60)
        XCTAssertEqual(trip.avgSpeedMph, 45, accuracy: 0.01)
        XCTAssertEqual(trip.speedSamples.count, 60)
        XCTAssertEqual(trip.routePoints.count, 61)
        XCTAssertEqual(trip.id, r.tripId)
        XCTAssertEqual(r.state, .idle)
    }

    func testPauseStopsTheClockAndTheDistance() {
        let r = DriveRecorder()
        r.start(nowMs: 0, at: GeoPoint(lat: 30, lng: -97.8))
        let (now, lat) = drive(r, mph: 30, seconds: 30, from: 0, lat: 30)
        let before = r.distanceMeters
        r.pause(nowMs: now)
        let (later, farther) = drive(r, mph: 30, seconds: 100, from: now, lat: lat)
        XCTAssertEqual(r.distanceMeters, before)
        XCTAssertEqual(r.elapsedSeconds(nowMs: later), 30)
        r.resume(nowMs: later)
        _ = drive(r, mph: 30, seconds: 10, from: later, lat: farther)
        XCTAssertEqual(r.elapsedSeconds(nowMs: later + 10_000), 40)
        XCTAssertEqual(r.distanceMeters, before + 9 * 30 * 0.44704, accuracy: 2)
    }

    func testShortDrivesAreNotKept() {
        let r = DriveRecorder()
        r.start(nowMs: 0, at: nil)
        XCTAssertNil(r.finish(title: "Test", nowMs: 60_000))
        XCTAssertNil(r.finish(title: "Test", nowMs: 60_000))
    }

    func testJitterJumpsAndVagueFixesAddNoDistance() {
        let r = DriveRecorder()
        r.start(nowMs: 0, at: GeoPoint(lat: 30, lng: -97.8))
        r.onFix(GeoPoint(lat: 30.000005, lng: -97.8), accuracyMeters: 5)
        r.onFix(GeoPoint(lat: 30.1, lng: -97.8), accuracyMeters: 5)
        r.onFix(GeoPoint(lat: 30.101, lng: -97.8), accuracyMeters: 900)
        XCTAssertEqual(r.distanceMeters, 0)
    }

    func testSpeedingNeedsAKnownLimitAndTwoFixes() {
        let r = DriveRecorder()
        r.start(nowMs: 0, at: nil)
        r.limit = ActiveLimit(mph: 30, known: false)
        let (now, lat) = drive(r, mph: 50, seconds: 20, from: 0, lat: 30)
        XCTAssertEqual(r.violations, 0)
        r.limit = ActiveLimit(mph: 45, known: true)
        let (t2, lat2) = drive(r, mph: 50, seconds: 10, from: now, lat: lat)
        XCTAssertEqual(r.violations, 1)
        XCTAssertEqual(r.maxExcessMph, 5, accuracy: 0.01)
        XCTAssertEqual(r.speedingSeconds, 9)
        let (t3, lat3) = drive(r, mph: 46, seconds: 5, from: t2, lat: lat2)
        XCTAssertFalse(r.isSpeeding)
        _ = drive(r, mph: 50, seconds: 5, from: t3, lat: lat3)
        XCTAssertEqual(r.violations, 2)
    }

    func testALateTimerDoesNotLoseTime() {
        let r = DriveRecorder()
        r.start(nowMs: 0, at: nil)
        r.tick(nowMs: 1000)
        r.tick(nowMs: 8400)
        r.tick(nowMs: 8900)
        XCTAssertEqual(r.samples.map { $0.t }, [1, 8])
    }

    // MARK: G meter

    private func settle(_ meter: GMeter, gravity: Vector3, acceleration: Vector3) {
        for _ in 0..<40 {
            meter.onMotion(gravity: gravity, userAcceleration: acceleration, speedMph: 40)
        }
    }

    func testBrakingAndTurningReadTheSameInEveryMount() {
        // iOS reports the reverse of the phone's real acceleration.
        // Upright: braking pushes the phone toward the driver, out of the screen (+z).
        let upright = GMeter()
        settle(upright, gravity: Vector3(0, -1, 0), acceleration: Vector3(0, 0, -0.5))
        XCTAssertEqual(upright.longitudinal, -0.5, accuracy: 0.01)
        XCTAssertEqual(upright.lateral, 0, accuracy: 0.01)
        // Turning right pushes the car to the right.
        settle(upright, gravity: Vector3(0, -1, 0), acceleration: Vector3(-0.4, 0, 0))
        XCTAssertEqual(upright.lateral, 0.4, accuracy: 0.01)

        // On its side with the home button on the right: the phone's bottom points right.
        let sideways = GMeter()
        settle(sideways, gravity: Vector3(-1, 0, 0), acceleration: Vector3(0, 0.4, 0))
        XCTAssertEqual(sideways.lateral, 0.4, accuracy: 0.01)

        // Flat, top edge ahead.
        let flat = GMeter()
        settle(flat, gravity: Vector3(0, 0, -1), acceleration: Vector3(-0.3, -0.2, 0))
        XCTAssertEqual(flat.lateral, 0.3, accuracy: 0.01)
        XCTAssertEqual(flat.longitudinal, 0.2, accuracy: 0.01)
    }

    func testAStandingCarReadsZero() {
        let meter = GMeter()
        meter.onMotion(gravity: Vector3(0, -1, 0), userAcceleration: Vector3(1, 1, 1), speedMph: 0)
        XCTAssertEqual(meter.lateral, 0)
        XCTAssertEqual(meter.longitudinal, 0)
    }

    func testGpsAloneGivesG() {
        let meter = GMeter()
        meter.onFix(GeoPoint(lat: 30, lng: -97, speedMph: 40, bearing: 350, timestampMs: 0))
        meter.onFix(GeoPoint(lat: 30, lng: -97, speedMph: 30, bearing: 10, timestampMs: 1000))
        XCTAssertLessThan(meter.longitudinal, -0.4)
        XCTAssertGreaterThan(meter.lateral, 0.4)
    }

    // MARK: Saving

    func testReadsAnAndroidBackup() throws {
        let json = """
        {"app":"Kudari","version":1,"exportedAtMs":5,"preferences":{"mapStyle":"RALLY","useMetricUnits":true},
         "trips":[
          {"id":"trip_ab12","userId":"","title":"Drive — Dec 20, 4:12 PM","distanceMeters":1234.5,"durationSeconds":90,
           "maxSpeedMph":61,"avgSpeedMph":40.2,"speedLimitViolations":2,"lineColorKey":"MINT",
           "speedSamples":[{"t":1,"speed":30.5,"limit":45,"accel":0.4,"latG":0.01,"lonG":-0.02},
                           {"t":2,"speed":31,"limit":30,"accel":0,"latG":0,"lonG":0,"limitKnown":false}],
           "routePoints":[{"lat":30.5,"lng":-97.8,"speed":30.5}],"createdAtMs":1766000000000,"updatedAtMs":1766000090000},
          {"title":"no id"},
          {"id":"../../escape","title":"bad id"}]}
        """
        let backup = try XCTUnwrap(TripBackup.read(Data(json.utf8)))
        XCTAssertEqual(backup.trips.count, 1)
        XCTAssertEqual(backup.skipped, 2)
        let trip = backup.trips[0]
        XCTAssertEqual(trip.createdAtMs, 1_766_000_000_000)
        XCTAssertEqual(trip.speedSamples.map { $0.limitKnown }, [true, false])
        XCTAssertEqual(trip.lineColorKey, "MINT")

        let again = try JSONEncoder().encode(TripBackup(trips: backup.trips, exportedAtMs: 7))
        XCTAssertEqual(TripBackup.read(again)?.trips, backup.trips)
        XCTAssertNil(TripBackup.read(Data("{}".utf8)))
        XCTAssertNil(TripBackup.read(Data("junk".utf8)))
    }

    func testUnits() {
        XCTAssertEqual(UnitFormatter.distance(1609.344, metric: false), "1.00 mi")
        XCTAssertEqual(UnitFormatter.distance(100, metric: false), "328 ft")
        XCTAssertEqual(UnitFormatter.distance(1500, metric: true), "1.50 km")
        XCTAssertEqual(UnitFormatter.duration(3661), "1:01:01")
        XCTAssertEqual(UnitFormatter.duration(61), "01:01")
        XCTAssertEqual(UnitFormatter.speed(mph: 60, metric: true), "97 km/h")
        XCTAssertEqual(Trip.plainText("a <b>\n c", max: 50), "a b c")
        XCTAssertEqual(Trip.thin(Array(0..<100), max: 5), [0, 25, 50, 74, 99])
    }
}
