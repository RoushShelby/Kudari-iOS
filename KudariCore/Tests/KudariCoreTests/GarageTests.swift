import XCTest
@testable import KudariCore

final class GarageTests: XCTestCase {
    private let hour: Int64 = 3_600_000
    private let mile = 1609.344

    /// A straight north-south road with a point about every 100 m.
    private func road(_ miles: Double, lng: Double = -97) -> RoadTrace {
        let count = Int(miles * mile / 100) + 1
        let step = miles * mile / 111_320 / Double(count - 1)
        return RoadTrace((0..<count).map { RoutePoint(lat: 30.1 + Double($0) * step, lng: lng) })
    }

    private func drive(_ car: String, _ miles: Double, at: Int64, _ trace: RoadTrace = RoadTrace()) -> GarageDrive {
        GarageDrive(id: "\(car)-\(at)", vehicleId: car, finishedAtMs: at, distanceMeters: miles * mile, trace: trace)
    }

    func testXpComesFromMilesDrivesAndNewRoads() throws {
        let p = try XCTUnwrap(GarageXp.progressByCar([drive("a", 10, at: hour, road(10))])["a"])
        XCTAssertEqual(p.newRoadMiles, 10, accuracy: 0.05)
        XCTAssertEqual(Double(p.xp), 10 * 10 + 50 + 10 * 15, accuracy: 2)
    }

    func testARoadIsNewOnlyOnceAcrossAllCars() throws {
        let cars = GarageXp.progressByCar([
            drive("b", 5, at: 30 * hour, road(5, lng: -97.0002)),
            drive("a", 5, at: 12 * hour, road(5)),
            drive("b", 5, at: 40 * hour, road(5, lng: -97.1))
        ])
        XCTAssertEqual(try XCTUnwrap(cars["a"]).newRoadMiles, 5, accuracy: 0.05)
        XCTAssertEqual(try XCTUnwrap(cars["b"]).newRoadMiles, 5, accuracy: 0.05)
    }

    func testDrivesWithoutACarMarkRoadsButEarnNothing() throws {
        let cars = GarageXp.progressByCar([drive("", 5, at: hour, road(5)), drive("a", 5, at: 12 * hour, road(5))])
        XCTAssertEqual(Array(cars.keys), ["a"])
        XCTAssertEqual(try XCTUnwrap(cars["a"]).newRoadMiles, 0, accuracy: 0.001)
    }

    func testDrivingBackTheSameWayAddsNoNewRoad() {
        let out = (0...80).map { RoutePoint(lat: 30.1 + Double($0) * 0.0009, lng: -97) }
        XCTAssertEqual(RoadTrace(out).newMeters(notIn: []), RoadTrace(out + out.reversed()).newMeters(notIn: []), accuracy: 100)
    }

    func testGapsInTheRecordingAreNotRoads() {
        XCTAssertEqual(RoadTrace([RoutePoint(lat: 30.1, lng: -97), RoutePoint(lat: 30.5, lng: -97)]), RoadTrace())
    }

    func testLevelsTakeMoreXpEachTime() throws {
        XCTAssertEqual(GarageProgress().level, 1)
        XCTAssertEqual(GarageProgress().xpForNextLevel, 500)
        // 45 miles and a finished drive are exactly level 2.
        let p = try XCTUnwrap(GarageXp.progressByCar([drive("a", 45, at: hour)])["a"])
        XCTAssertEqual(p.level, 2)
        XCTAssertEqual(p.xpIntoLevel, 0)
        XCTAssertEqual(p.xpForNextLevel, 525)
        XCTAssertEqual(GarageXp.toNextLevel(1_000), 2_500)
    }

    func testLevelsStopAtTheLastOneButXpKeepsCounting() throws {
        let p = try XCTUnwrap(GarageXp.progressByCar([drive("a", 50_000, at: hour)])["a"])
        XCTAssertTrue(p.isAtMaxLevel)
        XCTAssertEqual(p.level, 100)
        XCTAssertEqual(p.rank, .kudariLegend)
        XCTAssertEqual(p.xp, 500_050)
    }

    func testRanks() {
        XCTAssertEqual(GarageRank.at(level: 9), .wakaba)
        XCTAssertEqual(GarageRank.at(level: 10), .sundayDriver)
        XCTAssertEqual(GarageRank.wakaba.next, .sundayDriver)
        XCTAssertNil(GarageRank.kudariLegend.next)
    }

    func testVeryShortDrivesEarnNoBonus() throws {
        let drives = (0..<20).map { drive("a", 0.1, at: hour + Int64($0)) }
        XCTAssertEqual(try XCTUnwrap(GarageXp.progressByCar(drives)["a"]).xp, 20)
    }

    func testARewardSaysWhatTheDriveChanged() throws {
        let drives = [drive("a", 44, at: hour), drive("b", 9, at: 2 * hour), drive("a", 3, at: 3 * hour)]
        let reward = try XCTUnwrap(GarageXp.reward(drives, id: "a-\(3 * hour)"))
        XCTAssertEqual(reward.xp.total, 80)
        XCTAssertEqual(reward.after.xp - reward.before.xp, 80)
        XCTAssertTrue(reward.leveledUp)
        // The bar that fills up after a drive ends exactly where the car is.
        XCTAssertEqual(reward.before.adding(xp: 80).xp, reward.after.xp)
        XCTAssertEqual(reward.before.adding(xp: 80).level, reward.after.level)
        XCTAssertNil(reward.newRank)
        XCTAssertNil(GarageXp.reward(drives, id: "missing"))
    }

    func testTheMarkerTurnsOnlyWhenClearlyMovingSideways() {
        XCTAssertTrue(GarageCar.facesRight(screenHeading: 90, before: false))
        XCTAssertFalse(GarageCar.facesRight(screenHeading: 270, before: true))
        XCTAssertTrue(GarageCar.facesRight(screenHeading: 5, before: true))
    }

    func testATripKeepsItsCarInTheBackup() throws {
        var trip = Trip(title: "Test", createdAtMs: 1)
        trip.vehicleId = "car-1"
        let back = try XCTUnwrap(TripBackup.read(JSONEncoder().encode(TripBackup(trips: [trip], exportedAtMs: 2))))
        XCTAssertEqual(back.trips.first?.vehicleId, "car-1")
    }
}
