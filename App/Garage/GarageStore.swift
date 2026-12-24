import KudariCore
import UIKit

/// The driver's cars, which one is being driven, and what each has earned.
/// Used from the main thread; roads are worked out on a queue of its own.
final class GarageStore {
    static let shared = GarageStore()
    static let changed = Notification.Name("KudariGarageChanged")

    private struct Saved: Codable {
        var cars: [GarageCar] = []
        var activeCarId = ""
        var showsCarOnMap = true
    }

    /// The roads of a drive, kept so its long route is read only once.
    private struct KnownTrace: Codable {
        let distanceMeters: Double
        let trace: RoadTrace
    }

    private let folder = Storage.folder("garage")
    private let queue = DispatchQueue(label: "com.kudari.garage", qos: .utility)
    private var saved: Saved
    private(set) var progress: [String: GarageProgress] = [:]
    /// Only used on `queue`.
    private lazy var traces = Storage.read([String: KnownTrace].self, from: tracesURL) ?? [:]

    private var url: URL { folder.appendingPathComponent("garage.json") }
    private var tracesURL: URL { folder.appendingPathComponent("roads.json") }
    private func photoURL(_ id: String) -> URL { folder.appendingPathComponent("\(id).jpg") }

    private init() {
        saved = Storage.read(Saved.self, from: folder.appendingPathComponent("garage.json")) ?? Saved()
        NotificationCenter.default.addObserver(self, selector: #selector(tripsChanged), name: TripStore.changed, object: nil)
        tripsChanged()
    }

    // MARK: Cars

    var cars: [GarageCar] { saved.cars }
    /// The car new drives count for, or nil before the first one is added.
    var activeCar: GarageCar? { saved.cars.first { $0.id == saved.activeCarId } }
    func progress(of car: GarageCar) -> GarageProgress { progress[car.id] ?? GarageProgress() }

    var showsCarOnMap: Bool {
        get { saved.showsCarOnMap }
        set {
            saved.showsCarOnMap = newValue
            persist()
        }
    }

    /// Adds a car and makes it the one being driven.
    func add(_ car: GarageCar, photo: UIImage? = nil) {
        if let data = photo?.jpegData(compressionQuality: 0.85) { try? data.write(to: photoURL(car.id), options: .atomic) }
        saved.cars.append(car)
        saved.activeCarId = car.id
        persist()
    }

    func update(_ car: GarageCar) {
        guard let i = saved.cars.firstIndex(where: { $0.id == car.id }) else { return }
        saved.cars[i] = car
        persist()
    }

    func drive(_ car: GarageCar) {
        saved.activeCarId = car.id
        persist()
    }

    /// Removes a car. Its drives stay in Trips.
    func remove(_ car: GarageCar) {
        saved.cars.removeAll { $0.id == car.id }
        if saved.activeCarId == car.id { saved.activeCarId = saved.cars.first?.id ?? "" }
        try? FileManager.default.removeItem(at: photoURL(car.id))
        persist()
    }

    /// The cut-out picture of a ready-made car, or the photo of the driver's own.
    func picture(of car: GarageCar) -> UIImage? {
        car.preset.flatMap { UIImage(named: "\($0.key).png") } ?? UIImage(contentsOfFile: photoURL(car.id).path)
    }

    /// The photo file of a car of the driver's own, for a backup.
    func photo(of car: GarageCar) -> Data? { car.preset == nil ? try? Data(contentsOf: photoURL(car.id)) : nil }

    /// Adds the cars that aren't here yet. Returns how many.
    func restore(_ backup: PhoneBackup) -> Int {
        let known = Set(saved.cars.map { $0.id })
        let new = backup.cars.filter { !known.contains($0.id) }
        guard !new.isEmpty else { return 0 }
        for car in new {
            if let photo = backup.photos[car.id], UIImage(data: photo) != nil { try? photo.write(to: photoURL(car.id), options: .atomic) }
        }
        if activeCar == nil {
            saved.activeCarId = backup.activeCarId.isEmpty ? new[0].id : backup.activeCarId
            saved.showsCarOnMap = backup.showsCarOnMap
        }
        saved.cars += new
        persist()
        return new.count
    }

    private func persist() {
        do { try Storage.write(saved, to: url) } catch {
            NSLog("Kudari could not save the garage: %@", error.localizedDescription)
        }
        notify()
    }

    private func notify() { NotificationCenter.default.post(name: GarageStore.changed, object: nil) }

    // MARK: XP

    @objc private func tripsChanged() {
        // A drive being recorded is saved every few seconds; it counts once it is finished.
        guard TripStore.shared.isLoaded, !DriveSession.shared.isDriving else { return }
        withDrives { drives in
            let cars = GarageXp.progressByCar(drives)
            DispatchQueue.main.async {
                guard cars != self.progress else { return }
                self.progress = cars
                self.notify()
            }
        }
    }

    /// What a saved drive earned its car.
    func reward(for tripId: String, then done: @escaping (DriveReward?) -> Void) {
        withDrives { drives in
            let reward = GarageXp.reward(drives, id: tripId)
            DispatchQueue.main.async { done(reward) }
        }
    }

    /// The saved drives with their roads, on a queue in the background.
    func withDrives(_ work: @escaping ([GarageDrive]) -> Void) {
        let trips = TripStore.shared.summaries
        queue.async { work(self.garageDrives(trips)) }
    }

    /// On `queue` only.
    private func garageDrives(_ trips: [Trip]) -> [GarageDrive] {
        var isNew = false
        let drives = trips.map { trip -> GarageDrive in
            let trace: RoadTrace
            if let known = traces[trip.id], known.distanceMeters == trip.distanceMeters {
                trace = known.trace
            } else {
                trace = RoadTrace(TripStore.shared.readRoute(trip.id))
                traces[trip.id] = KnownTrace(distanceMeters: trip.distanceMeters, trace: trace)
                isNew = true
            }
            return GarageDrive(
                id: trip.id, vehicleId: trip.vehicleId, finishedAtMs: trip.createdAtMs,
                distanceMeters: trip.distanceMeters, trace: trace
            )
        }
        if isNew || traces.count > trips.count {
            let ids = Set(trips.map { $0.id })
            traces = traces.filter { ids.contains($0.key) }
            try? Storage.write(traces, to: tracesURL)
        }
        return drives
    }
}
