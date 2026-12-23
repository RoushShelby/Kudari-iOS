import Foundation
import KudariCore

/// Road data for speed limits, in tiles of about 2 km. A tile is fetched once from OpenStreetMap
/// and kept for 30 days, so known roads need no network. Used from the main thread.
final class RoadTileStore {
    private static let servers = [
        "https://overpass-api.de/api/interpreter",
        "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter"
    ].map { URL(string: $0)! }
    private static let maxAge: TimeInterval = 30 * 24 * 3600
    private static let retryAfter: TimeInterval = 30
    private static let serverRest: TimeInterval = 300
    private static let maxInMemory = 12

    private let folder = Storage.folder("road-tiles", in: .cachesDirectory)
    private let queue = DispatchQueue(label: "com.kudari.roads", qos: .utility)
    private var tiles: [RoadData.TileKey: RoadTile] = [:]
    /// Least recently used first.
    private var recent: [RoadData.TileKey] = []
    private var loading: Set<RoadData.TileKey> = []
    private var retryAt: [RoadData.TileKey: Date] = [:]
    /// The public servers allow only a couple of requests at once, so tiles are fetched one by one.
    private var waiting: [RoadData.TileKey] = []
    private var isFetching = false
    private var restingUntil: [URL: Date] = [:]

    /// The tiles around a point that are in memory. Missing ones start loading.
    func tiles(around lat: Double, _ lng: Double) -> [RoadTile] {
        RoadData.tiles(around: lat, lng).compactMap { key in
            guard let tile = tiles[key] else {
                load(key)
                return nil
            }
            touch(key)
            return tile
        }
    }

    func clearMemory() {
        tiles = [:]
        recent = []
    }

    private func touch(_ key: RoadData.TileKey) {
        if recent.last == key { return }
        recent.removeAll { $0 == key }
        recent.append(key)
    }

    private func load(_ key: RoadData.TileKey) {
        if let wait = retryAt[key], wait > Date() { return }
        guard loading.insert(key).inserted else { return }
        let file = folder.appendingPathComponent(key.fileName)
        queue.async {
            let saved = self.readFresh(file)
            DispatchQueue.main.async {
                if let saved = saved {
                    self.finish(key, saved)
                } else {
                    self.waiting.append(key)
                    self.fetchNext()
                }
            }
        }
    }

    private func readFresh(_ file: URL) -> RoadTile? {
        guard let made = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
              Date().timeIntervalSince(made) < RoadTileStore.maxAge,
              let ways = (try? Data(contentsOf: file)).flatMap(RoadData.parse) else { return nil }
        return RoadTile(ways: ways)
    }

    private func fetchNext() {
        guard !isFetching, !waiting.isEmpty else { return }
        isFetching = true
        // The newest request is where the car is now.
        let key = waiting.removeLast()
        let now = Date()
        let resting = RoadTileStore.servers.filter { (restingUntil[$0] ?? .distantPast) > now }
        fetch(key, from: RoadTileStore.servers.filter { !resting.contains($0) } + resting)
    }

    private func fetch(_ key: RoadData.TileKey, from servers: [URL]) {
        guard let server = servers.first else {
            finish(key, nil)
            isFetching = false
            fetchNext()
            return
        }
        var request = URLRequest(url: server)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let query = key.query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        request.httpBody = Data("data=\(query)".utf8)
        let file = folder.appendingPathComponent(key.fileName)
        Net.fetch(request) { data in
            let tile = data.flatMap(RoadData.parse).map(RoadTile.init(ways:))
            if tile != nil { try? data?.write(to: file, options: .atomic) }
            DispatchQueue.main.async {
                if let tile = tile {
                    self.restingUntil[server] = nil
                    self.finish(key, tile)
                    self.isFetching = false
                    self.fetchNext()
                } else {
                    self.restingUntil[server] = Date().addingTimeInterval(RoadTileStore.serverRest)
                    self.fetch(key, from: Array(servers.dropFirst()))
                }
            }
        }
    }

    private func finish(_ key: RoadData.TileKey, _ tile: RoadTile?) {
        loading.remove(key)
        guard let tile = tile else {
            retryAt[key] = Date().addingTimeInterval(RoadTileStore.retryAfter)
            return
        }
        retryAt[key] = nil
        tiles[key] = tile
        touch(key)
        while recent.count > RoadTileStore.maxInMemory { tiles[recent.removeFirst()] = nil }
    }
}
