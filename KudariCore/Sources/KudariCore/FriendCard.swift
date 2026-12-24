import Foundation

/// How rare a card is, from the car's level.
public enum CardRarity: Int, CaseIterable {
    case stock = 1
    case street = 10
    case sport = 25
    case race = 50
    case legend = 75

    public var label: String {
        switch self {
        case .stock: return "Stock"
        case .street: return "Street"
        case .sport: return "Sport"
        case .race: return "Race"
        case .legend: return "Legend"
        }
    }

    public var rgb: UInt32 {
        switch self {
        case .stock: return 0xA1A1AA
        case .street: return 0x4ADE80
        case .sport: return 0x38BDF8
        case .race: return 0xC084FC
        case .legend: return 0xFBBF24
        }
    }

    /// One to five.
    public var stars: Int { (CardRarity.allCases.firstIndex(of: self) ?? 0) + 1 }

    public static func at(level: Int) -> CardRarity { allCases.last { level >= $0.rawValue } ?? .stock }
}

/// How shiny a card is. Each finish unlocks at a level, so a shiny card has been earned.
public enum CardFinish: String, CaseIterable, Codable {
    case plain, foil, holo

    public var label: String { self == .holo ? "Holofoil" : rawValue.capitalized }

    public var fromLevel: Int {
        switch self {
        case .plain: return 1
        case .foil: return 25
        case .holo: return 50
        }
    }

    /// The shiniest finish a car on this level has unlocked.
    public static func unlocked(at level: Int) -> CardFinish { allCases.last { level >= $0.fromLevel } ?? .plain }
}

/// A number a card can show. The raw value is what the QR code carries, so it must never change.
public enum CardStat: UInt8, CaseIterable, Codable {
    case drives = 1
    /// In meters, so each phone shows it in its own units.
    case distance = 2
    /// In meters.
    case newRoad = 3

    public var label: String {
        switch self {
        case .drives: return "Drives"
        case .distance: return "Distance"
        case .newRoad: return "New roads"
        }
    }
}

/// How the driver's own cards look.
public struct CardStyle: Codable, Equatable {
    /// What the card shows, in order.
    public var stats: [CardStat] = [.distance, .drives, .newRoad]
    /// Nil for the color of the car's rarity.
    public var accentRgb: UInt32?
    /// Nil for the shiniest finish the car has unlocked.
    public var finish: CardFinish?

    public init() {}
}

/// Tells which picture belongs to a card: its checksum and how many bytes it has.
public struct CardPicture: Hashable {
    public let checksum: UInt32
    public let bytes: Int

    public init(checksum: UInt32, bytes: Int) {
        self.checksum = checksum
        self.bytes = bytes
    }

    public init(_ data: Data) { self.init(checksum: FriendCardCode.checksum(data), bytes: data.count) }
}

/// A car as its owner shares it with a friend, face to face. It holds only what is printed on the
/// card. Where and when the car was driven and its routes are never part of it.
public struct FriendCard: Equatable {
    public struct Stat: Equatable {
        public let stat: CardStat
        public let value: Int64
    }

    /// The owner's car id, so scanning a car again updates its card instead of adding another.
    public var id: String
    /// The name the owner chose for their cards, or empty.
    public var driver = ""
    public var carName = ""
    /// The ready-made car, or empty for the owner's own picture.
    public var presetKey = ""
    public var backgroundKey = ""
    public var xp = 0
    /// What the card shows, in the owner's order.
    public var stats: [Stat] = []
    public var isBetaTester = false
    /// A cut-out of the owner's own car.
    public var picture: CardPicture?
    /// The owner's own background. Without a ready-made car and a cut-out it is a photo of the real car.
    public var scene: CardPicture?
    public var finishKey = ""
    public var accentRgb: UInt32?
    /// A social media handle as text, such as "Instagram @name". It is never made into a link.
    public var social: Social?

    public struct Social: Equatable {
        public let platform: UInt8
        public let handle: String
        static let platforms = ["Instagram", "TikTok", "YouTube", "X", "Snapchat", "Facebook", "Discord", "Twitch"]

        /// Nil for an unknown platform and for anything that isn't a plain handle, such as a link.
        init?(platform: UInt8, handle: String) {
            guard (1...Social.platforms.count).contains(Int(platform)),
                  handle.range(of: "^[A-Za-z0-9._-]{1,32}$", options: .regularExpression) == handle.startIndex..<handle.endIndex
            else { return nil }
            self.platform = platform
            self.handle = handle
        }

        public var text: String { "\(Social.platforms[Int(platform) - 1]) @\(handle)" }
    }

    init(id: String) { self.id = id }

    /// The card for one of the driver's own cars. Its own chibi picture travels as `art`, and a photo
    /// of the real car, which takes its place, as `photo`. Without either, friends see a ready-made car.
    public init(_ car: GarageCar, _ progress: GarageProgress, driver: String, style: CardStyle, art: Data? = nil, photo: Data?) {
        id = car.id
        self.driver = FriendCard.cleanDriver(driver)
        carName = FriendCard.cleanCarName(car.name)
        presetKey = photo != nil || (car.preset == nil && art != nil) ? "" : (car.preset ?? .standIn).key
        backgroundKey = car.scene.rawValue
        xp = progress.xp
        stats = style.stats.map { stat in
            switch stat {
            case .drives: return Stat(stat: stat, value: Int64(progress.drives))
            case .distance: return Stat(stat: stat, value: Int64(progress.miles * 1609.344))
            case .newRoad: return Stat(stat: stat, value: Int64(progress.newRoadMiles * 1609.344))
            }
        }
        scene = photo.map(CardPicture.init)
        picture = presetKey.isEmpty && photo == nil ? art.map(CardPicture.init) : nil
        finishKey = style.finish?.rawValue ?? ""
        accentRgb = style.accentRgb
    }

    public var level: Int { GarageXp.levelAndRest(xp).level }
    public var rank: GarageRank { .at(level: level) }
    public var rarity: CardRarity { .at(level: level) }
    public var preset: GaragePreset? { GaragePreset.all.first { $0.key == presetKey } }
    public var room: GarageScene { GarageScene(rawValue: backgroundKey) ?? .garage }

    /// The owner's finish, but never one the car has not unlocked.
    public var finish: CardFinish {
        let best = CardFinish.unlocked(at: level)
        guard let picked = CardFinish(rawValue: finishKey), picked.fromLevel <= best.fromLevel else { return best }
        return picked
    }

    public static func cleanDriver(_ text: String) -> String { Trip.plainText(text, max: 24) }

    static func cleanCarName(_ text: String) -> String {
        let name = Trip.plainText(text, max: 40)
        return name.isEmpty ? "My car" : name
    }
}

/// Packs a `FriendCard` into QR codes and reads it back, exactly like the Android app, so the two
/// can scan each other. Every code is `KUDARI:` and then Base45 text. The bytes are the format
/// version, the kind of code, and its content: a card as tagged fields, or one piece of a picture
/// that is too big for a single code.
public enum FriendCardCode {
    public static let prefix = "KUDARI:"
    static let format: UInt8 = 1
    /// The largest photo that is sent as QR codes.
    public static let maxSceneBytes = 9_000
    static let pieceBytes = 300
    private static let maxPieces = 64
    private static let maxPieceBytes = 4_000
    private static let maxCarBytes = 60_000
    private static let maxPictureBytes = 90_000

    private enum Kind { static let card: UInt8 = 1, piece: UInt8 = 2, link: UInt8 = 3 }

    private enum Tag {
        static let id: UInt8 = 1, driver: UInt8 = 2, carName: UInt8 = 3, preset: UInt8 = 4, background: UInt8 = 5
        static let xp: UInt8 = 6, stats: UInt8 = 7, betaTester: UInt8 = 8, picture: UInt8 = 9, finish: UInt8 = 10
        static let accent: UInt8 = 11, social: UInt8 = 12, scene: UInt8 = 13
    }

    public struct Piece {
        let checksum: UInt32
        let index: Int
        let count: Int
        let data: Data
    }

    public enum Scan {
        case card(FriendCard)
        case piece(Piece)
        case group(GroupCode.Head)
        /// An Android phone waiting to swap over Google's phone-to-phone link, which iPhones can't join.
        case link
        /// Made by a newer Kudari that this one can't read.
        case needsUpdate
        case notACard
    }

    // MARK: Writing

    public static func encode(_ card: FriendCard) -> String {
        var out: [UInt8] = [format, Kind.card]
        func field(_ tag: UInt8, _ value: [UInt8]) {
            out.append(tag)
            out += number(UInt64(value.count))
            out += value
        }
        func text(_ tag: UInt8, _ value: String) {
            if !value.isEmpty { field(tag, Array(value.utf8)) }
        }
        func picture(_ tag: UInt8, _ value: CardPicture?) {
            if let value = value { field(tag, number(UInt64(value.checksum)) + number(UInt64(value.bytes))) }
        }
        text(Tag.id, card.id)
        text(Tag.driver, card.driver)
        text(Tag.carName, card.carName)
        text(Tag.preset, card.presetKey)
        text(Tag.background, card.backgroundKey)
        field(Tag.xp, number(UInt64(max(0, card.xp))))
        field(Tag.stats, card.stats.flatMap { [$0.stat.rawValue] + number(UInt64(max(0, $0.value))) })
        if card.isBetaTester { field(Tag.betaTester, []) }
        picture(Tag.picture, card.picture)
        picture(Tag.scene, card.scene)
        text(Tag.finish, card.finishKey)
        if let accent = card.accentRgb { field(Tag.accent, number(UInt64(accent & 0xFFFFFF))) }
        if let social = card.social { field(Tag.social, [social.platform] + Array(social.handle.utf8)) }
        return prefix + Base45.encode(out)
    }

    /// The codes that carry a picture, in order.
    public static func encode(picture: Data) -> [String] {
        let sum = checksum(picture), bytes = [UInt8](picture)
        let count = pieces(bytes.count)
        return (0..<count).map { i in
            var out: [UInt8] = [format, Kind.piece]
            out += [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: sum >> UInt32($0)) }
            out += [UInt8(i), UInt8(count)]
            out += bytes[(i * pieceBytes)..<min(bytes.count, (i + 1) * pieceBytes)]
            return prefix + Base45.encode(out)
        }
    }

    static func pieces(_ bytes: Int) -> Int { (bytes + pieceBytes - 1) / pieceBytes }

    /// The order to show the codes in for one round: 0 is the card, the rest are pieces. It is mixed
    /// up each round, so a piece missed once doesn't keep falling on the same bad moment, and the
    /// card comes back often so that a friend sees it straight away.
    public static func playOrder(pieces: Int) -> [Int] {
        guard pieces > 0 else { return [0] }
        return Array(1...pieces).shuffled().enumerated().flatMap { $0.offset % 8 == 0 ? [0, $0.element] : [$0.element] }
    }

    // MARK: Reading

    public static func decode(_ text: String) -> Scan {
        guard text.hasPrefix(prefix), let bytes = Base45.decode(text.dropFirst(prefix.count)), bytes.count >= 2 else { return .notACard }
        guard bytes[0] <= format else { return .needsUpdate }
        switch bytes[1] {
        case Kind.card: return card(Reader(bytes[2...])).map(Scan.card) ?? .notACard
        case Kind.piece: return piece(bytes).map(Scan.piece) ?? .notACard
        case Kind.link: return .link
        case GroupCode.kind: return GroupCode.head(Reader(bytes[2...])).map(Scan.group) ?? .notACard
        default: return .needsUpdate
        }
    }

    private static func piece(_ bytes: [UInt8]) -> Piece? {
        guard bytes.count >= 9 else { return nil }
        let sum = bytes[2...5].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let index = Int(bytes[6]), count = Int(bytes[7])
        guard (1...maxPieces).contains(count), index < count, bytes.count - 8 <= maxPieceBytes else { return nil }
        return Piece(checksum: sum, index: index, count: count, data: Data(bytes[8...]))
    }

    private static func card(_ whole: Reader) -> FriendCard? {
        var reader = whole
        var card = FriendCard(id: "")
        card.carName = FriendCard.cleanCarName("")
        while !reader.isAtEnd {
            guard let tag = reader.byte(), let length = reader.number(), var value = reader.slice(length) else { return nil }
            switch tag {
            case Tag.id: card.id = value.text()
            case Tag.driver: card.driver = FriendCard.cleanDriver(value.text())
            case Tag.carName: card.carName = FriendCard.cleanCarName(value.text())
            case Tag.preset: card.presetKey = String(value.text().prefix(32))
            case Tag.background: card.backgroundKey = String(value.text().prefix(32))
            case Tag.finish: card.finishKey = String(value.text().prefix(32))
            case Tag.betaTester: card.isBetaTester = true
            case Tag.xp:
                guard let xp = value.number() else { return nil }
                card.xp = Int(min(xp, UInt64(Int32.max)))
            case Tag.stats:
                var stats: [FriendCard.Stat] = []
                while !value.isAtEnd {
                    guard let code = value.byte(), let amount = value.number() else { return nil }
                    // A kind of number that only a newer Kudari knows is left out.
                    guard let stat = CardStat(rawValue: code), !stats.contains(where: { $0.stat == stat }) else { continue }
                    stats.append(FriendCard.Stat(stat: stat, value: Int64(clamping: amount)))
                }
                card.stats = stats
            case Tag.picture, Tag.scene:
                guard let sum = value.number(), let size = value.number() else { return nil }
                // The card still works without a picture this version can't take.
                guard sum <= UInt64(UInt32.max), (1...UInt64(tag == Tag.picture ? maxCarBytes : maxPictureBytes)).contains(size) else { continue }
                let picture = CardPicture(checksum: UInt32(sum), bytes: Int(size))
                if tag == Tag.picture { card.picture = picture } else { card.scene = picture }
            case Tag.accent:
                guard let accent = value.number() else { return nil }
                card.accentRgb = UInt32(accent & 0xFFFFFF)
            case Tag.social:
                guard let platform = value.byte() else { return nil }
                card.social = FriendCard.Social(platform: platform, handle: value.text())
            default: break
            }
        }
        return GarageCar.isPlainId(card.id) ? card : nil
    }

    /// Seven bits a byte, lowest first; the top bit says that more follow.
    static func number(_ value: UInt64) -> [UInt8] {
        var rest = value, out: [UInt8] = []
        while rest > 0x7F {
            out.append(UInt8(rest & 0x7F) | 0x80)
            rest >>= 7
        }
        return out + [UInt8(rest)]
    }

    struct Reader {
        private var rest: ArraySlice<UInt8>
        init(_ bytes: ArraySlice<UInt8>) { rest = bytes }

        var isAtEnd: Bool { rest.isEmpty }
        mutating func byte() -> UInt8? { rest.popFirst() }

        mutating func number() -> UInt64? {
            var value: UInt64 = 0
            for shift in stride(from: UInt64(0), through: 56, by: 7) {
                guard let next = byte() else { return nil }
                value |= UInt64(next & 0x7F) << shift
                if next & 0x80 == 0 { return value }
            }
            return nil
        }

        mutating func slice(_ length: UInt64) -> Reader? {
            guard length <= UInt64(rest.count) else { return nil }
            defer { rest = rest.dropFirst(Int(length)) }
            return Reader(rest.prefix(Int(length)))
        }

        var bytes: [UInt8] { Array(rest) }
        func text() -> String { String(decoding: rest, as: UTF8.self) }
        func hex() -> String { rest.map { String(format: "%02x", $0) }.joined() }
    }

    /// CRC-32, as in zip files.
    static func checksum(_ data: Data) -> UInt32 {
        var sum: UInt32 = 0xFFFF_FFFF
        for byte in data {
            sum ^= UInt32(byte)
            for _ in 0..<8 { sum = sum & 1 == 1 ? sum >> 1 ^ 0xEDB8_8320 : sum >> 1 }
        }
        return ~sum
    }
}

/// Base45 (RFC 9285): two bytes become three characters that QR codes store compactly.
enum Base45 {
    private static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:".utf8)

    static func encode(_ bytes: [UInt8]) -> String {
        var out: [UInt8] = []
        for i in stride(from: 0, to: bytes.count, by: 2) {
            let isPair = i + 1 < bytes.count
            let n = isPair ? Int(bytes[i]) << 8 | Int(bytes[i + 1]) : Int(bytes[i])
            out += [alphabet[n % 45], alphabet[n / 45 % 45]]
            if isPair { out.append(alphabet[n / 2025]) }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func decode(_ text: Substring) -> [UInt8]? {
        var digits: [Int] = []
        for character in text.utf8 {
            guard let digit = alphabet.firstIndex(of: character) else { return nil }
            digits.append(digit)
        }
        guard digits.count % 3 != 1 else { return nil }
        var out: [UInt8] = []
        for i in stride(from: 0, to: digits.count, by: 3) {
            let low = digits[i] + digits[i + 1] * 45
            if i + 2 < digits.count {
                let n = low + digits[i + 2] * 2025
                guard n <= 0xFFFF else { return nil }
                out += [UInt8(n >> 8), UInt8(n & 0xFF)]
            } else {
                guard low <= 0xFF else { return nil }
                out.append(UInt8(low))
            }
        }
        return out
    }
}

/// Collects what the camera reads off a friend's phone until the card and its pictures are complete.
public final class FriendCardReceiver {
    public struct State {
        public let card: FriendCard
        /// Picture pieces that are in, out of `total`, which is 0 when none are needed.
        public let have: Int
        public let total: Int
        public let isDone: Bool
        /// Complete pictures by their checksum.
        public let pictures: [UInt32: Data]
    }

    private var card: FriendCard?
    private let pieces = PieceCollector()

    public init() {}

    /// What is known after adding a scan, or nil while no card has been read.
    public func accept(_ scan: FriendCardCode.Scan) -> State? {
        switch scan {
        case .card(let new): card = new
        case .piece(let piece): pieces.add(piece)
        default: break
        }
        guard let card = card else { return nil }
        let wanted = [card.picture, card.scene].compactMap { $0 }
        var have = 0, total = 0
        var pictures: [UInt32: Data] = [:]
        for picture in wanted {
            let state = pieces.state(of: picture)
            total += state.total
            have += state.have
            pictures[picture.checksum] = pieces.whole(picture)
        }
        return State(card: card, have: have, total: total, isDone: wanted.allSatisfy { pictures[$0.checksum] != nil }, pictures: pictures)
    }
}

/// Puts together what is too big for one code.
final class PieceCollector {
    private var pieces: [UInt32: [Data?]] = [:]
    private var complete: [UInt32: Data] = [:]

    func add(_ piece: FriendCardCode.Piece) {
        guard complete[piece.checksum] == nil else { return }
        // Pieces of other codes the camera passed over are dropped at some point.
        if pieces[piece.checksum] == nil, pieces.count >= 4 { pieces.removeAll() }
        if pieces[piece.checksum]?.count != piece.count { pieces[piece.checksum] = Array(repeating: nil, count: piece.count) }
        pieces[piece.checksum]?[piece.index] = piece.data
    }

    func state(of picture: CardPicture) -> (have: Int, total: Int) {
        putTogether(picture)
        let count = FriendCardCode.pieces(picture.bytes)
        return (complete[picture.checksum] != nil ? count : min(count, pieces[picture.checksum]?.filter { $0 != nil }.count ?? 0), count)
    }

    func whole(_ picture: CardPicture) -> Data? {
        putTogether(picture)
        return complete[picture.checksum]
    }

    private func putTogether(_ picture: CardPicture) {
        guard complete[picture.checksum] == nil, let parts = pieces[picture.checksum], !parts.contains(where: { $0 == nil }) else { return }
        let whole = parts.reduce(into: Data()) { $0.append($1 ?? Data()) }
        pieces[picture.checksum] = nil
        // A damaged picture is collected again from the start.
        if whole.count == picture.bytes, FriendCardCode.checksum(whole) == picture.checksum { complete[picture.checksum] = whole }
    }
}

/// A friend's card in the binder. The scanned text is what is kept, so a later Kudari also reads the
/// fields this one doesn't know yet.
public struct BinderCard: Codable, Equatable {
    public let code: String
    public let metAtMs: Int64
    public let updatedAtMs: Int64

    public var card: FriendCard? {
        if case .card(let card) = FriendCardCode.decode(code) { return card }
        return nil
    }

    /// The binder after scanning `code`: a car that is already in it gets its new card and keeps the
    /// day it was first met. The newest card comes first.
    public static func adding(_ code: String, to cards: [BinderCard], nowMs: Int64) -> [BinderCard] {
        guard case .card(let new) = FriendCardCode.decode(code) else { return cards }
        let old = cards.first { $0.card?.id == new.id }
        return [BinderCard(code: code, metAtMs: old?.metAtMs ?? nowMs, updatedAtMs: nowMs)] + cards.filter { $0 != old }
    }
}
