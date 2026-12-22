import KudariCore
import UIKit

/// The speedometer card. Tapping it switches between mph and km/h.
final class SpeedCardView: UIControl {
    private static let unitKey = "speedUnit"

    private let speedLabel = UILabel()
    private let unitLabel = UILabel()
    private let statusLabel = UILabel()
    private var speedMph = 0.0
    private var unit = SpeedUnit(rawValue: UserDefaults.standard.string(forKey: unitKey) ?? "") ?? .mph

    init() {
        super.init(frame: .zero)
        layer.cornerRadius = 22
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        blur.isUserInteractionEnabled = false
        blur.layer.cornerRadius = 22
        blur.clipsToBounds = true

        speedLabel.font = Theme.speedFont(size: 76)
        speedLabel.textColor = .label
        unitLabel.font = Theme.bodyFont(size: 17)
        unitLabel.textColor = .secondaryLabel
        statusLabel.font = Theme.bodyFont(size: 13)
        statusLabel.textColor = .secondaryLabel
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .right

        let speedRow = UIStackView(arrangedSubviews: [speedLabel, unitLabel])
        speedRow.alignment = .lastBaseline
        speedRow.spacing = 6
        let row = UIStackView(arrangedSubviews: [speedRow, statusLabel])
        row.alignment = .center
        row.spacing = 12
        row.isUserInteractionEnabled = false
        speedLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        unitLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        for view in [blur, row] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20)
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Switches between miles and kilometers per hour"
        addTarget(self, action: #selector(switchUnit), for: .touchUpInside)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(speedMph: Double) {
        self.speedMph = speedMph
        refresh()
    }

    func show(status: String) {
        if statusLabel.text != status { statusLabel.text = status }
    }

    private func refresh() {
        let text = String(unit.display(mph: speedMph))
        // Called every frame, so labels are only touched when the number really changes.
        if speedLabel.text != text || unitLabel.text != unit.label {
            speedLabel.text = text
            unitLabel.text = unit.label
            accessibilityLabel = "Speed \(text) \(unit.label)"
        }
    }

    @objc private func switchUnit() {
        unit = unit.other
        UserDefaults.standard.set(unit.rawValue, forKey: Self.unitKey)
        UISelectionFeedbackGenerator().selectionChanged()
        refresh()
    }
}
