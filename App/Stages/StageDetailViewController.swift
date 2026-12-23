import KudariCore
import MapLibre
import UIKit

/// One stage: where it is, its times, and the best run replayed against the latest.
final class StageDetailViewController: UIViewController {
    private static let bestColor = UIColor(rgb: 0x2563EB)
    private static let replaySeconds = 20.0

    private var stage: Stage
    private var mapView: MLNMapView!
    private let lines = MapLines()
    private let best = MLNPointAnnotation()
    private let latest = MLNPointAnnotation()
    private let times = UILabel.make(Theme.bodyFont(size: 16), .label, lines: 0)
    private let gap = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)
    private let slider = UISlider()
    private lazy var play = ActionButton(nil, icon: "play.fill", color: .tertiarySystemFill, textColor: .label) { [weak self] in self?.togglePlay() }
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var hasFramed = false

    init(_ stage: Stage) {
        self.stage = stage
        super.init(nibName: nil, bundle: nil)
        title = stage.name
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var canReplay: Bool { stage.runs >= 2 && stage.bestTrace.count >= 2 && stage.lastTrace.count >= 2 }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(showMenu))

        let dark = traitCollection.userInterfaceStyle == .dark
        mapView = MLNMapView(frame: view.bounds, styleJSON: Preferences.mapLook.styleJSON(dark: dark))
        mapView.delegate = self
        mapView.logoView.isHidden = true
        mapView.attributionButtonPosition = .bottomRight
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        mapView.setContentHuggingPriority(.defaultLow, for: .vertical)

        let drive = ActionButton("Drive this stage", icon: "flag.fill") { [weak self] in self?.drive() }
        play.widthAnchor.constraint(equalToConstant: 56).isActive = true
        play.accessibilityLabel = "Replay the runs"
        slider.minimumTrackTintColor = Theme.accent
        slider.addTarget(self, action: #selector(slid), for: .valueChanged)
        let replay = UIStackView(.horizontal, spacing: 12, alignment: .center, [play, slider])
        replay.isHidden = !canReplay
        let info = UIStackView(.vertical, spacing: 10, [times, gap, replay, drive])
        info.isLayoutMarginsRelativeArrangement = true
        info.layoutMargins = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)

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
        showStage()
        move(to: 0)
    }

    private var outline: [CLLocationCoordinate2D] {
        if stage.bestTrace.count >= 2 { return stage.bestTrace.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) } }
        return ([stage.start] + stage.via + [stage.finish]).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
    }

    private func showStage() {
        lines.set("stage", outline, color: .systemGray, width: 5, on: mapView)
        for (spot, name) in [(stage.start, "Start"), (stage.finish, "Finish")] {
            let pin = MLNPointAnnotation()
            pin.coordinate = CLLocationCoordinate2D(latitude: spot.lat, longitude: spot.lng)
            pin.title = name
            mapView.addAnnotation(pin)
        }
        guard let bestMs = stage.bestMs else {
            times.text = "Not driven yet. The clock starts at the start line and stops at the finish."
            gap.isHidden = true
            return
        }
        times.text = "Best \(StageTimer.format(bestMs))" + (stage.lastMs.map { "   Latest \(StageTimer.format($0))" } ?? "")
        if canReplay {
            mapView.addAnnotations([best, latest])
        } else {
            gap.text = "Drive it again to replay the two runs side by side."
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !hasFramed, mapView.bounds.width > 0, mapView.bounds.height > 0 else { return }
        hasFramed = true
        mapView.show(outline, padding: UIEdgeInsets(top: 50, left: 40, bottom: 40, right: 40), animated: false)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopPlaying()
    }

    private func drive() {
        guard !DriveSession.shared.isDriving else {
            showAlert("A drive is running", "End it first, then start the stage.")
            return
        }
        DriveSession.shared.go(to: stage)
        let tabs = tabBarController
        navigationController?.popViewController(animated: false)
        tabs?.selectedIndex = 0
    }

    // MARK: Replay

    @objc private func slid() {
        stopPlaying()
        move(to: Double(slider.value))
    }

    private func move(to position: Double) {
        slider.value = Float(position)
        guard canReplay else { return }
        let length = max(stage.bestTrace.last?.tMs ?? 0, stage.lastTrace.last?.tMs ?? 0)
        let now = Int64(position * Double(length))
        for (pin, trace) in [(best, stage.bestTrace), (latest, stage.lastTrace)] {
            if let at = TracePoint.at(trace, now) { pin.coordinate = CLLocationCoordinate2D(latitude: at.lat, longitude: at.lng) }
        }
        let behind = TracePoint.gap(best: stage.bestTrace, latest: stage.lastTrace, at: min(now, stage.lastTrace.last?.tMs ?? now)) ?? 0
        gap.text = "\(StageTimer.format(now))   Blue is the best run, orange the latest: "
            + (abs(behind) < 100 ? "level" : "\(StageTimer.format(abs(behind))) \(behind > 0 ? "behind" : "ahead")")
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

    @objc private func showMenu() {
        let menu = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        let stage = self.stage
        menu.addAction(UIAlertAction(title: "Share as GPX", style: .default) { [weak self] _ in
            if let file = try? Storage.shareable(Data(GpxCodec.gpx(for: stage).utf8), name: "\(stage.name).gpx") {
                self?.share([file])
            } else {
                self?.showAlert("The file couldn't be made")
            }
        })
        menu.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self] _ in
            self?.askForText("Rename this stage", value: stage.name, button: "Rename") { name in
                self?.stage.name = Trip.plainText(name, max: 60)
                self?.title = self?.stage.name
                if let changed = self?.stage { StageStore.shared.save(changed) }
            }
        })
        menu.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            self?.confirm("Delete this stage?", "Its times go with it.", button: "Delete") {
                StageStore.shared.delete(stage.id)
                self?.navigationController?.popViewController(animated: true)
            }
        })
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(menu, animated: true)
    }
}

extension StageDetailViewController: MLNMapViewDelegate {
    func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) { lines.redraw(on: style) }

    func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
        if annotation === best { return DotView(color: Self.bestColor) }
        if annotation === latest { return DotView(color: Theme.accent) }
        return nil
    }

    func mapView(_ mapView: MLNMapView, annotationCanShowCallout annotation: MLNAnnotation) -> Bool { annotation.title??.isEmpty == false }
}
