import KudariCore
import UIKit

/// Keeps the Road Book up to date with the saved drives. A new drive is looked up right after it is
/// saved, mostly from the road data its speed limits already used. Older drives follow on Wi-Fi,
/// newest first. Nothing is looked up while a drive is running. Used from the main thread.
final class RoadBookStore {
    static let shared = RoadBookStore()
    static let changed = Notification.Name("KudariRoadBookChanged")

    private struct Saved: Codable {
        let distanceMeters: Double
        let roads: DriveRoads
    }

    /// A drive this recent may use a hotspot's data, for the few tiles its speed limits didn't load.
    private static let freshMs: Int64 = 24 * 3600 * 1000
    private static let retryAfter: TimeInterval = 5 * 60

    private(set) var book = RoadBook.empty

    private let folder = Storage.folder("road-book")
    private let queue = DispatchQueue(label: "com.kudari.roadbook", qos: .utility)
    private var isLookingUp = false
    private var needsUpdate = false
    private var isRetryPlanned = false
    /// Only used on `queue`.
    private var found: [String: Saved] = [:]
    private lazy var whole = Storage.read([WholeRoad].self, from: wholeURL) ?? []

    private var wholeURL: URL { folder.appendingPathComponent("whole-roads.json") }
    private func url(_ tripId: String) -> URL { folder.appendingPathComponent("\(tripId).roads") }

    private init() {
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: TripStore.changed, object: nil)
    }

    /// Brings the book up to date, then looks up drives that are missing from it.
    @objc func update() {
        guard TripStore.shared.isLoaded, !DriveSession.shared.isDriving else { return }
        guard !isLookingUp else {
            needsUpdate = true
            return
        }
        isLookingUp = true
        needsUpdate = false
        let session = DriveSession.shared
        let isOffline = session.isOffline, isOnHotspot = session.isOnHotspot
        GarageStore.shared.withDrives { drives in
            self.queue.async {
                self.forgetDeleted(drives)
                self.rebuild(drives)
                var isStuck = isOffline
                for drive in drives.sorted(by: { $0.finishedAtMs > $1.finishedAtMs }) where !isStuck {
                    guard self.saved(drive)?.roads.isComplete != true, !drive.trace.cells.isEmpty else { continue }
                    let isFresh = Clock.nowMs - drive.finishedAtMs < RoadBookStore.freshMs
                    guard isFresh || !isOnHotspot else { continue }
                    guard let roads = self.lookUp(drive) else { break }
                    // One tile that can't be had means the servers are busy: the rest waits.
                    isStuck = !roads.isComplete
                    self.found[drive.id] = Saved(distanceMeters: drive.distanceMeters, roads: roads)
                    if roads.isComplete { try? Storage.write(self.found[drive.id], to: self.url(drive.id)) }
                    self.rebuild(drives, announcing: isFresh && roads.isComplete ? drive.id : nil)
                }
                DispatchQueue.main.async { self.finished() }
            }
        }
    }

    private func finished() {
        isLookingUp = false
        if needsUpdate {
            update()
        } else if book.waiting > 0 && !isRetryPlanned {
            isRetryPlanned = true
            DispatchQueue.main.asyncAfter(deadline: .now() + RoadBookStore.retryAfter) {
                self.isRetryPlanned = false
                if UIApplication.shared.applicationState == .active { self.update() }
            }
        }
    }

    // MARK: On the queue

    private func saved(_ drive: GarageDrive) -> Saved? {
        if found[drive.id] == nil { found[drive.id] = Storage.read(Saved.self, from: url(drive.id)) }
        return found[drive.id].flatMap { $0.distanceMeters == drive.distanceMeters ? $0 : nil }
    }

    private func forgetDeleted(_ drives: [GarageDrive]) {
        let ids = Set(drives.map { $0.id })
        found = found.filter { ids.contains($0.key) }
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where file.pathExtension == "roads" && !ids.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Matches a drive to the roads. Nil when a new drive started meanwhile.
    private func lookUp(_ drive: GarageDrive) -> DriveRoads? {
        var isStopped = false
        let roads = DriveRoads.match(TripStore.shared.readRoute(drive.id), drive.trace) { key in
            guard !isStopped else { return nil }
            var answer: RoadTile?
            let wait = DispatchSemaphore(value: 0)
            DispatchQueue.main.async {
                isStopped = DriveSession.shared.isDriving
                if isStopped {
                    wait.signal()
                } else {
                    RoadTileStore.shared.tile(key) {
                        answer = $0
                        wait.signal()
                    }
                }
            }
            wait.wait()
            return answer
        }
        return isStopped ? nil : roads
    }

    private func rebuild(_ drives: [GarageDrive], announcing driveId: String? = nil) {
        var roads: [String: DriveRoads] = [:]
        for drive in drives { roads[drive.id] = saved(drive)?.roads }
        let new = RoadBook.build(drives, roads: roads, whole: whole)
        DispatchQueue.main.async {
            self.book = new
            NotificationCenter.default.post(name: RoadBookStore.changed, object: nil)
            guard let id = driveId, let finds = new.finds[id], let first = finds.first else { return }
            let more = finds.count - 1
            DriveSession.shared.say("New in your Road Book: \(first.title)" + (more > 0 ? " and \(more) more" : ""))
        }
    }

    // MARK: Whole roads

    /// Looks up the full length of a road once, so its page can show how much is left.
    func lookUpWhole(_ road: RoadEntry, then done: @escaping (Bool) -> Void) {
        guard road.canLookUpWhole, let lookup = WholeRoadLookup(road) else {
            done(false)
            return
        }
        RoadTileStore.shared.ask(lookup.query) { ways in
            guard let ways = ways else {
                done(false)
                return
            }
            GarageStore.shared.withDrives { drives in
                self.queue.async {
                    let road = lookup.connected(ways)
                    if let road = road {
                        self.whole.append(road)
                        try? Storage.write(self.whole, to: self.wholeURL)
                        self.rebuild(drives)
                    }
                    DispatchQueue.main.async { done(road != nil) }
                }
            }
        }
    }
}
