import XCTest
@testable import KudariCore

final class DriveViewTests: XCTestCase {
    func testDrivingViewTurnsOnWhenMovingAndHoldsThroughAStop() {
        let f = BehindCarFollow(releaseAfterStoppedMs: 120_000)
        XCTAssertFalse(f.onSpeed(4, nowMs: 0))
        XCTAssertTrue(f.onSpeed(25, nowMs: 1_000))
        XCTAssertTrue(f.onSpeed(0, nowMs: 2_000))
        XCTAssertTrue(f.onSpeed(0, nowMs: 100_000))
        XCTAssertTrue(f.onSpeed(12, nowMs: 110_000))
        XCTAssertTrue(f.onSpeed(0, nowMs: 120_000))
        XCTAssertTrue(f.onSpeed(0, nowMs: 239_000))
        XCTAssertFalse(f.onSpeed(0, nowMs: 240_000))
    }

    func testAutoRecenterWaitsForThreeIdleSeconds() {
        func check(following: Bool = false, behindCar: Bool = true, fingerDown: Bool = false, now: Double = 3_000) -> Bool {
            BehindCarFollow.shouldAutoRecenter(
                following: following, behindCar: behindCar, hasLocation: true,
                fingerDown: fingerDown, lastTouchMs: 0, nowMs: now
            )
        }
        XCTAssertTrue(check())
        XCTAssertFalse(check(now: 2_999))
        XCTAssertFalse(check(following: true))
        XCTAssertFalse(check(behindCar: false))
        XCTAssertFalse(check(fingerDown: true, now: 60_000))
    }

    func testSpeedometerUnits() {
        XCTAssertEqual(SpeedUnit.mph.display(mph: 59.6), 60)
        XCTAssertEqual(SpeedUnit.kmh.display(mph: 60), 97)
        XCTAssertEqual(SpeedUnit.mph.display(mph: -1), 0)
    }

    func testMapStylesAreValidJSON() throws {
        for theme in [MapTheme.light, .dark] {
            let object = try JSONSerialization.jsonObject(with: Data(theme.styleJSON.utf8))
            let style = try XCTUnwrap(object as? [String: Any])
            XCTAssertEqual((style["layers"] as? [Any])?.isEmpty, false)
        }
    }
}

final class MapLookTests: XCTestCase {
    func testEveryLookIsAValidStyle() throws {
        for look in MapLook.allCases {
            for dark in [true, false] {
                let json = try JSONSerialization.jsonObject(with: Data(look.styleJSON(dark: dark).utf8)) as? [String: Any]
                XCTAssertEqual(json?["version"] as? Int, 8, look.label)
                XCTAssertFalse((json?["layers"] as? [Any] ?? []).isEmpty)
            }
        }
    }
}
