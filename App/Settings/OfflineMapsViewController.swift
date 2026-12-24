import KudariCore
import MapLibre
import UIKit

/// The saved map areas, and a way to save another.
final class OfflineMapsViewController: UITableViewController {
    private let maps = OfflineMaps.shared
    private var shownCount = 0

    init() { super.init(style: .insetGrouped) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Offline maps"
        navigationItem.largeTitleDisplayMode = .never
        shownCount = maps.areas.count
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: OfflineMaps.changed, object: nil)
    }

    @objc private func refresh() {
        // Progress comes many times a second, and must not end a swipe on a row.
        if shownCount != maps.areas.count {
            shownCount = maps.areas.count
            tableView.reloadData()
        } else {
            for path in tableView.indexPathsForVisibleRows ?? [] where path.section == 0 {
                if let cell = tableView.cellForRow(at: path) { fill(cell, maps.areas[path.row]) }
            }
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { section == 0 ? shownCount : 1 }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        section == 0 ? nil : "Save an area on Wi-Fi and the map works there without internet, in every look except Satellite. "
            + "Search and new routes still need internet, so plan the route before you leave. Keep Kudari open while it saves."
    }

    private func fill(_ cell: UITableViewCell, _ saved: OfflineMaps.Saved) {
        let size = ByteCountFormatter.string(fromByteCount: Int64(saved.pack.progress.countOfBytesCompleted), countStyle: .file)
        cell.textLabel?.text = saved.area.name
        if saved.isComplete {
            cell.detailTextLabel?.text = "Saved, \(size)"
        } else if saved.isFull {
            cell.detailTextLabel?.text = "Stopped at \(Int(saved.share * 100))%, the most one area can hold. Save the rest as a smaller area."
        } else {
            cell.detailTextLabel?.text = "\(saved.isLoading ? "Saving" : "Paused"), \(Int(saved.share * 100))%, \(size)"
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        cell.textLabel?.font = Theme.bodyFont(size: 16)
        guard indexPath.section == 0 else {
            cell.textLabel?.text = "Save an area"
            cell.textLabel?.textColor = Theme.accent
            return cell
        }
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.detailTextLabel?.numberOfLines = 0
        fill(cell, maps.areas[indexPath.row])
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else {
            let picker = PickAreaViewController()
            picker.hidesBottomBarWhenPushed = true
            navigationController?.pushViewController(picker, animated: true)
            return
        }
        let saved = maps.areas[indexPath.row]
        if saved.isLoading { maps.pause(saved) } else if !saved.isComplete && !saved.isFull { maps.resume(saved) }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { indexPath.section == 0 }

    override func tableView(_ tableView: UITableView, commit style: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if style == .delete { maps.delete(maps.areas[indexPath.row]) }
    }
}

/// A map to choose the area on: everything inside the frame is saved.
final class PickAreaViewController: UIViewController, MLNMapViewDelegate {
    private var mapView: MLNMapView!
    private let frameView = UIView()
    private let size = UILabel.make(Theme.bodyFont(size: 15), .label, lines: 0)
    private lazy var saveButton = ActionButton("Save this area") { [weak self] in self?.save() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Save an area"
        view.backgroundColor = .systemBackground
        let look: MapLook = Preferences.mapLook == .satellite ? .modern : Preferences.mapLook
        mapView = MLNMapView(frame: view.bounds, styleJSON: look.styleJSON(dark: traitCollection.userInterfaceStyle == .dark))
        mapView.delegate = self
        mapView.logoView.isHidden = true
        mapView.attributionButtonPosition = .bottomLeft
        // Saved areas are upright squares, so the map stays upright too.
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        let here = DriveSession.shared.fix
        mapView.setCenter(here?.coordinate ?? CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35), zoomLevel: here == nil ? 3 : 9.5, animated: false)

        frameView.isUserInteractionEnabled = false
        frameView.layer.borderColor = Theme.accent.cgColor
        frameView.layer.borderWidth = 3
        frameView.layer.cornerRadius = 10
        size.textAlignment = .center
        let panel = UIStackView(.vertical, spacing: 10, [size, saveButton])
        for part in [mapView, frameView, panel] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            mapView.topAnchor.constraint(equalTo: safe.topAnchor),
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.bottomAnchor.constraint(equalTo: panel.topAnchor, constant: -12),
            frameView.topAnchor.constraint(equalTo: mapView.topAnchor, constant: 24),
            frameView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24),
            frameView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            frameView.bottomAnchor.constraint(equalTo: mapView.bottomAnchor, constant: -40),
            panel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            panel.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            panel.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12)
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        showSize()
    }

    func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) { showSize() }

    private var bounds: MLNCoordinateBounds { mapView.convert(frameView.bounds, toCoordinateBoundsFrom: frameView) }

    private func showSize() {
        guard frameView.bounds.width > 0, frameView.bounds.height > 0 else { return }
        let area = bounds
        let fits = OfflineMaps.tileCount(area) <= OfflineArea.maxTiles
        let metric = Preferences.metric
        let across = Geo.haversineMeters(area.sw.latitude, area.sw.longitude, area.sw.latitude, area.ne.longitude)
        let down = Geo.haversineMeters(area.sw.latitude, area.sw.longitude, area.ne.latitude, area.sw.longitude)
        size.text = fits
            ? "\(UnitFormatter.distance(across, metric: metric)) by \(UnitFormatter.distance(down, metric: metric)), up to 50 MB"
            : "Too big to save at once. Zoom in a little."
        saveButton.isEnabled = fits
        saveButton.alpha = fits ? 1 : 0.4
    }

    private func save() {
        let area = bounds
        let ask = { [weak self] in
            guard let self = self else { return }
            self.askForText("Name this area", value: "Area \(OfflineMaps.shared.areas.count + 1)", button: "Save") { name in
                self.start(Trip.plainText(name, max: 40), area)
            }
        }
        if DriveSession.shared.isOnHotspot {
            confirm("You're on a hotspot", "Saving this area can use up to 50 MB of its data.", button: "Save anyway", then: ask)
        } else {
            ask()
        }
    }

    private func start(_ name: String, _ area: MLNCoordinateBounds) {
        saveButton.isEnabled = false
        OfflineMaps.shared.save(name, area) { [weak self] started in
            guard let self = self else { return }
            self.saveButton.isEnabled = true
            if started {
                self.navigationController?.popViewController(animated: true)
            } else {
                self.size.text = "The map server can't be reached. Check the connection and try again."
            }
        }
    }
}
