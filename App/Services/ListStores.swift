import Foundation
import KudariCore

/// Saved rally stages.
final class StageStore {
    static let shared = StageStore()
    static let changed = Notification.Name("KudariStagesChanged")

    private let url = Storage.folder("stages").appendingPathComponent("stages.json")
    private(set) var stages: [Stage]

    private init() { stages = Storage.read([Stage].self, from: url) ?? [] }

    func save(_ stage: Stage) {
        if let i = stages.firstIndex(where: { $0.id == stage.id }) {
            stages[i] = stage
        } else {
            stages.append(stage)
        }
        persist()
    }

    func delete(_ id: String) {
        stages.removeAll { $0.id == id }
        persist()
    }

    func stage(_ id: String) -> Stage? { stages.first { $0.id == id } }

    private func persist() {
        do { try Storage.write(stages, to: url) } catch {
            NSLog("Kudari could not save the stages: %@", error.localizedDescription)
        }
        NotificationCenter.default.post(name: StageStore.changed, object: nil)
    }
}

/// Home, favorites and the last places driven to.
final class PlaceStore {
    static let shared = PlaceStore()

    private struct Saved: Codable {
        var home: Place?
        var favorites: [Place] = []
        var recents: [Place] = []
    }

    private let url = Storage.folder("places").appendingPathComponent("places.json")
    private var saved: Saved { didSet { try? Storage.write(saved, to: url) } }

    private init() { saved = Storage.read(Saved.self, from: url) ?? Saved() }

    var favorites: [Place] { saved.favorites }
    var recents: [Place] { saved.recents }

    var home: Place? {
        get { saved.home }
        set { saved.home = newValue }
    }

    func addRecent(_ place: Place) {
        saved.recents = Array(([place] + saved.recents.filter { !$0.isSameSpot(as: place) }).prefix(12))
    }

    func removeRecent(_ place: Place) { saved.recents.removeAll { $0 == place } }

    func isFavorite(_ place: Place) -> Bool { saved.favorites.contains { $0.isSameSpot(as: place) } }

    func toggleFavorite(_ place: Place) {
        if isFavorite(place) {
            saved.favorites.removeAll { $0.isSameSpot(as: place) }
        } else {
            saved.favorites.append(place)
        }
    }
}
