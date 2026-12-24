import XCTest
@testable import KudariCore

/// Drives a small made-up road map and checks what ends up in the Road Book.
final class RoadBookTests: XCTestCase {
    private typealias Line = [GeoPoint]

    /// A point some meters from the corner of the map.
    private func at(_ east: Double, _ north: Double) -> GeoPoint {
        GeoPoint(lat: 30.101 + north / 111_320, lng: -97.099 + east / 111_320 / 0.865)
    }

    private func straight(_ east: Double, _ from: Double, _ to: Double) -> Line {
        stride(from: from, through: to, by: 50).map { at(east, $0) }
    }

    /// A road of tight S bends going north.
    private func winding(_ east: Double, _ from: Double, _ to: Double) -> Line {
        stride(from: from, through: to, by: 10).map { at(east + 60 * sin($0 / 45), $0) }
    }

    private func way(_ id: Int64, _ name: String?, _ points: Line, highway: String = "tertiary", from node: Int64? = nil) -> RoadWay {
        var nodes = points.indices.map { id * 1_000 + Int64($0) }
        if let node = node { nodes[0] = node }
        return RoadWay(id: id, highway: highway, name: name, ref: nil, oneway: 0, maxForward: nil, maxBackward: nil, nodes: nodes, points: points)
    }

    private lazy var mill = way(1, "Mill Road", straight(0, 0, 1_000))
    private lazy var millNorth = way(2, "Mill Rd", straight(0, 1_000, 2_000), from: mill.nodes.last)
    private lazy var pass = way(3, "Foxglove Pass", winding(900, 0, 2_000))
    private lazy var lane = way(4, nil, straight(400, 0, 900), highway: "service")
    private lazy var tile = RoadTile(ways: [mill, millNorth, pass, lane])

    private func drive(_ id: String, _ time: Int64, _ line: Line, tile: RoadTile?) -> (GarageDrive, DriveRoads) {
        let route = line.map { RoutePoint(lat: $0.lat, lng: $0.lng, speed: 30) }
        let trace = RoadTrace(route)
        let meters = trace.meters.reduce(0) { $0 + Double($1) } * 1.01
        return (
            GarageDrive(id: id, vehicleId: "car", finishedAtMs: time, distanceMeters: meters, trace: trace),
            DriveRoads.match(route, trace) { _ in tile }
        )
    }

    private func book(_ driven: [(GarageDrive, DriveRoads)], whole: [WholeRoad] = []) -> RoadBook {
        RoadBook.build(driven.map { $0.0 }, roads: Dictionary(uniqueKeysWithValues: driven.map { ($0.0.id, $0.1) }), whole: whole)
    }

    func testANamedRoadIsCollectedOnItsFirstDrive() throws {
        let book = self.book([
            drive("again", 2_000, straight(4, 0, 2_000), tile: tile), drive("first", 1_000, straight(0, 0, 600), tile: tile)
        ])
        XCTAssertEqual(book.roads.count, 1)
        let road = try XCTUnwrap(book.roads.first)
        XCTAssertEqual(road.title, "Mill Road")
        XCTAssertEqual(road.firstDrivenMs, 1_000)
        XCTAssertEqual(road.lastDrivenMs, 2_000)
        XCTAssertEqual(road.drives, 2)
        XCTAssertEqual(road.drivenMeters, 2_000, accuracy: 60, "both spellings are one road")
        XCTAssertEqual(book.finds["first"]?.map { $0.title }, ["Mill Road"])
        XCTAssertNil(book.finds["again"])
        XCTAssertEqual(book.waiting, 0)
    }

    func testTheTwistyRoadIsTheRareOne() throws {
        let book = self.book([drive("a", 1, straight(0, 0, 2_000), tile: tile), drive("b", 2, winding(900, 0, 2_000), tile: tile)])
        let mill = try XCTUnwrap(book.roads.first { $0.title == "Mill Road" })
        let pass = try XCTUnwrap(book.roads.first { $0.title == "Foxglove Pass" })
        XCTAssertEqual(mill.tier, .straight)
        XCTAssertEqual(mill.corners, 0)
        XCTAssertEqual(pass.tier, .touge)
        XCTAssertGreaterThanOrEqual(pass.corners, 10)
        XCTAssertEqual(book.count(.touge), 1)
    }

    func testAShortRoadIsNeverTouge() {
        XCTAssertEqual(RoadTier.of(degreesPerKm: 900, meters: 600), .sweeper)
        XCTAssertEqual(RoadTier.of(degreesPerKm: 900, meters: 300), .straight)
        XCTAssertEqual(RoadTier.of(degreesPerKm: 900, meters: 1_000), .twisty)
        XCTAssertEqual(RoadTier.of(degreesPerKm: 900, meters: 5_000), .touge)
        XCTAssertEqual(RoadTier.of(degreesPerKm: 0, meters: 50_000), .straight)
    }

    func testCrossingARoadOrUsingADrivewayCollectsNothing() {
        let across = (0..<12).map { at(-300 + Double($0) * 50, 500) }
        let book = self.book([drive("across", 1, across, tile: tile), drive("driveway", 2, straight(400, 0, 900), tile: tile)])
        XCTAssertEqual(book.roads.map { $0.title }, [])
        XCTAssertGreaterThan(book.newRoadMeters, 1_000, "the miles still count")
    }

    func testALookedUpRoadShowsHowMuchIsLeft() throws {
        let half = drive("half", 1, straight(0, 0, 1_000), tile: tile)
        let unknown = try XCTUnwrap(book([half]).roads.first)
        XCTAssertNil(unknown.share)
        XCTAssertTrue(unknown.canLookUpWhole)

        let lookup = try XCTUnwrap(WholeRoadLookup(unknown))
        XCTAssertTrue(lookup.query.contains("[\"name\"=\"Mill Road\"]"))
        // Far away, so not the same road even though the name fits.
        let namesake = way(9, "Mill Road", straight(9_000, 0, 500))
        let whole = try XCTUnwrap(lookup.connected([mill, millNorth, namesake]))
        XCTAssertEqual(whole.ways.map { $0.id }.sorted(), [1, 2])
        XCTAssertFalse(whole.goesOn)
        let road = try XCTUnwrap(book([half], whole: [whole]).roads.first)
        XCTAssertEqual(try XCTUnwrap(road.totalMeters), 2_000, accuracy: 20)
        XCTAssertEqual(try XCTUnwrap(road.share), 0.5, accuracy: 0.06)
        XCTAssertFalse(road.notDriven.isEmpty)
        XCTAssertTrue(road.isSameRoad(as: unknown))
    }

    func testADriveWithoutRoadDataWaits() {
        let book = self.book([drive("a", 1, straight(0, 0, 1_000), tile: nil)])
        XCTAssertEqual(book.waiting, 1)
        XCTAssertTrue(book.roads.isEmpty)
    }

    func testRoadsSurviveBeingSaved() throws {
        let (_, roads) = drive("a", 1, winding(900, 0, 2_000), tile: tile)
        XCTAssertEqual(try JSONDecoder().decode(DriveRoads.self, from: JSONEncoder().encode(roads)), roads)
    }

    func testPlacesInTwoTownsAreTwoRoads() {
        let far = (0...20).map { GeoPoint(lat: 31.5 + Double($0) * 0.0005, lng: -97.099) }
        let other = RoadTile(ways: [way(7, "Mill Road", far)])
        let book = self.book([drive("a", 1, straight(0, 0, 1_000), tile: tile), drive("b", 2, far, tile: other)])
        XCTAssertEqual(book.roads.count, 2)
    }
}
