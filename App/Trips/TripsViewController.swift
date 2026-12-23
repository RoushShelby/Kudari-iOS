import KudariCore
import UIKit

/// All saved drives, newest first, under their totals.
final class TripsViewController: UITableViewController {
    private var trips: [Trip] { TripStore.shared.summaries }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Trips"
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis.circle"), style: .plain, target: self, action: #selector(showMenu)
        )
        navigationItem.rightBarButtonItem?.accessibilityLabel = "Import and back up"
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(reload), name: TripStore.changed, object: nil)
        center.addObserver(self, selector: #selector(reload), name: Preferences.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        let note = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel, lines: 0)
        note.textAlignment = .center
        note.text = "No drives yet. Press Start drive, or just drive: Kudari starts by itself."
        tableView.backgroundView = trips.isEmpty && TripStore.shared.isLoaded ? note : nil
        tableView.reloadData()
    }

    // MARK: Table

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { trips.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard !trips.isEmpty else { return nil }
        let meters = trips.reduce(0) { $0 + $1.distanceMeters }
        let seconds = trips.reduce(0) { $0 + $1.durationSeconds }
        return "\(trips.count) \(trips.count == 1 ? "drive" : "drives"), "
            + "\(TripInfo.distanceLeft(meters, metric: Preferences.metric)), \(TripInfo.timeLeft(Double(seconds)))"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let trip = trips[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "trip") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "trip")
        cell.textLabel?.text = trip.title
        cell.textLabel?.font = Theme.bodyFont(size: 16)
        cell.detailTextLabel?.text = [
            TripText.date(trip),
            UnitFormatter.distance(trip.distanceMeters, metric: Preferences.metric),
            UnitFormatter.duration(trip.durationSeconds),
            "top \(UnitFormatter.speed(mph: trip.maxSpeedMph, metric: Preferences.metric))"
        ].joined(separator: ", ")
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 2
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) { open(trips[indexPath.row]) }

    func open(_ trip: Trip) {
        TripStore.shared.load(trip.id) { [weak self] full in
            guard let full = full else {
                self?.showAlert("This drive couldn't be opened")
                return
            }
            self?.navigationController?.pushViewController(TripDetailViewController(full), animated: true)
        }
    }

    override func tableView(_ tableView: UITableView, commit style: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard style == .delete else { return }
        let trip = trips[indexPath.row]
        confirm("Delete this drive?", trip.title, button: "Delete") { TripStore.shared.delete(trip.id) }
    }

    // MARK: Import and back up

    @objc private func showMenu() {
        let menu = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        menu.addAction(UIAlertAction(title: "Import a Kudari backup", style: .default) { [weak self] _ in self?.pickBackup() })
        menu.addAction(UIAlertAction(title: "Back up all drives", style: .default) { [weak self] _ in self?.exportBackup() })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(menu, animated: true)
    }

    private func pickBackup() {
        let picker = FilePicker(types: ["public.json", "public.data"]) { [weak self] data, _ in self?.importBackup(data) }
        present(picker, animated: true)
    }

    func importBackup(_ data: Data) {
        TripStore.shared.importBackup(data) { [weak self] result in
            guard let result = result else {
                self?.showAlert("That isn't a Kudari backup", "Pick the kudari_backup.json file from the Android app.")
                return
            }
            var lines = ["\(result.added) \(result.added == 1 ? "drive" : "drives") added."]
            if result.alreadyHere > 0 { lines.append("\(result.alreadyHere) already on this phone.") }
            if result.unreadable > 0 { lines.append("\(result.unreadable) couldn't be read.") }
            self?.showAlert("Backup imported", lines.joined(separator: "\n"))
        }
    }

    private func exportBackup() {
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
