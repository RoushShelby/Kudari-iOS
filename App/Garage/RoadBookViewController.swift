import KudariCore
import MapLibre
import UIKit

extension RoadTier {
    var color: UIColor {
        switch self {
        case .straight: return UIColor(rgb: 0x71717A)
        case .sweeper: return UIColor(rgb: 0x2563EB)
        case .twisty: return UIColor(rgb: 0xEA580C)
        case .touge: return UIColor(rgb: 0xDC2626)
        }
    }
}

enum RoadText {
    /// "4.2 mi", or "4.2 mi of 6.1 mi" when the road's length is known.
    static func driven(_ road: RoadEntry) -> String {
        let metric = Preferences.metric
        let driven = UnitFormatter.distance(road.drivenMeters, metric: metric)
        return road.totalMeters.map { "\(driven) of \(UnitFormatter.distance(max($0, road.drivenMeters), metric: metric))" } ?? driven
    }

    static func share(_ share: Double) -> String { share >= 1 ? "Done" : "\(Int(share * 100))%" }

    static func date(_ ms: Int64) -> String {
        DateFormatter.localizedString(from: Date(timeIntervalSince1970: Double(ms) / 1000), dateStyle: .medium, timeStyle: .none)
    }

    static func count(_ n: Int, _ what: String) -> String { "\(n) \(what)\(n == 1 ? "" : "s")" }
}

/// Every named road that was driven, as a list or on a map.
final class RoadBookViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private enum Order: Int, CaseIterable {
        case newest, twistiest, mostDriven, map
        var label: String { ["Newest", "Twistiest", "Most driven", "Map"][rawValue] }
    }

    private let store = RoadBookStore.shared
    private let picker = UISegmentedControl(items: Order.allCases.map { $0.label })
    private let totals = UIStackView(.vertical, spacing: 0, [])
    private let summary = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let mapBox = UIView()
    private var mapView: MLNMapView?
    private let lines = MapLines()
    private var roads: [RoadEntry] = []

    private var order: Order { Order(rawValue: picker.selectedSegmentIndex) ?? .newest }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Road Book"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground
        picker.selectedSegmentIndex = 0
        picker.addTarget(self, action: #selector(reload), for: .valueChanged)
        table.dataSource = self
        table.delegate = self
        ListStyle.prepare(table)
        table.register(RouteCell.self, forCellReuseIdentifier: "road")
        table.estimatedRowHeight = 84
        let top = UIStackView(.vertical, spacing: 10, [totals, picker, summary])
        top.isLayoutMarginsRelativeArrangement = true
        top.layoutMargins = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
        let all = UIStackView(.vertical, spacing: 0, [top, table, mapBox])
        all.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            all.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            all.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            all.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: RoadBookStore.changed, object: nil)
        reload()
        store.update()
    }

    @objc private func reload() {
        let book = store.book
        switch order {
        case .newest, .map: roads = book.roads
        case .twistiest: roads = book.roads.sorted { ($0.twistiness, $0.drivenMeters) > ($1.twistiness, $1.drivenMeters) }
        case .mostDriven: roads = book.roads.sorted { ($0.drives, $0.drivenMeters) > ($1.drives, $1.drivenMeters) }
        }
        totals.arrangedSubviews.forEach { $0.removeFromSuperview() }
        totals.addArrangedSubview(StatsRow([
            (book.roads.count == 1 ? "Road" : "Roads", "\(book.roads.count)"),
            ("Explored", UnitFormatter.distance(book.newRoadMeters, metric: Preferences.metric)),
            ("Touge", "\(book.count(.touge))")
        ]))
        summary.isHidden = book.waiting == 0
        summary.text = "\(RoadText.count(book.waiting, "drive")) still to look up. This needs internet."
        table.isHidden = order == .map
        mapBox.isHidden = order != .map
        table.backgroundView = roads.isEmpty
            ? EmptyView("book.fill", "No Roads Yet", "Drive one and it shows up here, with how twisty it is and how much of it you've done.") : nil
        table.reloadData()
        if order == .map { showMap() }
    }

    private func showMap() {
        let map: MLNMapView
        if let made = mapView {
            map = made
        } else {
            view.layoutIfNeeded()
            let dark = traitCollection.userInterfaceStyle == .dark
            map = MLNMapView(frame: mapBox.bounds, styleJSON: Preferences.mapLook.styleJSON(dark: dark))
            map.delegate = self
            map.logoView.isHidden = true
            map.attributionButtonPosition = .bottomRight
            mapBox.addSubview(map)
            map.pin(to: mapBox)
            mapView = map
        }
        for tier in RoadTier.allCases {
            lines.set(tier.label, parts: roads.filter { $0.tier == tier }.flatMap { $0.driven.map(MapLines.coordinates) }, color: tier.color, width: 5, on: map)
        }
        map.show(roads.flatMap { $0.driven.flatMap(MapLines.coordinates) }, padding: UIEdgeInsets(top: 40, left: 30, bottom: 60, right: 30), animated: false)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { roads.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let road = roads[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "road", for: indexPath)
        guard let row = cell as? RouteCell else { return cell }
        row.tile.show(road.driven.map { $0.map { Stage.Spot(lat: $0.lat, lng: $0.lng) } }, road.tier.color)
        row.title.text = road.title
        row.detail.text = "\(road.tier.label)\n\(RoadText.driven(road))"
        row.value.text = road.share.map(RoadText.share)
        return cell
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        ListStyle.round(cell, in: tableView, at: indexPath)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        navigationController?.pushViewController(RoadViewController(roads[indexPath.row]), animated: true)
    }
}

extension RoadBookViewController: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) { lines.redraw(on: style) }
}

/// One road: where it was driven, how much is left and how twisty it is.
final class RoadViewController: UIViewController {
    private var road: RoadEntry
    private var mapView: MLNMapView!
    private let lines = MapLines()
    private let headline = UILabel.make(Theme.speedFont(size: 30))
    private let note = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
    private let done = UIProgressView(progressViewStyle: .default)
    private let twist = UIProgressView(progressViewStyle: .default)
    private let tier = UILabel.make(Theme.bodyFont(size: 17))
    private let facts = UILabel.make(Theme.bodyFont(size: 15), .label, lines: 0)
    private var isLooking = false
    private var hasFramed = false

    init(_ road: RoadEntry) {
        self.road = road
        super.init(nibName: nil, bundle: nil)
        title = road.title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        navigationItem.largeTitleDisplayMode = .never
        let dark = traitCollection.userInterfaceStyle == .dark
        mapView = MLNMapView(frame: view.bounds, styleJSON: Preferences.mapLook.styleJSON(dark: dark))
        mapView.delegate = self
        mapView.logoView.isHidden = true
        mapView.attributionButtonPosition = .bottomRight
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false

        for bar in [done, twist] {
            bar.trackTintColor = .tertiarySystemFill
            bar.layer.cornerRadius = 4
            bar.clipsToBounds = true
            bar.heightAnchor.constraint(equalToConstant: 8).isActive = true
        }
        done.progressTintColor = Theme.accent
        let info = UIStackView(.vertical, spacing: 8, [headline, done, note, tier, twist, facts])
        info.setCustomSpacing(16, after: note)
        info.setCustomSpacing(16, after: twist)
        info.isLayoutMarginsRelativeArrangement = true
        info.layoutMargins = UIEdgeInsets(top: 14, left: 16, bottom: 16, right: 16)
        for part in [mapView, info] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            mapView.topAnchor.constraint(equalTo: safe.topAnchor),
            mapView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mapView.bottomAnchor.constraint(equalTo: info.topAnchor),
            info.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            info.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            info.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: RoadBookStore.changed, object: nil)
        if road.canLookUpWhole {
            isLooking = true
            RoadBookStore.shared.lookUpWhole(road) { [weak self] _ in
                self?.isLooking = false
                self?.reload()
            }
        }
        reload()
    }

    @objc private func reload() {
        let before = road.totalMeters
        if let now = RoadBookStore.shared.book.roads.first(where: { $0.isSameRoad(as: road) }) { road = now }
        headline.text = RoadText.driven(road) + " driven"
        done.isHidden = road.share == nil
        done.progress = Float(road.share ?? 0)
        if let share = road.share {
            note.text = share >= 1 ? "You've driven all of it." : "\(RoadText.share(share)) done. The gray part is still to drive."
        } else if isLooking {
            note.text = "Finding out how long the whole road is…"
        } else if road.canLookUpWhole {
            note.text = "Its full length couldn't be looked up right now."
        } else {
            note.text = "This one goes on too far to finish, so it just counts your \(Preferences.metric ? "kilometers" : "miles")."
        }
        tier.text = "\(road.tier.label)   \(RoadText.count(road.corners, "corner")), \(RoadText.count(road.hairpins, "hairpin"))"
        twist.progress = Float(road.twistiness)
        twist.progressTintColor = road.tier.color
        let car = GarageStore.shared.cars.first { $0.id == road.firstVehicleId }.map { " in \($0.name)" } ?? ""
        facts.text = "First driven \(RoadText.date(road.firstDrivenMs))\(car)\nLast driven \(RoadText.date(road.lastDrivenMs))\n\(RoadText.count(road.drives, "drive"))"
        lines.set("left", parts: road.notDriven.map(MapLines.coordinates), color: .systemGray, width: 5, on: mapView)
        lines.set("driven", parts: road.driven.map(MapLines.coordinates), color: Theme.accent, width: 6, on: mapView)
        if before != road.totalMeters { frameRoad(animated: true) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasFramed, mapView.bounds.width > 0, mapView.bounds.height > 0 else { return }
        hasFramed = true
        frameRoad(animated: false)
    }

    private func frameRoad(animated: Bool) {
        mapView.show((road.driven + road.notDriven).flatMap(MapLines.coordinates), padding: UIEdgeInsets(top: 30, left: 30, bottom: 30, right: 30), animated: animated)
    }
}

extension RoadViewController: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) { lines.redraw(on: style) }
}
