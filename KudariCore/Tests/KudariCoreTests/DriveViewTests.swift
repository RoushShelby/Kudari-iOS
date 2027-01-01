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
            let object = try JSONSerialization.jsonObject(with: Data(theme.styleJSON().utf8))
            let style = try XCTUnwrap(object as? [String: Any])
            XCTAssertEqual((style["layers"] as? [Any])?.isEmpty, false)
        }
    }
}

final class MapLookTests: XCTestCase {
    func testEveryLookIsAValidStyle() throws {
        for look in MapLook.allCases {
            for dark in [true, false] {
                for raised in [true, false] {
                    let style = look.styleJSON(dark: dark, buildings3D: raised)
                    let json = try JSONSerialization.jsonObject(with: Data(style.utf8)) as? [String: Any]
                    XCTAssertEqual(json?["version"] as? Int, 8, look.label)
                    let layers = (json?["layers"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
                    XCTAssertFalse(layers.isEmpty)
                    XCTAssertEqual(layers.contains("building-3d"), raised && look == .modern)
                }
            }
        }
    }

    func testOnlyTheDriveMapHasPlaces() throws {
        func layers(_ look: MapLook, places: Bool) throws -> [[String: Any]] {
            let style = look.styleJSON(dark: true, buildings3D: true, places: places)
            let json = try JSONSerialization.jsonObject(with: Data(style.utf8)) as? [String: Any]
            return (json?["layers"] as? [[String: Any]] ?? []).filter { ($0["id"] as? String)?.hasPrefix("places-") ?? false }
        }
        for look in [MapLook.minimal, .modern, .rally] {
            XCTAssertTrue(try layers(look, places: false).isEmpty)
            // Gas is on top, so it finds room first.
            XCTAssertEqual(try layers(look, places: true).compactMap { $0["id"] as? String }, PlaceKind.allCases.reversed().map { $0.layerId })
        }
        XCTAssertTrue(try layers(.satellite, places: true).isEmpty)
        func textColor(_ look: MapLook) throws -> String {
            try XCTUnwrap((layers(look, places: true).last?["paint"] as? [String: Any])?["text-color"] as? String)
        }
        // Both are dark looks here, and Rally has light names by day too.
        XCTAssertGreaterThan(MapTheme.brightness(try textColor(.modern)), 0.5)
        XCTAssertGreaterThan(MapTheme.brightness(try textColor(.rally)), 0.5)
        XCTAssertFalse(MapLook.rally.styleJSON(dark: false, buildings3D: true).contains("background-pattern"))
        let gas = try XCTUnwrap(layers(.rally, places: true).last)
        XCTAssertTrue("\(gas["filter"] ?? "")".contains("charging_station"))
    }

    func testLooksTakeOnTheAppsOrange() {
        XCTAssertEqual(MapTheme.mix("#000000", "#FFFFFF", 0.5), "#808080")
        XCTAssertEqual(MapTheme.mix("#0A0B0C", "#FFFFFF", 0), "#0A0B0C")
        // Minimal keeps its greys and only warms up the highways.
        XCTAssertEqual(MapLook.minimal.theme(dark: false)?.ground, MapTheme.light.ground)
        XCTAssertNotEqual(MapLook.minimal.theme(dark: false)?.motorwayFill, MapTheme.light.motorwayFill)
        XCTAssertNotEqual(MapLook.modern.theme(dark: true)?.ground, MapTheme.modernDark.ground)
    }

    func testLargeNumbersAreGrouped() {
        XCTAssertEqual([0, 999, 1_000, 113_150, -1_234_567].map(UnitFormatter.count), ["0", "999", "1,000", "113,150", "-1,234,567"])
    }
}
