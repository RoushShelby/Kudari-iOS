import XCTest
@testable import KudariCore

final class PhoneBackupTests: XCTestCase {
    private let full: PhoneBackup = {
        var backup = PhoneBackup()
        backup.cars = [GarageCar(id: "car-1", name: "WRX", presetKey: "", createdAtMs: 5)]
        backup.activeCarId = "car-1"
        backup.showsCarOnMap = false
        backup.photos = ["car-1": Data([1, 2, 3])]
        backup.stages = [Stage(name: "Hill", start: .init(lat: 1, lng: 2), finish: .init(lat: 3, lng: 4))]
        backup.home = Place(name: "Home", lat: 1, lng: 2)
        backup.favorites = [Place(name: "Cafe", lat: 3, lng: 4)]
        backup.cards = BinderCard.adding(FriendCardCode.encode(FriendCard(id: "car-2")), to: [], nowMs: 9)
        backup.pictures = ["car-2.0f3a": Data([4])]
        var crews = CrewBook()
        _ = crews.start("Night Owls", colorRgb: 1, CrewDriver(name: "Ann", carId: "car-1"))
        backup.crews = crews
        backup.settings = Data([5])
        return backup
    }()

    func testEverythingComesBack() throws {
        let data = try JSONEncoder().encode(TripBackup(trips: [], phone: full, exportedAtMs: 1))
        XCTAssertEqual(TripBackup.read(data)?.phone, full)
    }

    func testABackupWithOnlyDrivesHasNoPhonePart() {
        XCTAssertNil(TripBackup.read(Data(#"{"trips":[]}"#.utf8))?.phone)
        // A part in an unknown shape doesn't stop the drives.
        XCTAssertNotNil(TripBackup.read(Data(#"{"trips":[],"phone":{"cars":7,"stages":[1,{}],"home":"x"}}"#.utf8))?.phone)
    }

    func testOneOddEntryDoesNotTakeTheListWithIt() throws {
        let list = try JSONDecoder().decode(LossyList<Stage.Spot>.self, from: Data(#"[{"lat":1,"lng":2},{"lat":"x"},7,{"lat":3,"lng":4}]"#.utf8))
        XCTAssertEqual(list.items, [Stage.Spot(lat: 1, lng: 2), Stage.Spot(lat: 3, lng: 4)])
        XCTAssertEqual(list.skipped, 2)
        XCTAssertThrowsError(try JSONDecoder().decode(LossyList<Stage.Spot>.self, from: Data("{}".utf8)))
    }

    func testCarsOfAnOlderVersionAreRead() throws {
        let old = #"[{"id":"A","name":"Mine","presetKey":"","backgroundKey":"garage","createdAtMs":1},{"id":"B","name":"Other","presetKey":"hatch-red","backgroundKey":"rally","createdAtMs":2}]"#
        let cars = try JSONDecoder().decode([GarageCar].self, from: Data(old.utf8))
        XCTAssertEqual(cars.map { $0.photoFirst }, [true, false])
        XCTAssertEqual(cars.map { $0.sharesPhoto }, [false, false])
    }

    func testNamesThatBecomeFilesHaveToBePlain() throws {
        var bad = full
        bad.cars.append(GarageCar(id: "../../evil", name: "x", presetKey: "", createdAtMs: 0))
        bad.activeCarId = "../../evil"
        bad.photos["../../evil"] = Data([1])
        bad.photos["nobody"] = Data([1])
        for name in ["../x.0f", "car-2.jpg", "car-2", "binder.json", ".0f", "car-2.0f.0f"] { bad.pictures[name] = Data([1]) }
        let back = try JSONDecoder().decode(PhoneBackup.self, from: JSONEncoder().encode(bad))
        XCTAssertEqual(back.cars.map { $0.id }, ["car-1"])
        XCTAssertEqual(back.activeCarId, "")
        XCTAssertEqual(Array(back.photos.keys), ["car-1"])
        XCTAssertEqual(Array(back.pictures.keys), ["car-2.0f3a"])
    }
}
