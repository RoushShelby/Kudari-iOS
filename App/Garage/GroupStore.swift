import KudariCore
import UIKit

/// The driver's groups, kept on this phone. Used from the main thread.
final class GroupStore {
    static let shared = GroupStore()
    static let changed = Notification.Name("KudariGroupsChanged")

    private static let colors: [UInt32] = [0xEA580C, 0x0284C7, 0x16A34A, 0x9333EA, 0xDB2777, 0xCA8A04]
    private let url = Storage.folder("groups").appendingPathComponent("groups.json")
    private(set) var groups: [DriverGroup]

    private init() { groups = Storage.read([DriverGroup].self, from: url) ?? [] }

    func group(_ id: String) -> DriverGroup? { groups.first { $0.id == id } }

    /// The driver's own card as a group gets it, or nil without a car.
    private var myCard: FriendCard? {
        let garage = GarageStore.shared
        return garage.activeCar.map {
            FriendCard($0, garage.progress(of: $0), driver: Preferences.driverName, style: Preferences.cardStyle, photo: nil)
        }
    }

    /// Nil without a car, because a member is a driver with a card.
    @discardableResult
    func create(_ name: String) -> DriverGroup? {
        guard let me = myCard else { return nil }
        let color = GroupStore.colors[groups.count % GroupStore.colors.count]
        let group = DriverGroup(name: name, colorRgb: color, me: me, nowMs: Clock.nowMs)
        groups.insert(group, at: 0)
        persist()
        return group
    }

    enum Taken { case joined, updated(new: Int), needsCar }

    /// Joins a scanned group, or brings one that is here already up to date.
    @discardableResult
    func take(_ shared: DriverGroup.Shared) -> Taken {
        if let i = groups.firstIndex(where: { $0.id == shared.id }) {
            let new = groups[i].merge(shared, nowMs: Clock.nowMs)
            persist()
            return .updated(new: new)
        }
        guard let me = myCard else { return .needsCar }
        groups.insert(DriverGroup(joining: shared, me: me, nowMs: Clock.nowMs), at: 0)
        persist()
        return .joined
    }

    /// Puts the driver's newest card in, before the group is shown to anyone.
    func refresh(_ id: String) {
        guard let i = groups.firstIndex(where: { $0.id == id }), let me = myCard, groups[i].updateMe(me, nowMs: Clock.nowMs) else { return }
        persist()
    }

    func remove(_ member: DriverGroup.Member, from id: String) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[i].remove(member.id, nowMs: Clock.nowMs)
        persist()
    }

    func delete(_ id: String) {
        groups.removeAll { $0.id == id }
        persist()
    }

    /// Adds the groups that aren't here yet. Returns how many.
    func restore(_ backup: PhoneBackup) -> Int {
        let new = backup.groups.filter { group($0.id) == nil }
        guard !new.isEmpty else { return 0 }
        groups += new
        persist()
        return new.count
    }

    private func persist() {
        do { try Storage.write(groups, to: url) } catch {
            NSLog("Kudari could not save the groups: %@", error.localizedDescription)
        }
        NotificationCenter.default.post(name: GroupStore.changed, object: nil)
    }
}
