import KudariCore
import MapLibre

/// Map areas saved on the phone. MapLibre downloads and keeps them, within the limits that
/// OpenFreeMap sets for each download. Used from the main thread.
final class OfflineMaps: NSObject {
    static let shared = OfflineMaps()
    static let changed = Notification.Name("KudariOfflineMapsChanged")

    struct Saved {
        let pack: MLNOfflinePack
        let area: OfflineArea
        let bounds: MLNCoordinateBounds

        /// How much of it is here, from 0 to 1.
        var share: Double {
            let progress = pack.progress
            return progress.countOfResourcesExpected == 0 ? 0 : min(1, Double(progress.countOfResourcesCompleted) / Double(progress.countOfResourcesExpected))
        }
        var isComplete: Bool { pack.state == .complete }
        var isLoading: Bool { pack.state == .active }
        var isFull: Bool { !isComplete && pack.progress.countOfBytesCompleted >= OfflineArea.maxBytes }
    }

    /// The newest first.
    private(set) var areas: [Saved] = []
    private var watch: NSKeyValueObservation?

    private override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(progressed), name: .MLNOfflinePackProgressChanged, object: nil)
        // MapLibre reads its list of areas in the background.
        watch = MLNOfflineStorage.shared.observe(\.packs, options: [.initial]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.reload() }
        }
    }

    private func reload() {
        let known = Set(areas.map { ObjectIdentifier($0.pack) })
        areas = (MLNOfflineStorage.shared.packs ?? []).compactMap { pack in
            guard pack.state != .invalid,
                  let area = try? JSONDecoder().decode(OfflineArea.self, from: pack.context),
                  let region = pack.region as? MLNTilePyramidOfflineRegion else { return nil }
            return Saved(pack: pack, area: area, bounds: region.bounds)
        }.sorted { $0.area.savedAtMs > $1.area.savedAtMs }
        for saved in areas where !known.contains(ObjectIdentifier(saved.pack)) { saved.pack.requestProgress() }
        notify()
    }

    @objc private func progressed(_ note: Notification) {
        guard let pack = note.object as? MLNOfflinePack else { return }
        if pack.state == .active && pack.progress.countOfBytesCompleted >= OfflineArea.maxBytes { pack.suspend() }
        notify()
    }

    private func notify() { NotificationCenter.default.post(name: OfflineMaps.changed, object: nil) }

    /// The saved tiles to draw at a place, when there are any.
    func tiles(at spot: CLLocationCoordinate2D?) -> String? {
        guard let spot = spot else { return areas.first?.area.tiles }
        return areas.first { MLNCoordinateInCoordinateBounds(spot, $0.bounds) }?.area.tiles
    }

    static func tileCount(_ bounds: MLNCoordinateBounds) -> Int {
        OfflineArea.tileCount(south: bounds.sw.latitude, west: bounds.sw.longitude, north: bounds.ne.latitude, east: bounds.ne.longitude)
    }

    /// Starts saving an area. Gives false when the map server can't be reached.
    func save(_ name: String, _ bounds: MLNCoordinateBounds, then done: @escaping (Bool) -> Void) {
        guard OfflineMaps.tileCount(bounds) <= OfflineArea.maxTiles, let address = URL(string: OfflineArea.sourceAddress) else {
            done(false)
            return
        }
        Net.fetch(URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData)) { data in
            let tiles = data.flatMap { OfflineArea.tiles(in: $0) }
            DispatchQueue.main.async {
                guard let tiles = tiles else {
                    done(false)
                    return
                }
                self.add(OfflineArea(name: name, tiles: tiles, savedAtMs: Clock.nowMs), bounds, then: done)
            }
        }
    }

    private func add(_ area: OfflineArea, _ bounds: MLNCoordinateBounds, then done: @escaping (Bool) -> Void) {
        // A download needs a style with a web address. This one is put in MapLibre's storage first,
        // so nothing is ever asked from that address.
        guard let style = URL(string: "https://kudari.invalid/offline/\(area.savedAtMs).json"),
              let context = try? JSONEncoder().encode(area) else {
            done(false)
            return
        }
        let storage = MLNOfflineStorage.shared
        storage.preload(Data(OfflineArea.downloadStyle(tiles: area.tiles).utf8), for: style, modifiedOn: nil, expiresOn: nil, eTag: nil, mustRevalidate: false)
        let region = MLNTilePyramidOfflineRegion(styleURL: style, bounds: bounds, fromZoomLevel: 0, toZoomLevel: Double(OfflineArea.maxZoom))
        storage.addPack(for: region, withContext: context) { pack, error in
            if let error = error { NSLog("Kudari could not save a map area: %@", error.localizedDescription) }
            pack?.resume()
            done(pack != nil)
        }
    }

    func resume(_ saved: Saved) {
        saved.pack.resume()
        notify()
    }

    func pause(_ saved: Saved) {
        saved.pack.suspend()
        notify()
    }

    func delete(_ saved: Saved) {
        areas.removeAll { $0.pack === saved.pack }
        notify()
        MLNOfflineStorage.shared.removePack(saved.pack) { error in
            if let error = error { NSLog("Kudari could not delete a map area: %@", error.localizedDescription) }
        }
    }
}
