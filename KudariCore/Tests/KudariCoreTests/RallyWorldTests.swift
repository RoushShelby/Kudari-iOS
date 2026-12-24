import XCTest
@testable import KudariCore

final class RallyWorldTests: XCTestCase {
    private let center = RallyWorld.Spot(lat: 35, lng: -97)
    /// A straight road from west to east through the middle, about 1.1 km long.
    private let road = RallyWorld.Road(points: [.init(lat: 35, lng: -97.006), .init(lat: 35, lng: -96.994)], kind: "minor")

    private func budget(trees: Bool = false, fences: Bool = false) -> RallyWorld.Budget {
        var budget = RallyWorld.Budget()
        if !trees { budget.trees = 0 }
        if !fences { budget.fencePieces = 0 }
        return budget
    }

    private func north(_ ring: [RallyWorld.Spot]) -> Double {
        let corners = ring.dropLast()
        return (corners.map { $0.lat }.reduce(0, +) / Double(corners.count) - 35) * 110_540
    }

    private func square(_ lat: Double, _ lng: Double, _ size: Double) -> [RallyWorld.Spot] {
        [(0.0, 0.0), (0, size), (size, size), (size, 0), (0, 0)].map { .init(lat: 35 + lat + $0.0, lng: -97 + lng + $0.1) }
    }

    func testFencesRunAlongBothEdges() {
        let all = RallyWorld.scenery(roads: [road], buildings: [], water: [], around: center, budget: budget(fences: true))
        let posts = all.filter { $0.color == RallyWorld.woodPost }.flatMap { $0.rings }
        XCTAssertGreaterThan(posts.count, 100)
        let edge = 6.5 * RallyWorld.drawnWidthScale(35) / 2 + 1.4
        for post in posts { XCTAssertEqual(abs(north(post)), edge, accuracy: 0.5) }
        XCTAssertTrue(posts.contains { north($0) > 0 } && posts.contains { north($0) < 0 })
    }

    func testTreesStayOffRoadsAndOutOfBuildings() {
        let house = square(0.0005, 0.0005, 0.001)
        let all = RallyWorld.scenery(roads: [road], buildings: [house], water: [], around: center, budget: budget(trees: true))
        let trunks = all.filter { $0.color == RallyWorld.trunk }.flatMap { $0.rings }
        XCTAssertGreaterThan(trunks.count, 20)
        for trunk in trunks {
            XCTAssertGreaterThan(abs(north(trunk)), 6.5 * RallyWorld.drawnWidthScale(35) / 2 + 4)
            let spot = trunk[0]
            XCTAssertFalse((35.0005...35.0015).contains(spot.lat) && (-96.9995 ... -96.9985).contains(spot.lng))
        }
    }

    func testTreesStayInPlaceWhileTheCarMoves() {
        func trunks(_ lat: Double) -> Set<RallyWorld.Spot> {
            let all = RallyWorld.scenery(roads: [road], buildings: [], water: [], around: .init(lat: lat, lng: -97), budget: budget(trees: true))
            return Set(all.filter { $0.color == RallyWorld.trunk }.flatMap { $0.rings.map { $0[0] } })
        }
        let before = trunks(35.001), after = trunks(35.0012)
        XCTAssertGreaterThan(before.intersection(after).count, before.count / 2)
    }

    func testHousesHaveWallsAndRoofsAndRowsAreSplit() {
        let house = RallyWorld.scenery(roads: [road], buildings: [square(0.00055, 0, 0.0001)], water: [], around: center, budget: budget())
        XCTAssertEqual(house.filter { $0.base == 0 }.flatMap { $0.rings }.count, 1)
        XCTAssertEqual(house.filter { $0.base > 0 }.flatMap { $0.rings }.count, 3)

        let east = 46 / (111_320 * cos(35 * Double.pi / 180)), deep = 9 / 110_540.0
        let row = [(0.0, 0.0), (0, east), (deep, east), (deep, 0), (0, 0)].map { RallyWorld.Spot(lat: 35.00055 + $0.0, lng: -97 + $0.1) }
        let houses = RallyWorld.scenery(roads: [road], buildings: [row, row], water: [], around: center, budget: budget())
        XCTAssertEqual(houses.filter { $0.base == 0 }.flatMap { $0.rings }.count, 5)
    }

    func testFewKindsOfBlocksForManyTreesAndFences() {
        let all = RallyWorld.scenery(roads: [road], buildings: [], water: [], around: center)
        XCTAssertGreaterThan(all.flatMap { $0.rings }.count, 1500)
        XCTAssertLessThan(all.count, 130)
    }

    func testFinishArchStandsAcrossTheRoad() {
        let arch = RallyWorld.finishArch(of: [GeoPoint(lat: 35, lng: -97.01), GeoPoint(lat: 35, lng: -97)])
        XCTAssertEqual(arch.map { $0.height }.max(), 7.4)
        let spots = arch.flatMap { $0.rings.flatMap { $0 } }
        // Heading east, so it is wide from south to north.
        XCTAssertGreaterThan(((spots.map { $0.lat }.max() ?? 0) - (spots.map { $0.lat }.min() ?? 0)) * 110_540, 12)
        XCTAssertLessThan(((spots.map { $0.lng }.max() ?? 0) - (spots.map { $0.lng }.min() ?? 0)) * 91_000, 2)
        XCTAssertTrue(RallyWorld.finishArch(of: []).isEmpty)
    }

    func testOnlyRallyIn3DHasTheWorld() throws {
        func layers(_ look: MapLook, _ in3D: Bool) throws -> [String] {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(look.styleJSON(dark: false, buildings3D: in3D).utf8)) as? [String: Any])
            return try XCTUnwrap(json["layers"] as? [[String: Any]]).compactMap { $0["id"] as? String }
        }
        let world = try layers(.rally, true)
        XCTAssertTrue(world.contains("rally-scenery") && world.contains("rally-finish") && world.contains("rally-road"))
        XCTAssertFalse(world.contains("road-minor"))
        XCTAssertLessThan(try XCTUnwrap(world.firstIndex(of: "rally-scenery")), try XCTUnwrap(world.firstIndex(of: "road-label")))
        for flat in [try layers(.rally, false), try layers(.modern, true)] {
            XCTAssertTrue(flat.contains("road-minor"))
            XCTAssertFalse(flat.contains("rally-scenery"))
        }
    }
}
