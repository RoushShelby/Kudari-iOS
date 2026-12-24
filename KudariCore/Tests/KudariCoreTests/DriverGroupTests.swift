import XCTest
@testable import KudariCore

final class DriverGroupTests: XCTestCase {
    private func card(_ id: String, _ driver: String, xp: Int, meters: Int64 = 0) -> FriendCard {
        var card = FriendCard(id: id)
        card.driver = driver
        card.carName = "\(driver)'s car"
        card.xp = xp
        card.stats = [.init(stat: .distance, value: meters)]
        return card
    }

    private func scan(_ group: DriverGroup) -> DriverGroup.Shared? {
        let receiver = GroupReceiver()
        var last: DriverGroup.Shared?
        for text in GroupCode.encode(group).reversed() { last = receiver.accept(FriendCardCode.decode(text))?.group ?? last }
        return last
    }

    func testTwoPhonesEndUpWithTheSameGroup() throws {
        var a = DriverGroup(name: "Sunday  Crew", colorRgb: 0x38BDF8, me: card("a", "Ann", xp: 500, meters: 1_000), nowMs: 100)
        var b = DriverGroup(joining: try XCTUnwrap(scan(a)), me: card("b", "Bo", xp: 900, meters: 2_000), nowMs: 200)
        XCTAssertEqual(b.name, a.name)
        XCTAssertEqual(b.colorRgb, 0x38BDF8)
        XCTAssertEqual(b.drivers.map { $0.card.driver }, ["Bo", "Ann"])
        // Ann learns of Bo when she scans back.
        XCTAssertEqual(a.drivers.count, 1)
        XCTAssertEqual(a.merge(try XCTUnwrap(scan(b)), nowMs: 300), 1)
        XCTAssertEqual(a.drivers.map { $0.card }, b.drivers.map { $0.card })
        XCTAssertEqual(a.xp, 1_400)
        // A third phone hears of both from one of them.
        let c = DriverGroup(joining: try XCTUnwrap(scan(a)), me: card("c", "Cy", xp: 1), nowMs: 400)
        XCTAssertEqual(c.drivers.count, 3)
        XCTAssertEqual(b.merge(try XCTUnwrap(scan(c)), nowMs: 500), 1)
        XCTAssertEqual(b.merge(try XCTUnwrap(scan(c)), nowMs: 500), 0)
    }

    func testTheNewestCardCounts() throws {
        var a = DriverGroup(name: "x", colorRgb: 0, me: card("a", "Ann", xp: 1), nowMs: 100)
        var b = DriverGroup(joining: a.shared, me: card("b", "Bo", xp: 1), nowMs: 100)
        let old = a.shared
        XCTAssertFalse(a.updateMe(card("a", "Ann", xp: 1), nowMs: 150))
        XCTAssertTrue(a.updateMe(card("a", "Ann", xp: 50), nowMs: 200))
        b.merge(a.shared, nowMs: 300)
        b.merge(old, nowMs: 300)
        XCTAssertEqual(b.drivers.first?.card.xp, 50)
        // What another phone says about this one's driver doesn't matter, nor does another group.
        a.merge(b.shared, nowMs: 300)
        XCTAssertEqual(a.drivers.filter { $0.card.driver == "Ann" }.map { $0.card.xp }, [50])
        XCTAssertEqual(a.merge(DriverGroup(name: "y", colorRgb: 0, me: card("z", "Zed", xp: 1), nowMs: 1).shared, nowMs: 300), 0)
        // A clock that is years ahead doesn't win forever.
        let ahead = DriverGroup.Member(id: b.myId, card: card("b", "Bo", xp: 2), updatedAtMs: 1_000_000)
        a.merge(.init(id: a.id, name: "x", colorRgb: 0, members: [ahead]), nowMs: 400)
        b.updateMe(card("b", "Bo", xp: 3), nowMs: 500)
        a.merge(b.shared, nowMs: 600)
        XCTAssertEqual(a.drivers.first { $0.card.driver == "Bo" }?.card.xp, 3)
    }

    func testRemovingADriverSpreadsUntilTheyHaveANewerCard() {
        var a = DriverGroup(name: "x", colorRgb: 0, me: card("a", "Ann", xp: 1), nowMs: 100)
        var b = DriverGroup(joining: a.shared, me: card("b", "Bo", xp: 1), nowMs: 100)
        a.merge(b.shared, nowMs: 100)
        var c = DriverGroup(joining: a.shared, me: card("c", "Cy", xp: 1), nowMs: 100)
        a.remove(b.myId, nowMs: 200)
        a.remove(a.myId, nowMs: 200)
        XCTAssertEqual(a.drivers.map { $0.card.driver }, ["Ann"])
        c.merge(a.shared, nowMs: 300)
        XCTAssertEqual(Set(c.drivers.map { $0.card.driver }), ["Ann", "Cy"])
        b.updateMe(card("b", "Bo", xp: 2), nowMs: 400)
        c.merge(b.shared, nowMs: 500)
        XCTAssertEqual(c.drivers.count, 3)
    }

    func testACardInAGroupHasNoPicturesOrHandles() {
        var mine = card("a", "Ann", xp: 1)
        mine.picture = CardPicture(checksum: 1, bytes: 10)
        mine.social = FriendCard.Social(platform: 1, handle: "ann")
        let inGroup = DriverGroup(name: "", colorRgb: 0, me: mine, nowMs: 0).drivers.first?.card
        XCTAssertNil(inGroup?.picture)
        XCTAssertNil(inGroup?.social)
    }

    func testRefusesDamagedLists() throws {
        let group = DriverGroup(name: "x", colorRgb: 0, me: card("a", "Ann", xp: 1), nowMs: 100)
        XCTAssertNil(GroupCode.members(Data([1, 2, 3])))
        XCTAssertNil(GroupCode.members(Data()))
        if case .notACard = FriendCardCode.decode(FriendCardCode.prefix + Base45.encode([1, 4, 1, 1, 7])) {} else { XCTFail("No list") }
        // A card's code isn't a group, and the other way around.
        XCTAssertNil(GroupReceiver().accept(FriendCardCode.decode(FriendCardCode.encode(card("a", "Ann", xp: 1)))))
        XCTAssertNil(FriendCardReceiver().accept(FriendCardCode.decode(GroupCode.encode(group)[0])))
    }

    func testAFullGroupStillFitsItsCodes() throws {
        var group = DriverGroup(name: String(repeating: "W", count: 50), colorRgb: 0, me: card("a", "Ann", xp: 1), nowMs: 1)
        let long = String(repeating: "m", count: 60)
        let members = (0..<60).map { DriverGroup.Member(card: card("\(long)\($0)".suffix(60).description, long, xp: 99_999_999, meters: 9_999_999_999), updatedAtMs: Int64($0)) }
        group.merge(.init(id: group.id, name: "", colorRgb: 0, members: members), nowMs: 100)
        XCTAssertEqual(group.members.count, DriverGroup.maxMembers)
        XCTAssertEqual(scan(group)?.members.count, DriverGroup.maxMembers)
    }
}
