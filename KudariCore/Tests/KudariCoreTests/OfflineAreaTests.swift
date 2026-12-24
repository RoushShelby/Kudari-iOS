import XCTest
@testable import KudariCore

final class OfflineAreaTests: XCTestCase {
    private let tiles = "https://tiles.example.org/planet/20261216_001001_pt/{z}/{x}/{y}.pbf"

    func testReadsTheTileAddress() {
        XCTAssertEqual(OfflineArea.tiles(in: Data(#"{"tilejson":"3.0.0","tiles":["\#(tiles)"],"maxzoom":14}"#.utf8)), tiles)
        XCTAssertNil(OfflineArea.tiles(in: Data(#"{"tiles":[]}"#.utf8)))
        XCTAssertNil(OfflineArea.tiles(in: Data("no".utf8)))
    }

    func testStylesUseTheSavedTiles() throws {
        for style in [OfflineArea.downloadStyle(tiles: tiles), MapLook.modern.styleJSON(dark: true, buildings3D: true, tiles: tiles)] {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(style.utf8)) as? [String: Any])
            let source = try XCTUnwrap((json["sources"] as? [String: Any])?["openmaptiles"] as? [String: Any])
            XCTAssertEqual(source["tiles"] as? [String], [tiles])
            XCTAssertEqual(source["maxzoom"] as? Int, 14)
            XCTAssertNil(source["url"])
        }
        XCTAssertTrue(MapLook.modern.styleJSON(dark: true).contains(OfflineArea.sourceAddress))
    }

    func testCountsTiles() {
        // One spot needs one tile at each of the 15 zoom levels.
        XCTAssertEqual(OfflineArea.tileCount(south: 30.2701, west: -97.7401, north: 30.2702, east: -97.7400), 15)
        XCTAssertEqual(OfflineArea.tileCount(south: 1, west: 1, north: 0, east: 2), 0)
        // The whole world: 1 + 4 + 16 + ...
        XCTAssertEqual(OfflineArea.tileCount(south: -90, west: -180, north: 90, east: 180), ((1 << 30) - 1) / 3)
        // About 50 by 50 km fits in one download, and 150 by 150 km doesn't.
        XCTAssertLessThan(OfflineArea.tileCount(south: 30, west: -98, north: 30.45, east: -97.48), OfflineArea.maxTiles)
        XCTAssertGreaterThan(OfflineArea.tileCount(south: 30, west: -98, north: 31.35, east: -96.44), OfflineArea.maxTiles)
    }
}
