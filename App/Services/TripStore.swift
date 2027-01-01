import Foundation
import KudariCore

/// Saved drives: one file per drive, plus a short index so the list opens quickly.
/// Used from the main thread; the reading and writing happens on a queue of its own.
final class TripStore {
    static let shared = TripStore()
    static let changed = Notification.Name("KudariTripsChanged")

    /// Newest first, without samples and routes.
    private(set) var summaries: [Trip] = []
    private(set) var isLoaded = false

    private let folder = Storage.folder("trips")
    private let queue = DispatchQueue(label: "com.kudari.trips", qos: .userInitiated)

    private var indexURL: URL { folder.appendingPathComponent("index.json") }
    private func url(_ id: String) -> URL { folder.appendingPathComponent("\(id).trip") }

    private init() {
        queue.async {
            let found = self.readSummaries()
            DispatchQueue.main.async {
                // A drive saved while the list was loading is already in `summaries`.
                let known = Set(self.summaries.map { $0.id })
                self.isLoaded = true
                self.replace(self.summaries + found.filter { !known.contains($0.id) })
            }
        }
    }

    /// The index, checked against the files that are really there.
    private func readSummaries() -> [Trip] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let ids = names.filter { $0.hasSuffix(".trip") }.map { String($0.dropLast(5)) }
        let indexed = Dictionary((Storage.read([Trip].self, from: indexURL) ?? []).map { ($0.id, $0) }) { a, _ in a }
        return ids.compactMap { indexed[$0] ?? Storage.read(Trip.self, from: url($0))?.summary }
    }

    private func replace(_ list: [Trip]) {
        summaries = list.sorted { $0.createdAtMs > $1.createdAtMs }
        // Until the old index has been read, writing one would forget the drives in it.
        if isLoaded {
            let snapshot = summaries
            queue.async { try? Storage.write(snapshot, to: self.indexURL) }
        }
        NotificationCenter.default.post(name: TripStore.changed, object: nil)
    }

    func load(_ id: String, then done: @escaping (Trip?) -> Void) {
        queue.async {
            let trip = Storage.read(Trip.self, from: self.url(id))
            DispatchQueue.main.async { done(trip) }
        }
    }

    /// The route of a saved drive. Reads the file right away, so call it in the background.
    func readRoute(_ id: String) -> [RoutePoint] { Storage.read(Trip.self, from: url(id))?.routePoints ?? [] }

    /// Gives a Garage car all drives that belong to none.
    func adopt(_ carId: String) {
        let ids = summaries.filter { $0.vehicleId.isEmpty }.map { $0.id }
        queue.async {
            var adopted: Set<String> = []
            for id in ids {
                guard var trip = Storage.read(Trip.self, from: self.url(id)) else { continue }
                trip.vehicleId = carId
                if (try? Storage.write(trip, to: self.url(id))) != nil { adopted.insert(id) }
            }
            DispatchQueue.main.async {
                self.replace(self.summaries.map { summary in
                    var summary = summary
                    if adopted.contains(summary.id) { summary.vehicleId = carId }
                    return summary
                })
            }
        }
    }

    /// Saves or replaces a drive. `done` gets false when the phone couldn't write it.
    func save(_ trip: Trip, then done: ((Bool) -> Void)? = nil) {
        queue.async {
            var saved = true
            do { try Storage.write(trip, to: self.url(trip.id)) } catch {
                NSLog("Kudari could not save a drive: %@", error.localizedDescription)
                saved = false
            }
            DispatchQueue.main.async {
                if saved { self.replace(self.summaries.filter { $0.id != trip.id } + [trip.summary]) }
                done?(saved)
            }
        }
    }

    func rename(_ id: String, to title: String, then done: @escaping (Trip) -> Void) {
        let clean = Trip.plainText(title, max: 100)
        guard !clean.isEmpty else { return }
        load(id) { trip in
            guard var trip = trip else { return }
            trip.title = clean
            trip.updatedAtMs = Clock.nowMs
            self.save(trip) { if $0 { done(trip) } }
        }
    }

    func delete(_ id: String) {
        queue.async { try? FileManager.default.removeItem(at: self.url(id)) }
        replace(summaries.filter { $0.id != id })
    }

    struct ImportResult {
        /// What came with the drives, when it is a whole backup from an iPhone.
        var phone: PhoneBackup?
        var added = 0
        var alreadyHere = 0
        var unreadable = 0
    }

    /// Adds the drives of a backup. Drives that are already on the phone stay as they are.
    func importBackup(_ data: Data, then done: @escaping (ImportResult?) -> Void) {
        queue.async {
            guard let backup = TripBackup.read(data) else {
                DispatchQueue.main.async { done(nil) }
                return
            }
            var result = ImportResult(phone: backup.phone, unreadable: backup.skipped)
            var added: [Trip] = []
            for trip in backup.trips {
                if FileManager.default.fileExists(atPath: self.url(trip.id).path) {
                    result.alreadyHere += 1
                } else if (try? Storage.write(trip, to: self.url(trip.id))) != nil {
                    result.added += 1
                    added.append(trip.summary)
                } else {
                    result.unreadable += 1
                }
            }
            DispatchQueue.main.async {
                let ids = Set(added.map { $0.id })
                self.replace(self.summaries.filter { !ids.contains($0.id) } + added)
                done(result)
            }
        }
    }

    /// Writes everything to one backup file. The Android app can read the drives in it.
    func exportBackup(then done: @escaping (URL?) -> Void) {
        let ids = summaries.map { $0.id }
        let phone = PhoneBackup.current()
        queue.async {
            let trips = ids.compactMap { Storage.read(Trip.self, from: self.url($0)) }
            let backup = TripBackup(trips: trips, phone: phone, exportedAtMs: Clock.nowMs)
            let file = (try? JSONEncoder().encode(backup)).flatMap { try? Storage.shareable($0, name: "kudari_backup.json") }
            DispatchQueue.main.async { done(file) }
        }
    }
}

enum Clock {
    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}
