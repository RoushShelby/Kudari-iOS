import Foundation

/// A few drivers who meet up. There is no server: each phone keeps its own copy, and scanning the
/// group's code on another phone brings the two copies together. Whoever has the code can join.
public struct DriverGroup: Codable, Equatable {
    public struct Member: Codable, Equatable {
        /// Random and only for this group, because a car's id is copied along with a backup.
        public let id: String
        /// The driver's card without pictures, as QR text.
        public var card: String
        /// When the member last changed something, by their own clock. The newest card counts.
        public var updatedAtMs: Int64
        public var hasLeft: Bool

        public init(id: String = DriverGroup.randomId(bytes: 8), card: FriendCard, updatedAtMs: Int64, hasLeft: Bool = false) {
            self.id = id
            var plain = card
            plain.picture = nil
            plain.scene = nil
            plain.social = nil
            self.card = FriendCardCode.encode(plain)
            self.updatedAtMs = updatedAtMs
            self.hasLeft = hasLeft
        }

        init?(id: String, code: String, updatedAtMs: Int64, hasLeft: Bool) {
            guard case .card = FriendCardCode.decode(code) else { return nil }
            self.id = id
            card = code
            self.updatedAtMs = updatedAtMs
            self.hasLeft = hasLeft
        }

        public var friendCard: FriendCard? {
            if case .card(let card) = FriendCardCode.decode(card) { return card }
            return nil
        }
    }

    public static let maxMembers = 40

    /// Long and random, so only someone who scanned the code knows it.
    public let id: String
    public var name: String
    public var colorRgb: UInt32
    /// This phone's own member.
    public let myId: String
    public private(set) var members: [Member]

    public init(name: String, colorRgb: UInt32, me: FriendCard, nowMs: Int64) {
        id = DriverGroup.randomId(bytes: 16)
        self.name = DriverGroup.cleanName(name)
        self.colorRgb = colorRgb & 0xFFFFFF
        let member = Member(card: me, updatedAtMs: nowMs)
        myId = member.id
        members = [member]
    }

    /// Joins a group that was scanned.
    public init(joining other: Shared, me: FriendCard, nowMs: Int64) {
        id = other.id
        name = other.name
        colorRgb = other.colorRgb
        let member = Member(card: me, updatedAtMs: nowMs)
        myId = member.id
        members = [member]
        merge(other, nowMs: nowMs)
    }

    public static func cleanName(_ text: String) -> String {
        let name = Trip.plainText(text, max: 30)
        return name.isEmpty ? "My group" : name
    }

    public static func randomId(bytes: Int) -> String {
        (0..<bytes).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }

    /// Who is in it now, the one with the most XP first.
    public var drivers: [(member: Member, card: FriendCard)] {
        members.filter { !$0.hasLeft }.compactMap { member in member.friendCard.map { (member, $0) } }
            .sorted { ($0.card.xp, $1.member.id) > ($1.card.xp, $0.member.id) }
    }

    /// What everyone's cars earned together.
    public var xp: Int { drivers.reduce(0) { $0 + $1.card.xp } }

    /// Takes a driver out, here and on every phone that scans this one. They are back once their own
    /// phone has a newer card.
    public mutating func remove(_ member: String, nowMs: Int64) {
        guard member != myId, let i = members.firstIndex(where: { $0.id == member }) else { return }
        members[i].hasLeft = true
        members[i].updatedAtMs = max(nowMs, members[i].updatedAtMs + 1)
    }

    /// Puts this phone's newest card in. Returns false when nothing changed.
    @discardableResult
    public mutating func updateMe(_ card: FriendCard, nowMs: Int64) -> Bool {
        guard let i = members.firstIndex(where: { $0.id == myId }) else { return false }
        let new = Member(id: myId, card: card, updatedAtMs: nowMs)
        guard new.card != members[i].card || members[i].hasLeft else { return false }
        members[i] = new
        return true
    }

    /// Adds what another phone knows about the same group. Returns how many drivers are new here.
    @discardableResult
    public mutating func merge(_ other: Shared, nowMs: Int64) -> Int {
        guard other.id == id else { return 0 }
        var added = 0
        // This phone knows best about its own driver.
        for var member in other.members where member.id != myId {
            // A clock that is far ahead would otherwise win forever.
            member.updatedAtMs = min(member.updatedAtMs, nowMs)
            if let i = members.firstIndex(where: { $0.id == member.id }) {
                if member.updatedAtMs > members[i].updatedAtMs { members[i] = member }
            } else if members.count < DriverGroup.maxMembers {
                members.append(member)
                added += member.hasLeft ? 0 : 1
            }
        }
        return added
    }

    /// What a code says about a group.
    public struct Shared: Equatable {
        public let id: String
        public let name: String
        public let colorRgb: UInt32
        public let members: [Member]

        public init(id: String, name: String, colorRgb: UInt32, members: [Member]) {
            self.id = id
            self.name = name
            self.colorRgb = colorRgb
            self.members = members
        }
    }

    /// The group as its code says it, for showing it on another phone.
    public var shared: Shared { Shared(id: id, name: name, colorRgb: colorRgb, members: members) }
}

/// The group's QR codes. The first one names the group and says which member list belongs to it; the
/// list itself travels in the pieces that also carry pictures. The Android app doesn't know this kind
/// yet and asks for an update. Nothing else in the app depends on how the bytes are laid out.
public enum GroupCode {
    static let kind: UInt8 = 4
    private static let maxListBytes = 15_000
    private enum Tag { static let id: UInt8 = 1, name: UInt8 = 2, color: UInt8 = 3, list: UInt8 = 4 }

    /// The first code of a group.
    public struct Head: Equatable {
        let id: String
        let name: String
        let colorRgb: UInt32
        let list: CardPicture
    }

    /// Every code of a group, the first one first.
    public static func encode(_ group: DriverGroup) -> [String] {
        let list = Data(write(group.members)), sum = CardPicture(list)
        var out: [UInt8] = [FriendCardCode.format, kind]
        func field(_ tag: UInt8, _ value: [UInt8]) { out += [tag] + FriendCardCode.number(UInt64(value.count)) + value }
        field(Tag.id, bytes(group.id))
        field(Tag.name, Array(group.name.utf8))
        field(Tag.color, FriendCardCode.number(UInt64(group.colorRgb)))
        field(Tag.list, FriendCardCode.number(UInt64(sum.checksum)) + FriendCardCode.number(UInt64(sum.bytes)))
        return [FriendCardCode.prefix + Base45.encode(out)] + FriendCardCode.encode(picture: list)
    }

    private static func write(_ members: [DriverGroup.Member]) -> [UInt8] {
        members.flatMap { member -> [UInt8] in
            let card = Base45.decode(member.card.dropFirst(FriendCardCode.prefix.count)) ?? []
            return bytes(member.id) + [member.hasLeft ? 1 : 0] + FriendCardCode.number(UInt64(max(0, member.updatedAtMs)))
                + FriendCardCode.number(UInt64(card.count)) + card
        }
    }

    static func head(_ whole: FriendCardCode.Reader) -> Head? {
        var reader = whole
        var id = "", name = "", color: UInt32 = 0xEA580C, list: CardPicture?
        while !reader.isAtEnd {
            guard let tag = reader.byte(), let length = reader.number(), var value = reader.slice(length) else { return nil }
            switch tag {
            case Tag.id: id = value.hex()
            case Tag.name: name = value.text()
            case Tag.color: color = UInt32((value.number() ?? 0) & 0xFFFFFF)
            case Tag.list:
                guard let sum = value.number(), sum <= UInt64(UInt32.max), let size = value.number(), (1...UInt64(maxListBytes)).contains(size) else { return nil }
                list = CardPicture(checksum: UInt32(sum), bytes: Int(size))
            default: break
            }
        }
        guard id.count == 32, let found = list else { return nil }
        return Head(id: id, name: DriverGroup.cleanName(name), colorRgb: color, list: found)
    }

    /// The members in a list, or nil when it can't be read.
    static func members(_ data: Data) -> [DriverGroup.Member]? {
        var reader = FriendCardCode.Reader(ArraySlice(data)), out: [DriverGroup.Member] = []
        while !reader.isAtEnd {
            guard let id = reader.slice(8)?.hex(), let state = reader.byte(), let time = reader.number(), let length = reader.number(),
                  let card = reader.slice(length)
            else { return nil }
            guard out.count < DriverGroup.maxMembers, !out.contains(where: { $0.id == id }), let member = DriverGroup.Member(
                id: id, code: FriendCardCode.prefix + Base45.encode(card.bytes), updatedAtMs: Int64(clamping: time), hasLeft: state & 1 == 1
            ) else { continue }
            out.append(member)
        }
        return out.isEmpty ? nil : out
    }

    private static func bytes(_ hex: String) -> [UInt8] {
        let digits = Array(hex)
        return stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
    }
}

/// Collects a group's codes until its member list is complete.
public final class GroupReceiver {
    private var head: GroupCode.Head?
    private let pieces = PieceCollector()

    public init() {}

    /// The name and how much of the list is in, or nil while the first code is missing. `group` comes with the last piece.
    public func accept(_ scan: FriendCardCode.Scan) -> (name: String, have: Int, total: Int, group: DriverGroup.Shared?)? {
        switch scan {
        case .group(let new): head = new
        case .piece(let piece): pieces.add(piece)
        default: break
        }
        guard let head = head else { return nil }
        let state = pieces.state(of: head.list)
        let members = pieces.whole(head.list).flatMap(GroupCode.members)
        return (head.name, state.have, state.total, members.map { DriverGroup.Shared(id: head.id, name: head.name, colorRgb: head.colorRgb, members: $0) })
    }
}
