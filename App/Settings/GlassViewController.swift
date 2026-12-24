import KudariCore
import MapLibre
import UIKit

/// The glass, to the driver's taste: a map with the real panels on it, and everything that changes them.
final class GlassViewController: UIViewController {
    private static let presets: [GlassLook.Preset] = [.clear, .frosted, .tinted, .off]
    private static let tintNames = ["Orange", "Red", "Gold", "Green", "Blue", "Purple", "Gray"]

    private var look = GlassStyle.look
    private var mapView: MLNMapView!
    private let presetPicker = UISegmentedControl(items: ["Clear", "Frosted", "Tinted", "Off"])
    private let frostPicker = UISegmentedControl(items: ["None", "Light", "Medium", "Heavy"])
    private var sliders: [(UISlider, WritableKeyPath<GlassLook, Double>)] = []
    private var swatches: [UIButton] = []
    private let details = UIStackView(.vertical, spacing: 16, [])
    private let note = UILabel.make(Theme.bodyFont(size: 14), .secondaryLabel, lines: 0)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Glass"
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Reset", style: .plain, target: self, action: #selector(reset))
        view.backgroundColor = .systemGroupedBackground

        let preview = makePreview()
        presetPicker.addTarget(self, action: #selector(pickedPreset), for: .valueChanged)
        frostPicker.addTarget(self, action: #selector(pickedFrost), for: .valueChanged)
        details.addArrangedSubview(box([label("Blur"), frostPicker]))
        details.addArrangedSubview(box([
            slider("See-through", "Solid", "Clear", \.seeThrough),
            slider("Edge shine", "None", "Bright", \.shine),
            slider("Corners", "Square", "Round", \.roundness)
        ]))
        details.addArrangedSubview(box([slider("Tint", "None", "Strong", \.tintStrength), makeSwatches()]))
        let page = UIStackView(.vertical, spacing: 16, [box([presetPicker]), details, note])
        let scroll = UIScrollView()
        for part in [preview, scroll] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        scroll.addSubview(page)
        page.pin(to: scroll, insets: UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16))
        let safe = view.safeAreaLayoutGuide
        let tall = preview.heightAnchor.constraint(equalToConstant: 230)
        tall.priority = .defaultHigh
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: safe.topAnchor),
            preview.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tall, preview.heightAnchor.constraint(lessThanOrEqualTo: safe.heightAnchor, multiplier: 0.6),
            scroll.topAnchor.constraint(equalTo: preview.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            page.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32)
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil
        )
        refresh()
    }

    // MARK: Parts

    /// The map where the phone is, with a speed panel and buttons like on the drive screen.
    private func makePreview() -> UIView {
        let dark = traitCollection.userInterfaceStyle == .dark
        mapView = MLNMapView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: 230), styleJSON: Preferences.mapLook.styleJSON(dark: dark))
        mapView.logoView.isHidden = true
        mapView.isUserInteractionEnabled = false
        let here = DriveSession.shared.fix
        mapView.setCenter(here?.coordinate ?? CLLocationCoordinate2D(latitude: 39.5, longitude: -98.35), zoomLevel: here == nil ? 4 : 15, animated: false)

        let speed = UILabel.make(Theme.speedFont(size: 60))
        speed.text = "45"
        let unit = UILabel.make(Theme.bodyFont(size: 16), .secondaryLabel)
        unit.text = Preferences.unit.label
        let sign = LimitSignView()
        sign.showSample()
        let numbers = UIStackView(.horizontal, spacing: 6, alignment: .lastBaseline, [speed, unit])
        let panel = PanelView(UIStackView(.horizontal, spacing: 12, alignment: .center, [numbers, UIView(), sign]))
        let search = ActionButton("Where to?", icon: "magnifyingglass", color: .clear, textColor: .label) {}
        search.contentHorizontalAlignment = .leading
        search.makeGlass()
        let voice = MapButton("speaker.2.fill", label: "Voice") {}

        let box = UIView()
        box.clipsToBounds = true
        box.isAccessibilityElement = true
        box.accessibilityLabel = "Preview of the glass over the map"
        for part in [mapView, search, voice, panel] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            part.isUserInteractionEnabled = false
            box.addSubview(part)
        }
        mapView.pin(to: box)
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: box.topAnchor, constant: 14),
            search.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            search.trailingAnchor.constraint(equalTo: voice.leadingAnchor, constant: -10),
            voice.centerYAnchor.constraint(equalTo: search.centerYAnchor),
            voice.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -16),
            panel.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            panel.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -16),
            panel.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -16)
        ])
        return box
    }

    private func label(_ text: String) -> UILabel {
        let label = UILabel.make(Theme.bodyFont(size: 17))
        label.text = text
        return label
    }

    private func box(_ rows: [UIView]) -> UIView {
        let box = UIView()
        box.backgroundColor = Theme.card
        box.layer.cornerRadius = Theme.corner
        box.layer.cornerCurve = .continuous
        let stack = UIStackView(.vertical, spacing: 14, rows)
        box.addSubview(stack)
        stack.pin(to: box, insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))
        return box
    }

    private func slider(_ title: String, _ low: String, _ high: String, _ path: WritableKeyPath<GlassLook, Double>) -> UIView {
        let slider = UISlider()
        slider.minimumTrackTintColor = Theme.accent
        slider.accessibilityLabel = title
        slider.addTarget(self, action: #selector(slid), for: .valueChanged)
        sliders.append((slider, path))
        let ends = [low, high].map { text -> UILabel in
            let end = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel)
            end.text = text
            return end
        }
        let row = UIStackView(.horizontal, spacing: 10, alignment: .center, [ends[0], slider, ends[1]])
        return UIStackView(.vertical, spacing: 4, [label(title), row])
    }

    private func makeSwatches() -> UIView {
        swatches = zip(GlassLook.tints, Self.tintNames).map { rgb, name in
            let button = UIButton(type: .custom)
            button.size(40, 40)
            button.layer.cornerRadius = 20
            button.backgroundColor = UIColor(rgb: rgb)
            button.tintColor = .white
            button.accessibilityLabel = name
            button.addTarget(self, action: #selector(pickedTint), for: .touchUpInside)
            return button
        }
        let row = UIStackView(.horizontal, spacing: 0, swatches)
        row.distribution = .equalSpacing
        return row
    }

    // MARK: Changes

    private func change(_ edit: (inout GlassLook) -> Void) {
        edit(&look)
        GlassStyle.look = look
        refresh()
    }

    @objc private func refresh() {
        presetPicker.selectedSegmentIndex = look.preset.flatMap { Self.presets.firstIndex(of: $0) } ?? UISegmentedControl.noSegment
        frostPicker.selectedSegmentIndex = look.frost.rawValue
        for (slider, path) in sliders where !slider.isTracking { slider.setValue(Float(look[keyPath: path]), animated: true) }
        for (rgb, button) in zip(GlassLook.tints, swatches) {
            let isPicked = look.tintRgb == rgb && look.tintStrength > 0
            button.setImage(isPicked ? UIImage(systemName: "checkmark") : nil, for: .normal)
            button.accessibilityTraits = isPicked ? [.button, .selected] : .button
        }
        details.isHidden = !look.isOn
        if UIAccessibility.isReduceTransparencyEnabled {
            note.text = "Reduce Transparency is on in the iPhone's settings, so everything is solid for now."
        } else if look.isOn {
            note.text = "Behind the speed and the next turn, the glass stays thick enough to read them at a glance, whatever you pick here."
        } else {
            note.text = "Solid panels are the easiest to read, and the lightest on the phone."
        }
    }

    @objc private func pickedPreset() {
        UISelectionFeedbackGenerator().selectionChanged()
        change { $0 = GlassLook(Self.presets[presetPicker.selectedSegmentIndex]) }
    }

    @objc private func pickedFrost() {
        UISelectionFeedbackGenerator().selectionChanged()
        change { $0.frost = GlassLook.Frost(rawValue: frostPicker.selectedSegmentIndex) ?? .heavy }
    }

    @objc private func slid(_ slider: UISlider) {
        guard let path = sliders.first(where: { $0.0 === slider })?.1 else { return }
        change { $0[keyPath: path] = Double(slider.value) }
    }

    @objc private func pickedTint(_ button: UIButton) {
        guard let i = swatches.firstIndex(of: button) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        change {
            $0.tintRgb = GlassLook.tints[i]
            // A color that can't be seen would look like a broken button.
            if $0.tintStrength < 0.2 { $0.tintStrength = 0.6 }
        }
    }

    @objc private func reset() {
        UISelectionFeedbackGenerator().selectionChanged()
        change { $0 = GlassLook() }
    }
}
