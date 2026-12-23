import KudariCore
import UIKit

/// Saved rally stages with their best times.
final class StagesViewController: UITableViewController {
    private var stages: [Stage] { StageStore.shared.stages }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Stages"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .add, target: self, action: #selector(add))
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: StageStore.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        let note = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel, lines: 0)
        note.textAlignment = .center
        note.text = "No stages yet.\n\nHold a finger on the map to set where a stage starts, then where it ends. "
            + "Or tap + to bring in a GPX file."
        tableView.backgroundView = stages.isEmpty ? note : nil
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { stages.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let stage = stages[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "stage") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "stage")
        cell.textLabel?.text = stage.name
        cell.textLabel?.font = Theme.bodyFont(size: 16)
        cell.detailTextLabel?.text = stage.bestMs.map {
            "Best \(StageTimer.format($0)), \(stage.runs) \(stage.runs == 1 ? "run" : "runs")"
        } ?? "Not driven yet"
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        navigationController?.pushViewController(StageDetailViewController(stages[indexPath.row]), animated: true)
    }

    override func tableView(_ tableView: UITableView, commit style: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard style == .delete else { return }
        let stage = stages[indexPath.row]
        confirm("Delete this stage?", "Its times go with it.", button: "Delete") { StageStore.shared.delete(stage.id) }
    }

    @objc private func add() {
        let menu = UIAlertController(
            title: "New stage", message: "To make one, hold a finger on the map where it starts and then where it ends.", preferredStyle: .actionSheet
        )
        menu.addAction(UIAlertAction(title: "Import a GPX file", style: .default) { [weak self] _ in
            let picker = FilePicker(types: ["com.topografix.gpx", "public.xml", "public.data"]) { data, name in self?.importGpx(data, name: name) }
            self?.present(picker, animated: true)
        })
        menu.addAction(UIAlertAction(title: "Go to the map", style: .default) { [weak self] _ in self?.tabBarController?.selectedIndex = 0 })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(menu, animated: true)
    }

    func importGpx(_ data: Data, name: String) {
        guard let track = GpxCodec.parse(data) else {
            showAlert("No track in this file", "The GPX file needs a track, a route or at least two waypoints.")
            return
        }
        let stage = GpxCodec.stage(from: track, fallbackName: name)
        StageStore.shared.save(stage)
        navigationController?.popToRootViewController(animated: false)
        navigationController?.pushViewController(StageDetailViewController(stage), animated: true)
    }
}
