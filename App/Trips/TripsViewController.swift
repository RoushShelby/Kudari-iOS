import KudariCore
import UIKit

/// All saved drives, newest first, under their totals.
final class TripsViewController: ListViewController {
    /// The drives of each month, newest first.
    private var months: [(title: String, trips: [Trip])] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Trips"
        navigationItem.rightBarButtonItem = .round("ellipsis", "Import and back up", self, #selector(showMenu))
        tableView.register(RouteCell.self, forCellReuseIdentifier: "trip")
        tableView.estimatedRowHeight = 84
        let center = NotificationCenter.default
        for name in [TripStore.changed, Preferences.changed, GarageStore.changed] {
            center.addObserver(self, selector: #selector(reload), name: name, object: nil)
        }
        reload()
    }

    @objc private func reload() {
        let trips = TripStore.shared.summaries
        let month = DateFormatter()
        month.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        months = []
        for trip in trips {
            let title = month.string(from: Date(timeIntervalSince1970: Double(trip.createdAtMs) / 1000))
            if months.last?.title == title { months[months.count - 1].trips.append(trip) } else { months.append((title, [trip])) }
        }
        showEmpty(
            "car.fill", "No Drives Yet", "Press Start drive, or just drive: Kudari starts by itself.",
            when: trips.isEmpty && TripStore.shared.isLoaded
        )
        tableView.reloadData()
    }

    private func trip(_ path: IndexPath) -> Trip { months[path.section - 1].trips[path.row] }

    // MARK: Table

    // First the totals, then the months.
    override func numberOfSections(in tableView: UITableView) -> Int { months.isEmpty ? 0 : months.count + 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? 1 : months[section - 1].trips.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { section == 0 ? nil : months[section - 1].title }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let metric = Preferences.metric
        guard indexPath.section > 0 else {
            let trips = months.flatMap { $0.trips }
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            let stats = StatsRow([
                (trips.count == 1 ? "Drive" : "Drives", "\(trips.count)"),
                ("Distance", TripInfo.distanceLeft(trips.reduce(0) { $0 + $1.distanceMeters }, metric: metric)),
                ("Time", TripInfo.timeLeft(Double(trips.reduce(0) { $0 + $1.durationSeconds })))
            ])
            cell.contentView.addSubview(stats)
            stats.pin(to: cell.contentView, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
            return cell
        }
        let trip = self.trip(indexPath)
        let cell = tableView.dequeueReusableCell(withIdentifier: "trip", for: indexPath)
        guard let row = cell as? RouteCell else { return cell }
        row.tile.show(GarageStore.shared.shapes[trip.id] ?? [])
        row.title.text = trip.title
        row.detail.text = "\(TripText.day(trip))\n\(UnitFormatter.duration(trip.durationSeconds)), top \(UnitFormatter.speed(mph: trip.maxSpeedMph, metric: metric))"
        row.value.text = UnitFormatter.distance(trip.distanceMeters, metric: metric)
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if indexPath.section > 0 { open(trip(indexPath)) }
    }

    func open(_ trip: Trip) {
        TripStore.shared.load(trip.id) { [weak self] full in
            guard let full = full else {
                self?.showAlert("This drive couldn't be opened")
                return
            }
            self?.navigationController?.pushViewController(TripDetailViewController(full), animated: true)
        }
    }

    // The swipe and the menu of a held row offer the same.
    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        guard indexPath.section > 0 else { return nil }
        let trip = self.trip(indexPath)
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            done(false)
            self?.askToDelete(trip)
        }
        delete.image = UIImage(systemName: "trash.fill")
        let share = UIContextualAction(style: .normal, title: "Share") { [weak self] _, _, done in
            done(true)
            self?.sharePicture(trip)
        }
        share.image = UIImage(systemName: "square.and.arrow.up")
        share.backgroundColor = .systemBlue
        let swipe = UISwipeActionsConfiguration(actions: [delete, share])
        swipe.performsFirstActionWithFullSwipe = false
        return swipe
    }

    override func tableView(
        _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard indexPath.section > 0 else { return nil }
        let trip = self.trip(indexPath)
        return .menu([
            UIAction("Share a Picture", "square.and.arrow.up") { [weak self] in self?.sharePicture(trip) },
            UIAction("Rename", "pencil") { [weak self] in
                self?.askForText("Rename this drive", value: trip.title, button: "Rename") { TripStore.shared.rename(trip.id, to: $0) { _ in } }
            },
            UIAction("Delete", "trash", destructive: true) { [weak self] in self?.askToDelete(trip) }
        ])
    }

    private func askToDelete(_ trip: Trip) {
        confirm("Delete this drive?", trip.title, button: "Delete") { TripStore.shared.delete(trip.id) }
    }

    private func sharePicture(_ trip: Trip) {
        TripStore.shared.load(trip.id) { [weak self] full in
            guard let full = full else { return }
            self?.present(UINavigationController(rootViewController: ShareCardViewController(full)), animated: true)
        }
    }

    // MARK: Import and back up

    @objc private func showMenu() {
        let menu = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "Import a Kudari backup", style: .default) { [weak self] _ in self?.pickBackup() })
        menu.addAction(UIAlertAction(title: "Back up everything", style: .default) { [weak self] _ in self?.exportBackup() })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(menu, animated: true)
    }
}

/// Used in Trips and in Settings.
extension UIViewController {
    func pickBackup() {
        let picker = FilePicker(types: ["public.json", "public.data"]) { [weak self] data, _ in self?.importBackup(data) }
        present(picker, animated: true)
    }

    func importBackup(_ data: Data) {
        // On a phone in use, the settings stay as they are.
        let wasEmpty = TripStore.shared.isLoaded && TripStore.shared.summaries.isEmpty && GarageStore.shared.cars.isEmpty
        TripStore.shared.importBackup(data) { [weak self] result in
            guard let result = result else {
                self?.showAlert("That isn't a Kudari backup", "Pick the kudari_backup.json file from this app or the Android app.")
                return
            }
            var lines = ["\(result.added) \(result.added == 1 ? "drive" : "drives") added."]
            if result.alreadyHere > 0 { lines.append("\(result.alreadyHere) already on this phone.") }
            if result.unreadable > 0 { lines.append("\(result.unreadable) couldn't be read.") }
            lines += result.phone?.restore(withSettings: wasEmpty) ?? []
            // The screens take the color from the backup once the message is closed.
            let isOtherColor = Preferences.accent.color != Theme.accent
            self?.showAlert("Backup imported", lines.joined(separator: "\n")) {
                if isOtherColor { (UIApplication.shared.delegate as? AppDelegate)?.recolor(showingPicker: false) }
            }
        }
    }

    func exportBackup() {
        TripStore.shared.exportBackup { [weak self] file in
            if let file = file { self?.share([file]) } else { self?.showAlert("The backup couldn't be made") }
        }
    }
}

enum TripText {
    static func date(_ trip: Trip) -> String {
        DateFormatter.localizedString(
            from: Date(timeIntervalSince1970: Double(trip.createdAtMs) / 1000), dateStyle: .medium, timeStyle: .short
        )
    }

    /// For a list by month, such as "Thu 24 at 7:25 AM".
    static func day(_ trip: Trip) -> String {
        let date = Date(timeIntervalSince1970: Double(trip.createdAtMs) / 1000)
        if Calendar.current.isDateInToday(date) || Calendar.current.isDateInYesterday(date) {
            let words = DateFormatter()
            words.dateStyle = .medium
            words.timeStyle = .short
            words.doesRelativeDateFormatting = true
            return words.string(from: date)
        }
        let day = DateFormatter()
        day.setLocalizedDateFormatFromTemplate("EEEdMMMjmm")
        return day.string(from: date)
    }

    /// The numbers of a drive, as shown on its page and on the picture to share.
    static func stats(_ trip: Trip) -> [(name: String, value: String)] {
        let metric = Preferences.metric
        var stats: [(name: String, value: String)] = [
            ("Distance", UnitFormatter.distance(trip.distanceMeters, metric: metric)),
            ("Time", UnitFormatter.duration(trip.durationSeconds)),
            ("Average speed", UnitFormatter.speed(mph: trip.avgSpeedMph, metric: metric)),
            ("Top speed", UnitFormatter.speed(mph: trip.maxSpeedMph, metric: metric)),
            ("Peak g-force", UnitFormatter.g(trip.maxAccelerationMs2 / UnitFormatter.gravityMs2)),
            ("Over the limit", trip.speedLimitViolations == 0 ? "Never" : UnitFormatter.duration(trip.speedingDurationSeconds))
        ]
        if trip.speedLimitViolations > 0 {
            stats.append(("Times over", "\(trip.speedLimitViolations)"))
            stats.append(("Most over by", UnitFormatter.speed(mph: trip.maxExcessSpeedMph, metric: metric)))
        }
        return stats
    }
}
