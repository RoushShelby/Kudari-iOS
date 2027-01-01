import KudariCore
import UIKit

/// Saved rally stages with their best times.
final class StagesViewController: ListViewController {
    private var stages: [Stage] { StageStore.shared.stages }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Stages"
        navigationItem.rightBarButtonItem = .round("plus", "New stage", self, #selector(add))
        tableView.register(RouteCell.self, forCellReuseIdentifier: "stage")
        tableView.estimatedRowHeight = 84
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: StageStore.changed, object: nil)
        reload()
    }

    @objc private func reload() {
        showEmpty(
            "flag.fill", "No Stages Yet",
            "Hold a finger on the map to set where a stage starts, then where it ends. Or tap + to bring in a GPX file.", when: stages.isEmpty
        )
        tableView.reloadData()
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { stages.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let stage = stages[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "stage", for: indexPath)
        guard let row = cell as? RouteCell else { return cell }
        let driven = stage.bestTrace.map { Stage.Spot(lat: $0.lat, lng: $0.lng) }
        row.tile.show(driven.count > 1 ? driven : [stage.start, stage.finish])
        row.title.text = stage.name
        row.detail.text = stage.bestMs == nil ? "Not driven yet" : "\(stage.runs) \(stage.runs == 1 ? "run" : "runs"), best time"
        row.value.text = stage.bestMs.map(StageTimer.format)
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        navigationController?.pushViewController(StageDetailViewController(stages[indexPath.row]), animated: true)
    }

    override func tableView(
        _ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let stage = stages[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            done(false)
            self?.askToDelete(stage)
        }
        delete.image = UIImage(systemName: "trash.fill")
        let drive = UIContextualAction(style: .normal, title: "Drive") { [weak self] _, _, done in
            done(true)
            self?.drive(stage)
        }
        drive.image = UIImage(systemName: "flag.fill")
        drive.backgroundColor = Theme.accent
        let swipe = UISwipeActionsConfiguration(actions: [delete, drive])
        swipe.performsFirstActionWithFullSwipe = false
        return swipe
    }

    override func tableView(
        _ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint
    ) -> UIContextMenuConfiguration? {
        let stage = stages[indexPath.row]
        return .menu([
            UIAction("Drive This Stage", "flag.fill") { [weak self] in self?.drive(stage) },
            UIAction("Rename", "pencil") { [weak self] in
                self?.askForText("Rename this stage", value: stage.name, button: "Rename") { name in
                    var renamed = stage
                    renamed.name = Trip.plainText(name, max: 60)
                    StageStore.shared.save(renamed)
                }
            },
            UIAction("Delete", "trash", destructive: true) { [weak self] in self?.askToDelete(stage) }
        ])
    }

    private func askToDelete(_ stage: Stage) {
        confirm("Delete this stage?", "Its times go with it.", button: "Delete") { StageStore.shared.delete(stage.id) }
    }

    private func drive(_ stage: Stage) {
        guard !DriveSession.shared.isDriving else {
            showAlert("A drive is running", "End it first, then start the stage.")
            return
        }
        DriveSession.shared.go(to: stage)
        tabBarController?.selectedIndex = 0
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
