import KudariCore
import UIKit

/// The driver's crews, kept on this phone. Used from the main thread.
final class CrewStore {
    static let shared = CrewStore()
    static let changed = Notification.Name("KudariCrewsChanged")

    private let url = Storage.folder("crews").appendingPathComponent("crews.json")
    private(set) var book: CrewBook
    var crews: [JoinedCrew] { book.crews }

    private init() {
        book = Storage.read(CrewBook.self, from: url) ?? CrewBook()
        if book.skipped > 0 { Storage.keepCopy(of: url) }
    }

    func crew(_ id: String) -> JoinedCrew? { book.crew(id) }

    private var driver: CrewDriver { CrewDriver(name: Preferences.driverName, carId: GarageStore.shared.activeCar?.id) }

    func start(_ name: String, colorRgb: UInt32) -> JoinedCrew {
        change { $0.start(name, colorRgb: colorRgb, driver) }
    }

    /// Joins a scanned crew, or brings one that is here already up to date. Nil when it is full.
    func join(_ scan: CrewScan) -> JoinedCrew? {
        change {
            $0.update(driver)
            return $0.join(scan, driver)
        }
    }

    /// Puts the driver's name and car on every list as they are now, before one is shown to anyone.
    func refresh() { change { $0.update(driver) } }
    func remove(_ member: String, from id: String) { change { $0.remove(member, from: id) } }
    func leave(_ id: String) { change { $0.leave(id) } }

    /// Adds the crews that aren't here yet. Returns how many.
    func restore(_ backup: PhoneBackup) -> Int {
        guard let crews = backup.crews else { return 0 }
        return change { $0.restore(crews) }
    }

    private func change<T>(_ edit: (inout CrewBook) -> T) -> T {
        let before = book
        let result = edit(&book)
        if book != before { persist() }
        return result
    }

    private func persist() {
        do { try Storage.write(book, to: url) } catch {
            NSLog("Kudari could not save the crews: %@", error.localizedDescription)
        }
        NotificationCenter.default.post(name: CrewStore.changed, object: nil)
    }
}
