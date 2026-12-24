import KudariCore
import UIKit

/// The card at the bottom of the drive screen: route choices, speed, limit, g meter and the
/// buttons that start and end a drive.
final class DriveCardView: UIView {
    private let session = DriveSession.shared

    // Route, before the drive starts
    private let planTitle = UILabel.make(Theme.bodyFont(size: 20, .semibold))
    private let planDetail = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 2)
    private let routePicker = UISegmentedControl()
    private lazy var planRow: UIStackView = {
        let text = UIStackView(.vertical, spacing: 2, [planTitle, planDetail])
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24)), for: .normal)
        close.tintColor = .tertiaryLabel
        close.accessibilityLabel = "Cancel this route"
        close.size(44, 44)
        close.addTarget(self, action: #selector(cancelPlan), for: .touchUpInside)
        return UIStackView(.horizontal, spacing: 8, alignment: .center, [text, close])
    }()

    // Speed
    private let speed = UILabel.make(Theme.speedFont(size: 68))
    private let unit = UILabel.make(Theme.bodyFont(size: 16), .secondaryLabel)
    private let sign = LimitSignView()
    private let gMeter = GMeterView()
    private let road = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel)

    private var gauges = UIStackView()

    private let notice = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel, lines: 2)

    // Drive
    private let driveInfo = UILabel.make(Theme.bodyFont(size: 15, .semibold))
    private let routeInfo = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel)
    private let stageInfo = UILabel.make(Theme.speedFont(size: 30))
    private let testInfo = UILabel.make(Theme.bodyFont(size: 11), .tertiaryLabel)
    private lazy var infoRow = UIStackView(.horizontal, spacing: 8, [driveInfo, routeInfo])

    private lazy var start = ActionButton("Start drive", icon: "play.fill") { [weak self] in
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        self?.session.startDrive()
    }
    private lazy var pause = ActionButton("Pause", icon: "pause.fill", color: .tertiarySystemFill, textColor: .label) { [weak self] in
        guard let session = self?.session else { return }
        if session.recorder.state == .paused { session.resumeDrive() } else { session.pauseDrive() }
    }
    private lazy var stop = ActionButton("End", icon: "stop.fill", color: Theme.danger) { [weak self] in
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        self?.session.stopDrive()
    }

    /// The speed limit sign was tapped.
    var onSign: (() -> Void)?
    private var speedMph = 0.0
    var fps: Int?

    init() {
        super.init(frame: .zero)
        speed.setContentCompressionResistancePriority(.required, for: .horizontal)
        speed.setContentHuggingPriority(.required, for: .horizontal)
        unit.setContentCompressionResistancePriority(.required, for: .horizontal)
        routeInfo.textAlignment = .right
        routeInfo.adjustsFontSizeToFitWidth = true
        routeInfo.minimumScaleFactor = 0.7
        driveInfo.setContentCompressionResistancePriority(.required, for: .horizontal)

        sign.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tappedSign)))
        let speedRow = UIStackView(.horizontal, spacing: 6, alignment: .lastBaseline, [speed, unit])
        gauges = UIStackView(.horizontal, spacing: 12, alignment: .center, [speedRow, UIView(), sign, gMeter])
        let buttons = UIStackView(.horizontal, spacing: 10, [start, pause, stop])
        buttons.distribution = .fillEqually
        let all = UIStackView(.vertical, spacing: 8, [planRow, routePicker, gauges, road, stageInfo, infoRow, notice, buttons, testInfo])
        all.setCustomSpacing(0, after: gauges)
        all.setCustomSpacing(4, after: buttons)

        let panel = PanelView(all, insets: UIEdgeInsets(top: 10, left: 18, bottom: 14, right: 18))
        addSubview(panel)
        panel.pin(to: self)

        routePicker.addTarget(self, action: #selector(pickRoute), for: .valueChanged)
        speedRow.isAccessibilityElement = true
        speedRow.accessibilityLabel = "Speed"
        gauges.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(switchUnit)))
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Called every frame.
    func show(speedMph new: Double) {
        speedMph = new
        speed.show(String(Preferences.unit.display(mph: new)))
        if session.isDriving { gMeter.show(lateral: session.gMeter.lateral, longitudinal: session.gMeter.longitudinal) }
    }

    /// Called when the session changes, about once a second.
    func refresh() {
        let driving = session.isDriving
        unit.show(Preferences.unit.label)
        speed.show(String(Preferences.unit.display(mph: speedMph)))
        speed.textColor = session.recorder.isSpeeding ? Theme.warning : .label
        sign.show(session.limit, speeding: session.recorder.isSpeeding)
        road.show(session.limit?.roadName)
        hide(road, session.limit?.roadName == nil || (!driving && session.hasPlan))
        hide(gMeter, !driving)
        notice.show(session.notice)
        hide(notice, session.notice == nil)

        hide(start, driving)
        hide(pause, !driving)
        hide(stop, !driving)
        let paused = session.recorder.state == .paused
        pause.set(title: paused ? "Resume" : "Pause", icon: paused ? "play.fill" : "pause.fill")
        start.set(title: session.stage != nil ? "Start stage" : "Start drive", icon: "play.fill")

        refreshPlan(driving)
        refreshDrive(driving)
        refreshStage(driving)
        hide(testInfo, !Preferences.showTestInfo)
        if Preferences.showTestInfo { testInfo.show(testText) }
    }

    private func refreshPlan(_ driving: Bool) {
        let planning = session.hasPlan && !driving
        hide(planRow, !planning)
        hide(routePicker, !planning || session.routes.count < 2)
        // Standing still, the route matters and the speed doesn't.
        hide(gauges, planning && speedMph < 3)
        guard planning else { return }
        planTitle.show(session.destination?.name)
        if let error = session.routeError {
            planDetail.show(error)
        } else if session.isFindingRoute {
            planDetail.show("Finding the way…")
        } else if let route = session.route {
            var parts = [TripInfo.timeLeft(route.durationSeconds), TripInfo.distanceLeft(route.distanceMeters, metric: Preferences.metric)]
            if let via = route.mainRoad { parts.append("via \(via)") }
            if route.usesTolls { parts.append("toll road") }
            planDetail.show(parts.joined(separator: ", "))
        }
        let titles = session.routes.map { "\(TripInfo.timeLeft($0.durationSeconds)), \(TripInfo.distanceLeft($0.distanceMeters, metric: Preferences.metric))" }
        let shown = (0..<routePicker.numberOfSegments).map { routePicker.titleForSegment(at: $0) ?? "" }
        if titles != shown {
            routePicker.removeAllSegments()
            for (i, title) in titles.enumerated() { routePicker.insertSegment(withTitle: title, at: i, animated: false) }
        }
        if routePicker.selectedSegmentIndex != session.selectedRoute { routePicker.selectedSegmentIndex = session.selectedRoute }
    }

    private func refreshDrive(_ driving: Bool) {
        hide(infoRow, !driving)
        guard driving else { return }
        let recorder = session.recorder
        let time = UnitFormatter.duration(recorder.elapsedSeconds(nowMs: Clock.nowMs))
        driveInfo.show("\(time)  \(UnitFormatter.distance(recorder.distanceMeters, metric: Preferences.metric))")
        routeInfo.show(session.follower.map { follower in
            let arrival = DateFormatter.localizedString(
                from: Date().addingTimeInterval(follower.remainingSeconds), dateStyle: .none, timeStyle: .short
            )
            return "\(TripInfo.timeLeft(follower.remainingSeconds)), \(TripInfo.distanceLeft(follower.remainingMeters, metric: Preferences.metric)), \(arrival)"
        })
    }

    private func refreshStage(_ driving: Bool) {
        guard driving, let timer = session.stageTimer else {
            hide(stageInfo, true)
            return
        }
        hide(stageInfo, false)
        guard let elapsed = timer.elapsedMs(nowMs: Clock.nowMs) else {
            stageInfo.show("Drive to the start line")
            stageInfo.textColor = .secondaryLabel
            return
        }
        let delta = timer.deltaMs.map { ($0 < 0 ? "  -" : "  +") + StageTimer.format(abs($0)) } ?? ""
        stageInfo.show(StageTimer.format(elapsed) + delta)
        stageInfo.textColor = timer.isOverLimit ? Theme.warning : (timer.deltaMs ?? 0) < 0 ? .systemGreen : .label
    }

    private var testText: String {
        var parts: [String] = []
        if session.isLocationDenied {
            parts.append("Location is off")
        } else if let accuracy = session.accuracyMeters {
            parts.append("GPS ±\(Int(accuracy.rounded())) m")
        } else {
            parts.append("Finding GPS…")
        }
        if let fps = fps { parts.append("\(fps) fps") }
        parts.append("iOS \(UIDevice.current.systemVersion)")
        return parts.joined(separator: "  ")
    }

    /// Setting `isHidden` again to the same value confuses UIStackView, so only real changes count.
    private func hide(_ view: UIView, _ hidden: Bool) {
        if view.isHidden != hidden { view.isHidden = hidden }
    }

    @objc private func tappedSign() { onSign?() }

    @objc private func cancelPlan() { session.clearPlan() }
    @objc private func pickRoute() {
        UISelectionFeedbackGenerator().selectionChanged()
        session.selectRoute(routePicker.selectedSegmentIndex)
    }

    @objc private func switchUnit() {
        Preferences.unit = Preferences.unit.other
        UISelectionFeedbackGenerator().selectionChanged()
    }
}
