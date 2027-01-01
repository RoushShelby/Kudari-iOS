import Foundation

/// One driver on a crew's list. The entry with the highest revision is the newest.
public struct CrewMember: Equatable {
    /// 6 bytes, as hex. It is only used in this crew, so a driver can't be matched across crews by it.
    public let id: String
    public var name: String
    public var revision: Int
    /// `Crew.carKey` of the car they drive, or empty. It only finds their card in the binder.
    public var carKey: String

    public init(id: String, name: String, revision: Int = 1, carKey: String = "") {
        self.id = id
        self.name = name
        self.revision = revision
        self.carKey = carKey
    }
}

/// A group of friends, the same as in the Android app. There is no server: every phone keeps its own
/// copy of the list, and two copies are put together whenever one phone scans the other's crew code.
public struct Crew: Equatable {
    public static let maxName = 24
    /// With more, the code would get too fine to scan easily.
    public static let maxMembers = 20
    /// Two phones can each let in the last driver, so a list may end up longer than `maxMembers`.
    static let maxListed = 40
    static let idBytes = 16, memberIdBytes = 6, carKeyBytes = 4
    public static let colors: [UInt32] = [0xF97316, 0xFBBF24, 0x4ADE80, 0x38BDF8, 0xC084FC, 0xF87171]

    /// 16 random bytes, as hex. Whoever knows it can join.
    public let id: String
    public var name: String
    public var colorRgb: UInt32
    public var members: [CrewMember]

    public init(id: String, name: String, colorRgb: UInt32, members: [CrewMember]) {
        self.id = id
        self.name = name
        self.colorRgb = colorRgb
        self.members = members
    }

    public var isFull: Bool { members.count >= Crew.maxMembers }

    public static func cleanName(_ text: String) -> String { Trip.plainText(text, max: maxName) }

    /// Tells which card in the binder is the one of a driver's car, without giving the car's id away.
    public static func carKey(_ carId: String) -> String { Sha256.hash(Array(carId.utf8)).prefix(carKeyBytes).hex }

    /// The same every time this phone joins the crew, so joining again never adds a second entry.
    static func memberId(secret: [UInt8], crewId: String) -> String {
        Sha256.hmac(key: secret, crewId.hexBytes).prefix(memberIdBytes).hex
    }
}

/// What this driver puts on a crew's list.
public struct CrewDriver {
    let name: String
    let carKey: String

    public init(name: String, carId: String?) {
        self.name = FriendCard.cleanDriver(name)
        carKey = carId.map(Crew.carKey) ?? ""
    }
}

/// A crew this driver is in.
public struct JoinedCrew: Equatable {
    public private(set) var crew: Crew
    /// This driver's own id on the list.
    public let me: String
    /// Drivers taken off the list on this phone.
    private(set) var hidden: Set<String>

    init(crew: Crew, me: String, hidden: Set<String> = []) {
        self.crew = crew
        self.me = me
        self.hidden = hidden
    }

    public var mine: CrewMember? { crew.members.first { $0.id == me } }
    public var others: [CrewMember] { crew.members.filter { $0.id != me } }

    /// Brings this driver's entry up to date. A name that was cleared on the card stays on the list.
    mutating func update(_ driver: CrewDriver) {
        let old = mine, name = driver.name.isEmpty ? old?.name ?? "" : driver.name
        if let old = old, old.name == name, old.carKey == driver.carKey { return }
        crew.members = [CrewMember(id: me, name: name, revision: JoinedCrew.next(old?.revision ?? 0), carKey: driver.carKey)] + others
    }

    /// Puts the list in `scan` together with this one, when it is for the same crew.
    mutating func merge(_ scan: CrewScan) {
        guard scan.crew.id == crew.id else { return }
        // A driver who shows their own code is there in person, so they are back on the list.
        if let from = scan.from { hidden.remove(from) }
        for theirs in scan.crew.members {
            let i = crew.members.firstIndex { $0.id == theirs.id }
            if theirs.id == me {
                // From before a new start on this phone. What is here counts, so it has to be the newest.
                guard let i = i, theirs.revision > crew.members[i].revision else { continue }
                let isSame = theirs.name == crew.members[i].name && theirs.carKey == crew.members[i].carKey
                crew.members[i].revision = isSame ? theirs.revision : JoinedCrew.next(theirs.revision)
            } else if hidden.contains(theirs.id) {
                continue
            } else if let i = i {
                if theirs.revision > crew.members[i].revision { crew.members[i] = theirs }
            } else if crew.members.count < Crew.maxListed {
                crew.members.append(theirs)
            }
        }
    }

    /// Takes a driver off the list on this phone, until they show their own code.
    mutating func remove(_ member: String) {
        guard member != me else { return }
        crew.members.removeAll { $0.id == member }
        hidden.insert(member)
    }

    private static func next(_ revision: Int) -> Int { min(revision, CrewCode.maxRevision - 1) + 1 }
}

/// Saved as the crew's code, so what comes out of a file is checked like what comes from a camera.
extension JoinedCrew: Codable {
    private enum Key: String, CodingKey { case code, hidden }

    public init(from decoder: Decoder) throws {
        let all = try decoder.container(keyedBy: Key.self)
        guard case .crew(let scan) = FriendCardCode.decode(try all.decode(String.self, forKey: .code)), let me = scan.from else {
            throw DecodingError.dataCorruptedError(forKey: .code, in: all, debugDescription: "Not a crew's code")
        }
        self.init(crew: scan.crew, me: me, hidden: Set((try? all.decode([String].self, forKey: .hidden)) ?? []))
    }

    public func encode(to encoder: Encoder) throws {
        var all = encoder.container(keyedBy: Key.self)
        try all.encode(CrewCode.encode(crew, from: me, maxBytes: .max), forKey: .code)
        try all.encode(hidden.sorted(), forKey: .hidden)
    }
}

/// The crews on this phone, the newest first.
public struct CrewBook: Equatable {
    public private(set) var crews: [JoinedCrew] = []
    /// Makes this phone's id in each crew. It never leaves the phone, except in the driver's own backup.
    private var secret: [UInt8]
    /// Entries of a file that could not be read.
    public private(set) var skipped = 0

    public init() { secret = CrewBook.random(16) }

    private static func random(_ count: Int) -> [UInt8] { (0..<count).map { _ in UInt8.random(in: 0...255) } }

    public func crew(_ id: String) -> JoinedCrew? { crews.first { $0.crew.id == id } }

    /// Starts a crew with only this driver in it.
    public mutating func start(_ name: String, colorRgb: UInt32, _ driver: CrewDriver) -> JoinedCrew {
        let clean = Crew.cleanName(name)
        return add(Crew(id: CrewBook.random(Crew.idBytes).hex, name: clean.isEmpty ? CrewCode.unnamed : clean, colorRgb: colorRgb, members: []), driver)
    }

    /// Joins a scanned crew, or updates its list when this driver is in it already. Nil when it is full.
    public mutating func join(_ scan: CrewScan, _ driver: CrewDriver) -> JoinedCrew? {
        if crew(scan.crew.id) != nil {
            merge(scan)
            return crew(scan.crew.id)
        }
        return canJoin(scan.crew) ? add(scan.crew, driver) : nil
    }

    /// Whether there is room, or this driver is on the list already, such as after leaving.
    public func canJoin(_ crew: Crew) -> Bool {
        let me = Crew.memberId(secret: secret, crewId: crew.id)
        return !crew.isFull || crew.members.contains { $0.id == me }
    }

    private mutating func add(_ crew: Crew, _ driver: CrewDriver) -> JoinedCrew {
        var new = JoinedCrew(crew: crew, me: Crew.memberId(secret: secret, crewId: crew.id))
        new.update(driver)
        crews.insert(new, at: 0)
        return new
    }

    /// Adds what a scan knows to the list of a crew this driver is in. Any other crew is ignored.
    public mutating func merge(_ scan: CrewScan) {
        guard let i = crews.firstIndex(where: { $0.crew.id == scan.crew.id }) else { return }
        crews[i].merge(scan)
    }

    /// Puts this driver's name and car on every list as they are now.
    public mutating func update(_ driver: CrewDriver) {
        for i in crews.indices { crews[i].update(driver) }
    }

    public mutating func remove(_ member: String, from id: String) {
        guard let i = crews.firstIndex(where: { $0.crew.id == id }) else { return }
        crews[i].remove(member)
    }

    /// Takes the crew off this phone. The others keep this driver on their lists.
    public mutating func leave(_ id: String) { crews.removeAll { $0.crew.id == id } }

    /// Brings back crews from a backup, keeping the ones that are here. Returns how many are new.
    public mutating func restore(_ backup: CrewBook) -> Int {
        // A phone without crews goes on as the driver in the backup.
        if crews.isEmpty { secret = backup.secret }
        let new = backup.crews.filter { crew($0.crew.id) == nil }
        crews += new
        return new.count
    }
}

extension CrewBook: Codable {
    private enum Key: String, CodingKey { case secret, crews }

    public init(from decoder: Decoder) throws {
        let all = try decoder.container(keyedBy: Key.self)
        let saved = try all.decode(String.self, forKey: .secret).hexBytes
        guard saved.count == 16 else { throw DecodingError.dataCorruptedError(forKey: .secret, in: all, debugDescription: "Not 16 bytes") }
        secret = saved
        let list = try all.decode(LossyList<JoinedCrew>.self, forKey: .crews)
        for crew in list.items where !crews.contains(where: { $0.crew.id == crew.crew.id }) { crews.append(crew) }
        skipped = list.skipped
    }

    public func encode(to encoder: Encoder) throws {
        var all = encoder.container(keyedBy: Key.self)
        try all.encode(secret.hex, forKey: .secret)
        try all.encode(crews, forKey: .crews)
    }
}

/// What a crew's code says.
public struct CrewScan: Equatable {
    public let crew: Crew
    /// The id of the driver who shows the code.
    public let from: String?

    public init(crew: Crew, from: String?) {
        self.crew = crew
        self.from = from
    }
}

/// The crew's QR code. Its bytes are agreed with the Android app and can't change after a release.
public enum CrewCode {
    static let kind: UInt8 = 4
    static let unnamed = "My crew"
    static let maxRevision = Int(Int32.max)
    /// What a code may hold, so it stays easy to scan.
    public static let maxQrBytes = 700

    /// The link code is only between two Android phones, so it is skipped here.
    private enum Tag { static let id: UInt8 = 1, name: UInt8 = 2, color: UInt8 = 3, member: UInt8 = 4, from: UInt8 = 5 }
    private enum MemberTag { static let id: UInt8 = 1, name: UInt8 = 2, revision: UInt8 = 3, car: UInt8 = 4 }

    /// The crew as the driver `from` shows it. Drivers who don't fit are left out, but never that one.
    public static func encode(_ crew: Crew, from: String, maxBytes: Int = maxQrBytes) -> String {
        var out: [UInt8] = [FriendCardCode.format, kind]
        func field(_ tag: UInt8, _ value: [UInt8]) -> [UInt8] {
            value.isEmpty ? [] : [tag] + FriendCardCode.number(UInt64(value.count)) + value
        }
        out += field(Tag.id, crew.id.hexBytes)
        out += field(Tag.name, Array(crew.name.utf8))
        out += field(Tag.color, FriendCardCode.number(UInt64(crew.colorRgb & 0xFFFFFF)))
        out += field(Tag.from, from.hexBytes)
        for member in crew.members.filter({ $0.id == from }) + crew.members.filter({ $0.id != from }) {
            let packed = field(Tag.member, field(MemberTag.id, member.id.hexBytes) + field(MemberTag.name, Array(member.name.utf8))
                + field(MemberTag.revision, FriendCardCode.number(UInt64(max(0, member.revision)))) + field(MemberTag.car, member.carKey.hexBytes))
            if member.id == from || out.count + packed.count <= maxBytes { out += packed }
        }
        return FriendCardCode.prefix + Base45.encode(out)
    }

    static func read(_ whole: FriendCardCode.Reader) -> CrewScan? {
        var reader = whole
        var crew = Crew(id: "", name: unnamed, colorRgb: Crew.colors[0], members: []), id = "", from: String?
        while !reader.isAtEnd {
            guard let tag = reader.byte(), let length = reader.number(), var value = reader.slice(length) else { return nil }
            switch tag {
            case Tag.id:
                guard value.bytes.count == Crew.idBytes else { return nil }
                id = value.hex()
            case Tag.name:
                let name = Crew.cleanName(value.text())
                crew.name = name.isEmpty ? unnamed : name
            case Tag.color:
                guard let color = value.number() else { return nil }
                crew.colorRgb = UInt32(color & 0xFFFFFF)
            case Tag.from:
                guard value.bytes.count == Crew.memberIdBytes else { return nil }
                from = value.hex()
            case Tag.member where crew.members.count < Crew.maxListed:
                guard let member = member(value) else { return nil }
                if !crew.members.contains(where: { $0.id == member.id }) { crew.members.append(member) }
            default: break
            }
        }
        guard !id.isEmpty else { return nil }
        return CrewScan(crew: Crew(id: id, name: crew.name, colorRgb: crew.colorRgb, members: crew.members), from: from)
    }

    private static func member(_ whole: FriendCardCode.Reader) -> CrewMember? {
        var reader = whole
        var id = "", name = "", revision = 0, car = ""
        while !reader.isAtEnd {
            guard let tag = reader.byte(), let length = reader.number(), var value = reader.slice(length) else { return nil }
            switch tag {
            case MemberTag.id:
                guard value.bytes.count == Crew.memberIdBytes else { return nil }
                id = value.hex()
            case MemberTag.name: name = FriendCard.cleanDriver(value.text())
            case MemberTag.revision:
                guard let number = value.number() else { return nil }
                revision = Int(min(number, UInt64(maxRevision)))
            case MemberTag.car:
                guard value.bytes.count == Crew.carKeyBytes else { return nil }
                car = value.hex()
            default: break
            }
        }
        return id.isEmpty ? nil : CrewMember(id: id, name: name, revision: revision, carKey: car)
    }
}

extension Collection where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

extension String {
    /// Empty when this isn't hex.
    var hexBytes: [UInt8] {
        let digits = utf8.map { Character(UnicodeScalar($0)).hexDigitValue }
        guard digits.count % 2 == 0, !digits.contains(nil) else { return [] }
        return stride(from: 0, to: digits.count, by: 2).map { UInt8((digits[$0] ?? 0) << 4 | (digits[$0 + 1] ?? 0)) }
    }
}

/// SHA-256. Apple's own is not there when the rules are tested on Linux. It only makes short ids here.
enum Sha256 {
    private static let primes = (2...311).filter { n in !(2..<n).contains { n % $0 == 0 } }
    /// The first 32 bits behind the point of a root.
    private static func fraction(_ root: Double) -> UInt32 { UInt32((root - root.rounded(.down)) * 4_294_967_296) }
    private static let start = primes.prefix(8).map { fraction(Double($0).squareRoot()) }
    private static let rounds = primes.map { fraction(cbrt(Double($0))) }

    static func hash(_ message: [UInt8]) -> [UInt8] {
        var bytes = message + [0x80]
        bytes += [UInt8](repeating: 0, count: (120 - bytes.count % 64) % 64)
        bytes += (0..<8).map { UInt8(truncatingIfNeeded: UInt64(message.count * 8) >> UInt64(56 - 8 * $0)) }
        func turn(_ x: UInt32, _ by: UInt32) -> UInt32 { x >> by | x << (32 - by) }
        var state = start
        for block in stride(from: 0, to: bytes.count, by: 64) {
            var w = (0..<16).map { i in (0..<4).reduce(UInt32(0)) { $0 << 8 | UInt32(bytes[block + i * 4 + $1]) } }
            for i in 16..<64 {
                let a = w[i - 15], b = w[i - 2]
                w.append(w[i - 16] &+ (turn(a, 7) ^ turn(a, 18) ^ a >> 3) &+ w[i - 7] &+ (turn(b, 17) ^ turn(b, 19) ^ b >> 10))
            }
            var s = state
            for i in 0..<64 {
                let choice = (s[4] & s[5]) ^ (~s[4] & s[6]), most = (s[0] & s[1]) ^ (s[0] & s[2]) ^ (s[1] & s[2])
                let one = s[7] &+ (turn(s[4], 6) ^ turn(s[4], 11) ^ turn(s[4], 25)) &+ choice &+ rounds[i] &+ w[i]
                let two = (turn(s[0], 2) ^ turn(s[0], 13) ^ turn(s[0], 22)) &+ most
                s = [one &+ two, s[0], s[1], s[2], s[3] &+ one, s[4], s[5], s[6]]
            }
            state = zip(state, s).map { $0 &+ $1 }
        }
        return state.flatMap { word in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: word >> UInt32($0)) } }
    }

    static func hmac(key: [UInt8], _ message: [UInt8]) -> [UInt8] {
        let block = (key.count > 64 ? hash(key) : key) + [UInt8](repeating: 0, count: 64 - min(64, key.count > 64 ? 32 : key.count))
        return hash(block.map { $0 ^ 0x5C } + hash(block.map { $0 ^ 0x36 } + message))
    }
}
