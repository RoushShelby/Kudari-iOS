import Foundation

/// Everything in a backup besides the drives. It is one more part of the drives' file, which the
/// Android app skips. What can't be read is left out, and names that become files are checked.
public struct PhoneBackup: Codable, Equatable {
    public var cars: [GarageCar] = []
    public var activeCarId = ""
    public var showsCarOnMap = true
    /// Photos of the driver's own cars, by car id.
    public var photos: [String: Data] = [:]
    /// Their cut-out chibi pictures, by car id.
    public var art: [String: Data] = [:]
    public var stages: [Stage] = []
    public var home: Place?
    public var favorites: [Place] = []
    public var recents: [Place] = []
    public var cards: [BinderCard] = []
    /// Pictures of friends' cars, by the name of their file in the binder.
    public var pictures: [String: Data] = [:]
    public var groups: [DriverGroup] = []
    /// The app's settings as a property list.
    public var settings: Data?

    private static let maxPhotoBytes = 5_000_000
    private static let maxPictureBytes = 90_000

    public init() {}

    public init(from decoder: Decoder) throws {
        let all = try decoder.container(keyedBy: CodingKeys.self)
        func one<T: Decodable>(_ key: CodingKeys, _ type: T.Type) -> T? { try? all.decode(type, forKey: key) }
        func list<T: Decodable>(_ key: CodingKeys, _ type: T.Type) -> [T] { one(key, LossyList<T>.self)?.items ?? [] }
        cars = list(.cars, GarageCar.self).filter { GarageCar.isPlainId($0.id) }.map {
            var car = $0
            car.name = FriendCard.cleanCarName(car.name)
            return car
        }
        let ids = Set(cars.map { $0.id })
        activeCarId = one(.activeCarId, String.self).flatMap { ids.contains($0) ? $0 : nil } ?? ""
        showsCarOnMap = one(.showsCarOnMap, Bool.self) ?? true
        photos = (one(.photos, [String: Data].self) ?? [:]).filter { ids.contains($0.key) && $0.value.count <= PhoneBackup.maxPhotoBytes }
        art = (one(.art, [String: Data].self) ?? [:]).filter { ids.contains($0.key) && $0.value.count <= PhoneBackup.maxPhotoBytes }
        stages = list(.stages, Stage.self)
        home = one(.home, Place.self)
        favorites = list(.favorites, Place.self)
        recents = list(.recents, Place.self)
        cards = list(.cards, BinderCard.self).filter { $0.card != nil }
        pictures = (one(.pictures, [String: Data].self) ?? [:]).filter {
            $0.value.count <= PhoneBackup.maxPictureBytes && PhoneBackup.isPictureName($0.key)
        }
        groups = list(.groups, DriverGroup.self)
        settings = one(.settings, Data.self)
    }

    /// A car id, a dot and the picture's checksum.
    static func isPictureName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 && GarageCar.isPlainId(parts[0]) && (1...8).contains(parts[1].utf8.count)
            && parts[1].utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

/// A list that leaves out the entries it can't read, instead of failing as a whole.
public struct LossyList<T: Decodable>: Decodable {
    public let items: [T]
    public let skipped: Int

    private struct Entry: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    public init(from decoder: Decoder) throws {
        let all = try [Entry](from: decoder)
        items = all.compactMap { $0.value }
        skipped = all.count - items.count
    }
}
