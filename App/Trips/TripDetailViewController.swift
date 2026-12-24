import KudariCore
import MapLibre
import UIKit

/// One drive: its route colored by speed, a replay, its numbers and the speed graph.
final class TripDetailViewController: UIViewController {
    /// Slow to fast, light to dark.
    private static let speedColors: [UInt32] = [0xFDBA74, 0xF97316, 0xC2410C, 0x7C2D12]
    private static let replaySeconds = 20.0

    private var trip: Trip
    private let points: [CLLocationCoordinate2D]
    private var mapView: MLNMapView!
    private let lines = MapLines()
    private let car = MLNPointAnnotation()
    private let graph: SpeedGraphView
    private let slider = UISlider()
    private let moment = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel)
    private lazy var play = ActionButton(nil, icon: "play.fill") { [weak self] in self?.togglePlay() }
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var hasFramed = false

    init(_ trip: Trip) {
        self.trip = trip
        points = trip.routePoints.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
        graph = SpeedGraphView(trip.speedSamples)
        super.init(nibName: nil, bundle: nil)
        title = trip.title
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(showMenu))

        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        let content = UIStackView(.vertical, spacing: 16, [makeMap(), makeReplay(), makeStats(), makeGraph()])
        scroll.addSubview(content)
        content.pin(to: scroll, insets: UIEdgeInsets(top: 0, left: 0, bottom: 24, right: 0))
        content.widthAnchor.constraint(equalTo: scroll.widthAnchor).isActive = true
        move(to: 0)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasFramed, mapView.bounds.width > 0 else { return }
        hasFramed = true
        mapView.show(points, padding: UIEdgeInsets(top: 30, left: 30, bottom: 30, right: 30), animated: false)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopPlaying()
    }

    private func padded(_ views: [UIView]) -> UIView {
        let stack = UIStackView(.vertical, spacing: 10, views)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        return stack
    }

    private func makeMap() -> UIView {
        mapView = MLNMapView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 280), styleJSON: styleJSON)
        mapView.delegate = self
        mapView.logoView.isHidden = true
        mapView.attributionButtonPosition = .bottomRight
        // Fingers on the map scroll the page; pinching still zooms.
        mapView.isScrollEnabled = false
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        mapView.heightAnchor.constraint(equalToConstant: 280).isActive = true
        if let start = points.first {
            car.coordinate = start
            mapView.addAnnotation(car)
        }
        drawRoute()
        return mapView
    }

    private var styleJSON: String { Preferences.mapLook.styleJSON(dark: traitCollection.userInterfaceStyle == .dark) }

    /// The route in four steps of speed, each a quarter of the drive's top speed.
    private func drawRoute() {
        lines.set("route-edge", points, color: .white, width: 8, on: mapView)
        let top = max(1, trip.routePoints.map { $0.speed }.max() ?? 1)
        var parts = [[[CLLocationCoordinate2D]]](repeating: [], count: Self.speedColors.count)
        var current: [CLLocationCoordinate2D] = []
        var step = -1
        for (i, p) in trip.routePoints.enumerated() {
            let next = min(Self.speedColors.count - 1, Int(p.speed / top * Double(Self.speedColors.count)))
            if next != step {
                // Pieces share their end point, so the line has no gaps.
                if step >= 0 { parts[step].append(current + [points[i]]) }
                current = []
                step = next
            }
            current.append(points[i])
        }
        if step >= 0 { parts[step].append(current) }
        for (i, color) in Self.speedColors.enumerated() {
            lines.set("route-\(i)", parts: parts[i], color: UIColor(rgb: color), width: 5, on: mapView)
        }
    }

    private func makeReplay() -> UIView {
        play.widthAnchor.constraint(equalToConstant: 56).isActive = true
        play.accessibilityLabel = "Play the drive"
        slider.minimumTrackTintColor = Theme.accent
        slider.accessibilityLabel = "Moment in the drive"
        slider.addTarget(self, action: #selector(slid), for: .valueChanged)
        let row = UIStackView(.horizontal, spacing: 12, alignment: .center, [play, slider])

        let legend = UIStackView(.horizontal, spacing: 4, alignment: .center, [])
        legend.addArrangedSubview(UILabel.make(Theme.bodyFont(size: 12), .secondaryLabel))
        (legend.arrangedSubviews[0] as? UILabel)?.text = "Slow "
        for color in Self.speedColors {
            let swatch = UIView()
            swatch.backgroundColor = UIColor(rgb: color)
            swatch.layer.cornerRadius = 3
            swatch.size(22, 6)
            legend.addArrangedSubview(swatch)
        }
        let fast = UILabel.make(Theme.bodyFont(size: 12), .secondaryLabel)
        fast.text = " Fast"
        legend.addArrangedSubview(fast)
        legend.addArrangedSubview(UIView())
        return padded([legend, row, moment])
    }

    private func makeStats() -> UIView {
        let grid = UIStackView(.vertical, spacing: 10, [])
        let stats = TripText.stats(trip)
        for start in stride(from: 0, to: stats.count, by: 2) {
            let row = UIStackView(.horizontal, spacing: 10, stats[start..<min(start + 2, stats.count)].map(statTile))
            row.distribution = .fillEqually
            grid.addArrangedSubview(row)
        }
        let when = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
        when.text = TripText.date(trip) + (trip.destinationLabel.isEmpty ? "" : "\nTo \(trip.destinationLabel)")
        if let finds = RoadBookStore.shared.book.finds[trip.id] {
            when.text? += "\nNew roads: " + finds.map { $0.title }.joined(separator: ", ")
        }
        return padded([when, grid])
    }

    private func statTile(_ stat: (name: String, value: String)) -> UIView {
        let name = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel)
        name.text = stat.name
        let value = UILabel.make(Theme.bodyFont(size: 21))
        value.text = stat.value
        value.adjustsFontSizeToFitWidth = true
        let stack = UIStackView(.vertical, spacing: 2, [name, value])
        return card(stack)
    }

    private func card(_ content: UIView) -> UIView {
        let box = UIView()
        box.backgroundColor = Theme.card
        box.layer.cornerRadius = 14
        box.addSubview(content)
        content.pin(to: box, insets: UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
        return box
    }

    private func makeGraph() -> UIView {
        let heading = UILabel.make(Theme.bodyFont(size: 16))
        heading.text = "Speed (\(Preferences.unit.label))"
        guard trip.speedSamples.count >= 2 else {
            let note = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
            note.text = "This drive has no speed graph."
            return padded([card(UIStackView(.vertical, spacing: 8, [heading, note]))])
        }
        graph.onScrub = { [weak self] position in
            self?.stopPlaying()
            self?.move(to: position)
        }
        var keys = [key("Speed", SpeedGraphView.speedColor)]
        if trip.speedSamples.contains(where: { $0.limitKnown && $0.limit > 0 }) { keys.append(key("Limit", .secondaryLabel)) }
        if trip.speedSamples.contains(where: { $0.isSpeeding }) { keys.append(key("Over the limit", SpeedGraphView.overColor)) }
        let legend = UIStackView(.horizontal, spacing: 14, alignment: .center, keys + [UIView()])
        return padded([card(UIStackView(.vertical, spacing: 8, [heading, legend, graph]))])
    }

    private func key(_ name: String, _ color: UIColor) -> UIView {
        let swatch = UIView()
        swatch.backgroundColor = color
        swatch.layer.cornerRadius = 1.5
        swatch.size(16, 3)
        let label = UILabel.make(Theme.bodyFont(size: 12), .secondaryLabel)
        label.text = name
        return UIStackView(.horizontal, spacing: 5, alignment: .center, [swatch, label])
    }

    // MARK: Replay

    @objc private func slid() {
        stopPlaying()
        move(to: Double(slider.value))
    }

    /// Shows one moment, from 0 (start) to 1 (end), on the map, the slider and the graph.
    private func move(to position: Double) {
        slider.value = Float(position)
        graph.cursor = position
        let samples = trip.speedSamples
        let second = position * Double(samples.last?.t ?? trip.durationSeconds)
        let sample = samples.isEmpty ? nil : samples[min(samples.count - 1, Int((position * Double(samples.count - 1)).rounded()))]
        var text = UnitFormatter.duration(Int(second))
        if let s = sample {
            text += "   \(UnitFormatter.speed(mph: s.speed, metric: Preferences.metric))"
            if s.limitKnown && s.limit > 0 { text += "   limit \(Preferences.unit.display(mph: s.limit))" }
            text += "   \(UnitFormatter.g((s.latG * s.latG + s.lonG * s.lonG).squareRoot()))"
        }
        moment.text = text
        if let place = routePoint(at: position) { car.coordinate = place }
    }

    /// Route points are saved by distance, not by time, so the distance driven up to this moment
    /// comes from the speed samples.
    private lazy var distanceBySample: [Double] = {
        var sum = 0.0
        return trip.speedSamples.map { sum += $0.speed; return sum }
    }()

    private lazy var distanceByPoint: [Double] = {
        var sum = 0.0
        return trip.routePoints.indices.map { i in
            if i > 0 {
                let (a, b) = (trip.routePoints[i - 1], trip.routePoints[i])
                sum += Geo.haversineMeters(a.lat, a.lng, b.lat, b.lng)
            }
            return sum
        }
    }()

    private func routePoint(at position: Double) -> CLLocationCoordinate2D? {
        guard points.count >= 2, let total = distanceByPoint.last else { return points.first }
        var share = position
        if let all = distanceBySample.last, all > 0 {
            let i = position * Double(distanceBySample.count - 1)
            let low = Int(i), high = min(distanceBySample.count - 1, low + 1)
            share = (distanceBySample[low] + (distanceBySample[high] - distanceBySample[low]) * (i - Double(low))) / all
        }
        let target = share * total
        let high = max(1, distanceByPoint.firstIndex { $0 >= target } ?? points.count - 1)
        let span = distanceByPoint[high] - distanceByPoint[high - 1]
        let t = span > 0.01 ? min(1, max(0, (target - distanceByPoint[high - 1]) / span)) : 0
        let (a, b) = (points[high - 1], points[high])
        return CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * t, longitude: a.longitude + (b.longitude - a.longitude) * t)
    }

    private func togglePlay() {
        if link != nil {
            stopPlaying()
            return
        }
        if slider.value >= 1 { move(to: 0) }
        play.set(title: nil, icon: "pause.fill")
        lastFrame = 0
        let new = CADisplayLink(target: self, selector: #selector(step))
        new.preferredFramesPerSecond = 30
        new.add(to: .main, forMode: .common)
        link = new
    }

    @objc private func step(_ link: CADisplayLink) {
        defer { lastFrame = link.timestamp }
        guard lastFrame > 0 else { return }
        let position = Double(slider.value) + (link.timestamp - lastFrame) / Self.replaySeconds
        move(to: min(1, position))
        if position >= 1 { stopPlaying() }
    }

    private func stopPlaying() {
        guard link != nil else { return }
        link?.invalidate()
        link = nil
        play.set(title: nil, icon: "play.fill")
    }

    // MARK: Share, rename, delete

    @objc private func showMenu() {
        let menu = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        let trip = self.trip
        menu.addAction(UIAlertAction(title: "Share a picture", style: .default) { [weak self] _ in
            self?.share([ShareCard.image(for: trip)])
        })
        menu.addAction(UIAlertAction(title: "Share as GPX", style: .default) { [weak self] _ in
            if let file = try? Storage.shareable(Data(GpxCodec.gpx(for: trip).utf8), name: "\(trip.title).gpx") {
                self?.share([file])
            } else {
                self?.showAlert("The file couldn't be made")
            }
        })
        menu.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self] _ in
            self?.askForText("Rename this drive", value: trip.title, button: "Rename") { name in
                TripStore.shared.rename(trip.id, to: name) { renamed in
                    self?.trip = renamed
                    self?.title = renamed.title
                }
            }
        })
        menu.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            self?.confirm("Delete this drive?", nil, button: "Delete") {
                TripStore.shared.delete(trip.id)
                self?.navigationController?.popViewController(animated: true)
            }
        })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(menu, animated: true)
    }
}

extension TripDetailViewController: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) { lines.redraw(on: style) }

    func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? { DotView(color: Theme.accent) }
}

/// A round marker with a white ring, for replays.
final class DotView: MLNAnnotationView {
    init(color: UIColor) {
        super.init(reuseIdentifier: nil)
        frame = CGRect(x: 0, y: 0, width: 20, height: 20)
        backgroundColor = color
        layer.cornerRadius = 10
        layer.borderWidth = 3
        layer.borderColor = UIColor.white.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
