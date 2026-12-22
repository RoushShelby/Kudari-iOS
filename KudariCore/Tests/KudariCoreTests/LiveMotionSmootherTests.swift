import XCTest
@testable import KudariCore

/// The Android app's LiveMotionSmootherTest, case for case.
final class LiveMotionSmootherTests: XCTestCase {
    @discardableResult
    private func runFrames(_ s: LiveMotionSmoother, from: Double, to: Double, frame: Double = 16) -> Double {
        var t = from
        while t < to {
            t += frame
            s.step(nowMs: t)
        }
        return t
    }

    func testFirstFixSnapsImmediately() {
        let s = LiveMotionSmoother()
        s.onFix(GeoPoint(lat: 40, lng: -75, bearing: 90), nowMs: 1_000)
        XCTAssertEqual(s.lat, 40, accuracy: 1e-9)
        XCTAssertEqual(s.lng, -75, accuracy: 1e-9)
    }

    func testMarkerKeepsMovingBetweenFixes() {
        let s = LiveMotionSmoother()
        s.onFix(GeoPoint(lat: 40, lng: -75, speedMph: 45, bearing: 0.0001), nowMs: 0)
        s.step(nowMs: 0)
        var previous = s.lat
        for frame in 1...60 {
            s.step(nowMs: Double(frame) * 16)
            if frame > 1 { XCTAssertGreaterThan(s.lat, previous) }
            previous = s.lat
        }
        let travelled = Geo.haversineMeters(40, -75, s.lat, s.lng)
        XCTAssertTrue((8.0...21.0).contains(travelled), "moved \(travelled) m")
    }

    func testNextFixIsBlendedWithoutJump() {
        let s = LiveMotionSmoother()
        s.onFix(GeoPoint(lat: 40, lng: -75, speedMph: 45, bearing: 0.0001), nowMs: 0)
        var t = runFrames(s, from: 0, to: 1_000)
        let before = s.lat
        s.onFix(GeoPoint(lat: 40 + 20 / 111_320, lng: -75, speedMph: 45, bearing: 0.0001), nowMs: t)
        t += 16
        s.step(nowMs: t)
        XCTAssertLessThan(Geo.haversineMeters(before, -75, s.lat, s.lng), 3)
    }

    func testSpeedEasesTowardTarget() {
        let s = LiveMotionSmoother()
        s.onFix(GeoPoint(lat: 40, lng: -75, speedMph: 30, bearing: 10), nowMs: 0)
        s.onFix(GeoPoint(lat: 40.0001, lng: -75, speedMph: 40, bearing: 10), nowMs: 1)
        s.step(nowMs: 1)
        s.step(nowMs: 200)
        XCTAssertTrue(s.speedMph > 30 && s.speedMph < 40)
        runFrames(s, from: 200, to: 3_000)
        XCTAssertEqual(s.speedMph, 40, accuracy: 0.05)
    }

    func testBearingTakesShortestPathAcrossNorth() {
        let s = LiveMotionSmoother()
        s.onFix(GeoPoint(lat: 40, lng: -75, speedMph: 20, bearing: 350), nowMs: 0)
        s.onFix(GeoPoint(lat: 40.0001, lng: -75, speedMph: 20, bearing: 10), nowMs: 1)
        s.step(nowMs: 1)
        s.step(nowMs: 100)
        XCTAssertTrue(s.bearing > 345 || s.bearing < 15)
    }

    func testSettlesWhenStationary() {
        let s = LiveMotionSmoother()
        s.onFix(GeoPoint(lat: 40, lng: -75), nowMs: 0)
        runFrames(s, from: 0, to: 5_000)
        XCTAssertFalse(s.step(nowMs: 5_024))
    }

    func testLargeJumpSnaps() {
        let s = LiveMotionSmoother()
        s.onFix(GeoPoint(lat: 40, lng: -75), nowMs: 0)
        s.onFix(GeoPoint(lat: 40.1, lng: -75), nowMs: 1_000)
        XCTAssertEqual(s.lat, 40.1, accuracy: 1e-9)
    }

    func testTravelHeadingIgnoresBearingNoiseWhileStopped() throws {
        let s = LiveMotionSmoother()
        XCTAssertNil(s.travelBearing)
        s.onFix(GeoPoint(lat: 40, lng: -75, speedMph: 30, bearing: 270), nowMs: 0)
        XCTAssertEqual(try XCTUnwrap(s.travelBearing), 270, accuracy: 1e-6)
        s.onFix(GeoPoint(lat: 40, lng: -75.0001, speedMph: 0.5, bearing: 35), nowMs: 1_000)
        XCTAssertEqual(try XCTUnwrap(s.travelBearing), 270, accuracy: 1e-6)
        runFrames(s, from: 1_000, to: 1_960)
        XCTAssertTrue(s.bearing > 260 && s.bearing < 280)
        s.reset()
        XCTAssertEqual(try XCTUnwrap(s.travelBearing), 270, accuracy: 1e-6)
    }
}
