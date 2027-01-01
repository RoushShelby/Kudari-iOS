import XCTest
@testable import KudariCore

private struct NotACrew: Error {}

final class CrewTests: XCTestCase {
    private let id = "00112233445566778899aabbccddeeff"
    /// From the Android app's own test.
    private let androidCode = "KUDARI:Z50260H00PE4XS8-.C4CHCQLK+PS9URB03-9C3DSUE32A/VD7H0JLVWPSQS0X507H05Y0CY0BB8UM84Y8BN0$50X507H05Y0KB0FOA7ZDY50%M0*JK2YO"

    private func member(_ i: Int, _ name: String? = nil, revision: Int = 1) -> CrewMember {
        CrewMember(id: String(format: "%012x", i), name: name ?? "Driver \(i)", revision: revision, carKey: Crew.carKey("car-\(i)"))
    }
    private var crew: Crew { Crew(id: id, name: "Night Owls", colorRgb: 0x38BDF8, members: [member(1, "Sam"), member(2, "Tälle 🏁")]) }

    private func read(_ code: String) throws -> CrewScan {
        guard case .crew(let scan) = FriendCardCode.decode(code) else { throw NotACrew() }
        return scan
    }

    /// One phone with one crew.
    private final class Phone {
        var book = CrewBook()
        let driver: CrewDriver
        init(_ name: String) { driver = CrewDriver(name: name, carId: "\(name)-car") }
        var mine: JoinedCrew { book.crews[0] }
        var names: Set<String> { Set(mine.crew.members.map { $0.name }) }
        var code: String { CrewCode.encode(mine.crew, from: mine.me) }
    }

    private func scan(_ phone: Phone, _ other: Phone) throws { _ = phone.book.join(try read(other.code), phone.driver) }

    func testReadsTheCodeOfAnAndroidPhone() throws {
        let scan = try read(androidCode)
        let sam = CrewMember(id: "0102030405ff", name: "Sam", revision: 3, carKey: "a1b2c3d4")
        XCTAssertEqual(scan, CrewScan(crew: Crew(id: id, name: "Night Owls", colorRgb: 0x38BDF8, members: [sam]), from: sam.id))
        // Written here it is the same, only without the code that links two Android phones.
        let bytes = try XCTUnwrap(Base45.decode(androidCode.dropFirst(7))?.hex)
        let ours = try XCTUnwrap(Base45.decode(CrewCode.encode(scan.crew, from: sam.id).dropFirst(7))?.hex)
        XCTAssertEqual(ours, bytes.replacingOccurrences(of: "0606414243444546", with: ""))
        XCTAssertEqual(Crew.carKey("car-1"), "701cec69")
    }

    func testHashesLikeEveryoneElse() {
        XCTAssertEqual(Sha256.hash([]).hex, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(Sha256.hash(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)).hex,
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        XCTAssertEqual(Sha256.hmac(key: Array("Jefe".utf8), Array("what do ya want for nothing?".utf8)).hex,
                       "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
    }

    func testAFullCrewFitsAnEasyToScanCode() throws {
        var full = crew
        full.members = (1...Crew.maxMembers).map { member($0, "Longname \($0)") }
        XCTAssertEqual(try read(CrewCode.encode(full, from: member(9).id)).crew.members.count, Crew.maxMembers)
        full.members = (1...Crew.maxListed).map { member($0, String(repeating: "漢", count: 24)) }
        let code = CrewCode.encode(full, from: member(30).id)
        // A version 22 code at medium error correction holds this many.
        XCTAssertLessThanOrEqual(code.count, 1134)
        XCTAssertEqual(try read(code).crew.members.first?.id, member(30).id)
        XCTAssertEqual(try read(CrewCode.encode(full, from: member(30).id, maxBytes: .max)).crew.members.count, Crew.maxListed)
    }

    func testDamagedCodesNeverCrashAndNeverJoin() throws {
        let bytes = try XCTUnwrap(Base45.decode(androidCode.dropFirst(7)))
        func decode(_ bytes: [UInt8]) -> FriendCardCode.Scan { FriendCardCode.decode(FriendCardCode.prefix + Base45.encode(bytes)) }
        if case .notACard = decode(Array(bytes.prefix(2))) {} else { XCTFail("No id") }
        if case .notACard = decode(Array(bytes.prefix(10))) {} else { XCTFail("Half an id") }
        if case .notACard = decode(bytes + [5, 2, 1, 2]) {} else { XCTFail("A driver id of two bytes") }
        // A field from a later version is skipped.
        if case .crew(let scan) = decode(bytes + [99, 2, 1, 2]) { XCTAssertEqual(scan, try read(androidCode)) } else { XCTFail("Not read") }
        for _ in 0..<3_000 {
            var damaged = bytes
            for _ in 0..<3 { damaged[Int.random(in: 2..<damaged.count)] = UInt8.random(in: 0...255) }
            _ = decode(damaged)
        }
        var rude = crew
        rude.name = "<b>\u{0}" + String(repeating: "x", count: 60)
        rude.members = [member(1, "a\nb" + String(repeating: "y", count: 60), revision: .max)]
        let seen = try read(CrewCode.encode(rude, from: member(1).id)).crew
        XCTAssertEqual(seen.name.count, Crew.maxName)
        XCTAssertFalse(seen.name.contains("<"))
        XCTAssertFalse(seen.members[0].name.contains("\n"))
        XCTAssertEqual(seen.members[0].revision, 2_147_483_647)
        // A crew isn't a card.
        XCTAssertNil(FriendCardReceiver().accept(FriendCardCode.decode(androidCode)))
    }

    func testListsGrowFromPhoneToPhone() throws {
        let ann = Phone("Ann"), bob = Phone("Bob"), cat = Phone("Cat")
        _ = ann.book.start("Night  Owls", colorRgb: 0x38BDF8, ann.driver)
        try scan(bob, ann)
        try scan(cat, bob)
        XCTAssertEqual(cat.names, ["Ann", "Bob", "Cat"])
        XCTAssertEqual(cat.mine.crew.name, "Night Owls")
        XCTAssertEqual(ann.names, ["Ann"])
        try scan(ann, cat)
        XCTAssertEqual(ann.names, ["Ann", "Bob", "Cat"])
        let before = ann.book
        try scan(ann, cat)
        XCTAssertEqual(ann.book, before)
    }

    func testANewNameOrCarReplacesTheOldEntry() throws {
        let ann = Phone("Ann"), bob = Phone("Bob")
        _ = ann.book.start("x", colorRgb: 1, ann.driver)
        try scan(bob, ann)
        try scan(ann, bob)
        let old = try read(bob.code)
        bob.book.update(CrewDriver(name: "Bobby", carId: "new-car"))
        try scan(ann, bob)
        // An older copy, from a third phone, doesn't bring the old name back.
        ann.book.merge(old)
        XCTAssertEqual(ann.names, ["Ann", "Bobby"])
        XCTAssertEqual(ann.mine.others.map { $0.carKey }, [Crew.carKey("new-car")])
        bob.book.update(CrewDriver(name: "", carId: nil))
        XCTAssertEqual(bob.mine.mine?.name, "Bobby")
        XCTAssertEqual(bob.mine.mine?.carKey, "")
    }

    func testARemovedDriverOnlyComesBackInPerson() throws {
        let ann = Phone("Ann"), bob = Phone("Bob"), cat = Phone("Cat")
        _ = ann.book.start("x", colorRgb: 1, ann.driver)
        try scan(bob, ann)
        try scan(cat, bob)
        try scan(ann, cat)
        ann.book.remove(bob.mine.me, from: ann.mine.crew.id)
        ann.book.remove(ann.mine.me, from: ann.mine.crew.id)
        try scan(ann, cat)
        XCTAssertEqual(ann.names, ["Ann", "Cat"])
        try scan(ann, bob)
        XCTAssertEqual(ann.names, ["Ann", "Bob", "Cat"])
    }

    func testLeavingAndJoiningAgainIsStillOneEntry() throws {
        let ann = Phone("Ann"), bob = Phone("Bob")
        _ = ann.book.start("x", colorRgb: 1, ann.driver)
        try scan(bob, ann)
        try scan(ann, bob)
        let me = bob.mine.me
        bob.book.leave(bob.mine.crew.id)
        XCTAssertTrue(bob.book.crews.isEmpty)
        _ = bob.book.join(try read(ann.code), CrewDriver(name: "Bob again", carId: nil))
        XCTAssertEqual(bob.mine.me, me)
        try scan(ann, bob)
        XCTAssertEqual(ann.names, ["Ann", "Bob again"])
    }

    func testAFullCrewTakesNobodyNewButStillUpdates() throws {
        let ann = Phone("Ann")
        var full = crew
        full.members = (1...Crew.maxMembers).map { member($0) }
        XCTAssertNil(ann.book.join(CrewScan(crew: full, from: nil), ann.driver))
        XCTAssertTrue(ann.book.crews.isEmpty)
        full.members.removeFirst()
        XCTAssertNotNil(ann.book.join(CrewScan(crew: full, from: nil), ann.driver))
        XCTAssertEqual(ann.mine.crew.members.count, Crew.maxMembers)
        full.members = [member(2, "New name", revision: 2)]
        _ = ann.book.join(CrewScan(crew: full, from: nil), ann.driver)
        XCTAssertTrue(ann.names.contains("New name"))
    }

    func testEachCrewHasItsOwnIdsAndOthersAreIgnored() {
        let ann = Phone("Ann")
        let one = ann.book.start("One", colorRgb: 1, ann.driver)
        ann.book.merge(CrewScan(crew: crew, from: nil))
        XCTAssertEqual(ann.book.crews, [one])
        let two = ann.book.start("", colorRgb: 2, ann.driver)
        XCTAssertEqual(ann.book.crews.map { $0.crew.name }, ["My crew", "One"])
        XCTAssertNotEqual(one.me, two.me)
    }

    func testCrewsAreSavedAndOneDamagedEntryIsLeftOut() throws {
        let ann = Phone("Ann")
        _ = ann.book.join(CrewScan(crew: crew, from: nil), ann.driver)
        ann.book.remove(member(2).id, from: id)
        let data = try JSONEncoder().encode(ann.book)
        XCTAssertEqual(try JSONDecoder().decode(CrewBook.self, from: data), ann.book)
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""crews":["#, with: #""crews":[{"code":"x"},"#)
        let back = try JSONDecoder().decode(CrewBook.self, from: Data(text.utf8))
        XCTAssertEqual(back.crews, ann.book.crews)
        XCTAssertEqual(back.skipped, 1)
        XCTAssertThrowsError(try JSONDecoder().decode(CrewBook.self, from: Data(#"{"secret":"00","crews":[]}"#.utf8)))
    }

    func testABackupGoesOnAsTheSameDriver() throws {
        let ann = Phone("Ann")
        _ = ann.book.join(CrewScan(crew: crew, from: nil), ann.driver)
        var new = CrewBook()
        XCTAssertEqual(new.restore(ann.book), 1)
        XCTAssertEqual(new.crews, ann.book.crews)
        new.update(CrewDriver(name: "Anna", carId: nil))
        // What is on the phone wins over the backup.
        XCTAssertEqual(new.restore(ann.book), 0)
        XCTAssertEqual(new.crews[0].mine?.name, "Anna")
        // A phone set up again without its latest name still ends up with one entry, the newest.
        ann.book.merge(CrewScan(crew: new.crews[0].crew, from: new.crews[0].me))
        XCTAssertEqual(ann.mine.crew.members.filter { $0.id == ann.mine.me }.map { $0.name }, ["Ann"])
        XCTAssertGreaterThan(ann.mine.mine?.revision ?? 0, new.crews[0].mine?.revision ?? 0)
    }
}
