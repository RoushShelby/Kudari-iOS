import KudariCore
import MapLibre
import UIKit

/// What a drive was worth, right after it ends: its route with the new roads lit up, the XP going
/// into the car's level, and what it added to the Road Book.
final class DriveCompleteViewController: UIViewController {
    /// The three lines of XP come one by one, then the level bar fills up.
    private static let lineSeconds = 0.5
    private static let barSeconds = 1.6

    private let trip: Trip
    private let points: [CLLocationCoordinate2D]
    private var mapView: MLNMapView!
    private let lines = MapLines()
    private var hasFramed = false

    private var reward: DriveReward?
    private let earnings = UIStackView(.vertical, spacing: 10, [])
    private var amounts: [(label: UILabel, xp: Int)] = []
    private let total = UILabel.make(Theme.speedFont(size: 34), Theme.accent)
    private let news = UILabel.make(Theme.bodyFont(size: 17, .semibold), lines: 0)
    private let level = LevelView()
    private var link: CADisplayLink?
    private var startedAt: CFTimeInterval = 0
    private var shownLevel = 0
    private var hasAppeared = false

    private let found = UIStackView(.vertical, spacing: 10, [])

    init(_ trip: Trip) {
        self.trip = trip
        points = trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
        super.init(nibName: nil, bundle: nil)
        title = "Drive complete"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(close))

        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        let content = UIStackView(.vertical, spacing: 12, [makeMap(), makeNumbers(), card(earnings), card(found), makeButtons()])
        scroll.addSubview(content)
        content.pin(to: scroll, insets: UIEdgeInsets(top: 12, left: 16, bottom: 24, right: 16))
        content.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32).isActive = true

        earnings.superview?.isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(showRoads), name: RoadBookStore.changed, object: nil)
        showRoads()
        GarageStore.shared.reward(for: trip.id) { [weak self] in self?.receive($0) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasFramed, mapView.bounds.width > 0 else { return }
        hasFramed = true
        mapView.show(points, padding: UIEdgeInsets(top: 24, left: 24, bottom: 24, right: 24), animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        count()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // The link would keep this page alive.
        finishCounting()
    }

    @objc private func close() { dismiss(animated: true) }

    // MARK: Parts

    private func card(_ content: UIView) -> UIView {
        let box = UIView()
        box.backgroundColor = Theme.card
        box.layer.cornerRadius = Theme.corner
        box.layer.cornerCurve = .continuous
        box.addSubview(content)
        content.pin(to: box, insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
        return box
    }

    private func makeMap() -> UIView {
        let look = Preferences.mapLook.styleJSON(dark: traitCollection.userInterfaceStyle == .dark)
        mapView = MLNMapView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 200), styleJSON: look)
        mapView.delegate = self
        mapView.logoView.isHidden = true
        mapView.attributionButtonPosition = .bottomRight
        // Only a picture of the drive. Its own page has the map to zoom into. The ⓘ still works.
        mapView.isScrollEnabled = false
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        mapView.isZoomEnabled = false
        mapView.layer.cornerRadius = Theme.corner
        mapView.layer.cornerCurve = .continuous
        mapView.clipsToBounds = true
        mapView.heightAnchor.constraint(equalToConstant: 200).isActive = true
        lines.set("edge", points, color: .white, width: 8, on: mapView)
        lines.set("route", points, color: UIColor(rgb: 0x71717A), width: 5, on: mapView)
        return mapView
    }

    private func makeNumbers() -> UIView {
        let row = UIStackView(.horizontal, spacing: 8, TripText.stats(trip).prefix(3).map { stat in
            let value = UILabel.make(Theme.speedFont(size: 26))
            value.text = stat.value
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.6
            let name = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel)
            name.text = stat.name
            name.adjustsFontSizeToFitWidth = true
            name.minimumScaleFactor = 0.7
            return UIStackView(.vertical, spacing: 0, [value, name])
        })
        row.distribution = .fillEqually
        return card(row)
    }

    private func makeButtons() -> UIView {
        let trip = self.trip
        let all = ActionButton("All stats", icon: "chart.bar.fill", color: .tertiarySystemFill, textColor: .label) { [weak self] in
            self?.navigationController?.pushViewController(TripDetailViewController(trip), animated: true)
        }
        let share = ActionButton("Share", icon: "square.and.arrow.up") { [weak self] in
            self?.present(UINavigationController(rootViewController: ShareCardViewController(trip)), animated: true)
        }
        let row = UIStackView(.horizontal, spacing: 12, [all, share])
        row.distribution = .fillEqually
        return row
    }

    // MARK: XP

    private func receive(_ new: DriveReward?) {
        guard let new = new else { return }
        reward = new
        let metric = Preferences.metric
        func distance(_ miles: Double) -> String { UnitFormatter.distance(miles * 1609.344, metric: metric) }
        for (what, xp) in [
            ("\(distance(new.xp.miles)) driven", new.xp.forMiles),
            ("\(distance(new.xp.newRoadMiles)) of new road", new.xp.forNewRoads),
            ("Drive finished", new.xp.forFinishing)
        ] where xp > 0 {
            let name = UILabel.make(Theme.bodyFont(size: 16), lines: 0)
            name.text = what
            let amount = UILabel.make(Theme.speedFont(size: 22))
            amount.setContentCompressionResistancePriority(.required, for: .horizontal)
            earnings.addArrangedSubview(UIStackView(.horizontal, spacing: 8, alignment: .firstBaseline, [name, UIView(), amount]))
            amounts.append((amount, xp))
        }
        let car = UILabel.make(Theme.bodyFont(size: 17, .semibold), lines: 0)
        car.text = GarageStore.shared.cars.first { $0.id == trip.vehicleId }?.name ?? "Total"
        earnings.addArrangedSubview(UIStackView(.horizontal, spacing: 8, alignment: .firstBaseline, [car, UIView(), total]))
        earnings.addArrangedSubview(level)
        news.isHidden = true
        news.textColor = Theme.accent
        earnings.addArrangedSubview(news)
        shownLevel = new.before.level
        show(at: 0)
        earnings.superview?.isHidden = false
        count()
    }

    private var countingSeconds: Double { Double(amounts.count) * Self.lineSeconds + Self.barSeconds }

    private func count() {
        guard hasAppeared, reward != nil, link == nil, startedAt == 0 else { return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            finishCounting()
            return
        }
        startedAt = CACurrentMediaTime()
        let new = CADisplayLink(target: self, selector: #selector(step))
        new.preferredFramesPerSecond = 30
        new.add(to: .main, forMode: .common)
        link = new
    }

    @objc private func step(_ link: CADisplayLink) {
        let seconds = link.timestamp - startedAt
        if seconds >= countingSeconds { finishCounting() } else { show(at: max(0, seconds)) }
    }

    private func finishCounting() {
        link?.invalidate()
        link = nil
        guard reward != nil else { return }
        startedAt = CACurrentMediaTime()
        show(at: countingSeconds)
    }

    private func show(at seconds: Double) {
        guard let reward = reward else { return }
        func part(_ start: Double, _ length: Double) -> Double { min(1, max(0, (seconds - start) / length)) }
        var sum = 0
        for (i, line) in amounts.enumerated() {
            let start = Double(i) * Self.lineSeconds
            let now = Int((Double(line.xp) * part(start, Self.lineSeconds)).rounded())
            sum += now
            line.label.show("+\(now)")
            line.label.superview?.alpha = CGFloat(part(start, Self.lineSeconds / 3))
        }
        total.show("+\(UnitFormatter.count(sum)) XP")

        let filled = part(countingSeconds - Self.barSeconds, Self.barSeconds)
        let eased = filled * filled * (3 - 2 * filled)
        let now = reward.before.adding(xp: Int((Double(reward.xp.total) * eased).rounded()))
        level.show(now)
        guard now.level > shownLevel else { return }
        shownLevel = now.level
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if now.rank != reward.before.rank {
            news.text = "New rank: \(now.rank.label)! You reached level \(now.level)."
        } else {
            news.text = "Level up! You reached level \(now.level)."
        }
        guard news.isHidden else { return }
        Motion.spring {
            self.news.isHidden = false
            self.view.layoutIfNeeded()
        }
    }

    // MARK: Roads

    /// The names can come a moment later, when the road data has loaded.
    @objc private func showRoads() {
        let book = RoadBookStore.shared.book
        let finds = book.finds[trip.id] ?? []
        for view in found.arrangedSubviews { view.removeFromSuperview() }
        let heading = UILabel.make(Theme.bodyFont(size: 17, .semibold), lines: 0)
        found.addArrangedSubview(heading)
        found.superview?.isHidden = finds.isEmpty && book.waiting == 0
        guard !finds.isEmpty else {
            heading.text = "New roads"
            let note = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
            note.text = "The road names will show up here and in your Road Book once they are looked up. That needs internet."
            found.addArrangedSubview(note)
            return
        }
        heading.text = RoadText.count(finds.count, "new road") + " in your Road Book"
        for road in finds.prefix(8) { found.addArrangedSubview(RoadButton(road) { [weak self] in self?.open(road) }) }
        if finds.count > 8 {
            let more = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel)
            more.text = "And \(finds.count - 8) more"
            found.addArrangedSubview(more)
        }
        for tier in RoadTier.allCases {
            let parts = finds.filter { $0.tier == tier }.flatMap { $0.driven.map(MapLines.coordinates) }
            // Gray is for roads already known, so a new straight one gets the accent color.
            lines.set("new-\(tier.rawValue)", parts: parts, color: tier == .straight ? Theme.accent : tier.color, width: 6, on: mapView)
        }
    }

    private func open(_ road: RoadEntry) { navigationController?.pushViewController(RoadViewController(road), animated: true) }
}

extension DriveCompleteViewController: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) { lines.redraw(on: style) }
}

/// A found road that opens its page.
private final class RoadButton: UIControl {
    private let onTap: () -> Void

    init(_ road: RoadEntry, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        let dot = UIView()
        dot.backgroundColor = road.tier == .straight ? Theme.accent : road.tier.color
        dot.layer.cornerRadius = 6
        dot.size(12, 12)
        let name = UILabel.make(Theme.bodyFont(size: 16), lines: 0)
        name.text = road.title
        let detail = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel, lines: 0)
        detail.text = "\(road.tier.label), \(RoadText.driven(road))"
        let arrow = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
        arrow.tintColor = .tertiaryLabel
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        arrow.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(.horizontal, spacing: 12, alignment: .center, [dot, UIStackView(.vertical, spacing: 0, [name, detail]), arrow])
        row.isUserInteractionEnabled = false
        addSubview(row)
        row.pin(to: self)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "\(road.title), \(detail.text ?? "")"
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.5 : 1 } }

    @objc private func tapped() { onTap() }
}
