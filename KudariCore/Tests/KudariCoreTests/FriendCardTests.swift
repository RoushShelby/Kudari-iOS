import XCTest
@testable import KudariCore

final class FriendCardTests: XCTestCase {
    private var car: GarageCar { GarageCar(id: "car-1", name: "Blue hatch", presetKey: "hatch-blue", backgroundKey: "rally", createdAtMs: 0) }
    private var progress: GarageProgress {
        var progress = GarageProgress()
        progress.add(DriveXp(miles: 1_000, newRoadMiles: 500))
        return progress
    }

    private func read(_ code: String) -> FriendCard? {
        if case .card(let card) = FriendCardCode.decode(code) { return card }
        return nil
    }

    func testBase45MatchesTheStandard() {
        XCTAssertEqual(Base45.encode(Array("AB".utf8)), "BB8")
        XCTAssertEqual(Base45.encode(Array("Hello!!".utf8)), "%69 VD92EX0")
        XCTAssertEqual(Base45.decode("QED8WEX0").map { String(decoding: $0, as: UTF8.self) }, "ietf!")
        XCTAssertNil(Base45.decode("GGW"), "More than two bytes hold")
        XCTAssertNil(Base45.decode("a"))
    }

    func testChecksumMatchesTheAndroidOne() {
        XCTAssertEqual(FriendCardCode.checksum(Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testReadsBytesLaidOutLikeTheAndroidApp() {
        // Version, card, id "a", car "Z", XP 300 (0xAC 0x02), 5 drives, an unknown field 99, a scene.
        let bytes: [UInt8] = [1, 1, 1, 1, 97, 3, 1, 90, 6, 2, 0xAC, 2, 7, 2, 1, 5, 99, 1, 7, 13, 2, 9, 20]
        let card = read("KUDARI:" + Base45.encode(bytes))
        XCTAssertEqual(card?.id, "a")
        XCTAssertEqual(card?.carName, "Z")
        XCTAssertEqual(card?.xp, 300)
        XCTAssertEqual(card?.stats, [FriendCard.Stat(stat: .drives, value: 5)])
        XCTAssertEqual(card?.scene, CardPicture(checksum: 9, bytes: 20))
    }

    func testCardSurvivesTheTrip() {
        var style = CardStyle()
        style.stats = [.newRoad, .drives]
        style.accentRgb = 0x38BDF8
        style.finish = .foil
        let card = FriendCard(car, progress, driver: " Sam <b> ", style: style, photo: nil)
        XCTAssertEqual(read(FriendCardCode.encode(card)), card)
        XCTAssertFalse(card.driver.contains("<"))
        XCTAssertEqual(card.stats.map { $0.stat }, [.newRoad, .drives])
        XCTAssertNil(card.scene)
    }

    func testAFinishHasToBeEarned() {
        var style = CardStyle()
        style.finish = .holo
        XCTAssertEqual(FriendCard(car, GarageProgress(), driver: "", style: style, photo: nil).finish, .plain)
        XCTAssertEqual(CardFinish.unlocked(at: 50), .holo)
        XCTAssertEqual(CardRarity.at(level: 74).stars, 4)
    }

    func testRefusesWhatIsNotAPlainCard() {
        var card = FriendCard(id: "../../x")
        XCTAssertNil(read(FriendCardCode.encode(card)), "The id names a file")
        card.id = "ok"
        XCTAssertNotNil(read(FriendCardCode.encode(card)))
        XCTAssertNil(read(String(FriendCardCode.encode(card).dropLast(6))))
        XCTAssertNil(read("https://example.com"))
        if case .needsUpdate = FriendCardCode.decode("KUDARI:" + Base45.encode([2, 1])) {} else { XCTFail("A newer format") }
        if case .link = FriendCardCode.decode("KUDARI:" + Base45.encode([1, 3] + Array("ABC234".utf8))) {} else { XCTFail("An Android link") }
        XCTAssertNil(FriendCard.Social(platform: 1, handle: "a/b"))
        XCTAssertNil(FriendCard.Social(platform: 1, handle: "name\n"))
        XCTAssertEqual(FriendCard.Social(platform: 1, handle: "sam.d")?.text, "Instagram @sam.d")
    }

    func testPhotoArrivesInAnyOrder() {
        let photo = Data((0..<1_000).map { UInt8(truncatingIfNeeded: $0 * 7) })
        var own = car
        own.presetKey = ""
        let card = FriendCard(own, progress, driver: "", style: CardStyle(), photo: photo)
        let codes = FriendCardCode.encode(picture: photo)
        XCTAssertEqual(codes.count, 4)
        let receiver = FriendCardReceiver()
        XCTAssertNil(receiver.accept(FriendCardCode.decode(codes[2])))
        XCTAssertEqual(receiver.accept(FriendCardCode.decode(FriendCardCode.encode(card)))?.have, 1)
        for i in [0, 3, 3] { XCTAssertEqual(receiver.accept(FriendCardCode.decode(codes[i]))?.isDone, false) }
        let done = receiver.accept(FriendCardCode.decode(codes[1]))
        XCTAssertEqual(done?.isDone, true)
        XCTAssertEqual(done?.pictures[FriendCardCode.checksum(photo)], photo)
        XCTAssertEqual(Set(FriendCardCode.playOrder(pieces: 4)), [0, 1, 2, 3, 4])
    }

    func testScanningAgainUpdatesTheCard() {
        let first = FriendCardCode.encode(FriendCard(car, GarageProgress(), driver: "", style: CardStyle(), photo: nil))
        let later = FriendCardCode.encode(FriendCard(car, progress, driver: "", style: CardStyle(), photo: nil))
        let other = FriendCardCode.encode(FriendCard(id: "other"))
        var binder = BinderCard.adding(first, to: [], nowMs: 1)
        binder = BinderCard.adding(other, to: binder, nowMs: 2)
        binder = BinderCard.adding(later, to: binder, nowMs: 3)
        XCTAssertEqual(binder.map { $0.card?.id }, ["car-1", "other"])
        XCTAssertEqual(binder[0].metAtMs, 1)
        XCTAssertEqual(binder[0].updatedAtMs, 3)
        XCTAssertEqual(binder[0].card?.xp, progress.xp)
    }
}
