import Foundation
import KudariCore

extension PhoneBackup {
    /// Everything on this phone besides the drives.
    static func current() -> PhoneBackup {
        let garage = GarageStore.shared, places = PlaceStore.shared, binder = FriendBinder.shared
        var backup = PhoneBackup()
        backup.cars = garage.cars
        backup.activeCarId = garage.activeCar?.id ?? ""
        backup.showsCarOnMap = garage.showsCarOnMap
        for car in garage.cars {
            backup.photos[car.id] = garage.photoFile(of: car)
            backup.art[car.id] = garage.artFile(of: car)
        }
        backup.stages = StageStore.shared.stages
        backup.home = places.home
        backup.favorites = places.favorites
        backup.recents = places.recents
        backup.cards = binder.cards
        backup.pictures = binder.pictureFiles
        backup.groups = GroupStore.shared.groups
        backup.settings = Preferences.backup
        return backup
    }

    /// Adds what isn't on this phone yet and changes nothing that is. Returns lines saying what was added.
    func restore(withSettings: Bool) -> [String] {
        if withSettings, let settings = settings { Preferences.restore(settings) }
        let added = [
            (GarageStore.shared.restore(self), "car"), (FriendBinder.shared.restore(self), "friend's card"),
            (StageStore.shared.restore(self), "stage"), (PlaceStore.shared.restore(self), "saved place"),
            (GroupStore.shared.restore(self), "group")
        ]
        return added.filter { $0.0 > 0 }.map { count, what in
            let name = count == 1 ? what : what == "friend's card" ? "friends' cards" : what + "s"
            return "\(count) \(name) added."
        }
    }
}
