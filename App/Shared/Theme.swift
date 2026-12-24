import KudariCore
import UIKit

enum Theme {
    static let accent = UIColor(rgb: 0xEA580C)
    /// Over the limit, delete, stop.
    static let danger = UIColor(rgb: 0xDC2626)
    /// The same for words and numbers on glass, brighter in the dark.
    static let warning = UIColor { UIColor(rgb: GlassLook.warning(dark: $0.userInterfaceStyle == .dark)) }
    /// How round cards and sections are.
    static let corner: CGFloat = 22
    static let card = UIColor.secondarySystemGroupedBackground

    static func speedFont(size: CGFloat) -> UIFont {
        UIFont(name: "SairaCondensed-Bold", size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }

    /// The iPhone's own font. It follows the text size set in iOS, up to half as large again.
    static func bodyFont(size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: size, weight: weight), maximumPointSize: size * 1.5)
    }

    /// For cards, signs and pictures, where everything has its own fixed place.
    static func cardFont(size: CGFloat) -> UIFont {
        UIFont(name: "Geist-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium)
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1
        )
    }
}

extension UILabel {
    static func make(_ font: UIFont, _ color: UIColor = .label, lines: Int = 1) -> UILabel {
        let label = UILabel()
        label.font = font
        label.textColor = color
        label.numberOfLines = lines
        // Only has an effect on fonts that grow with the text size.
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    /// Labels on the drive screen are refreshed many times a second, so only real changes count.
    func show(_ new: String?) { if text != new { text = new } }
}

extension UIView {
    func pin(to other: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom)
        ])
    }

    func size(_ width: CGFloat, _ height: CGFloat) {
        widthAnchor.constraint(equalToConstant: width).isActive = true
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }
}

extension UIStackView {
    convenience init(_ axis: NSLayoutConstraint.Axis, spacing: CGFloat, alignment: Alignment = .fill, _ views: [UIView]) {
        self.init(arrangedSubviews: views)
        self.axis = axis
        self.spacing = spacing
        self.alignment = alignment
    }
}

/// A rounded panel of glass over the map.
final class PanelView: UIView {
    init(_ content: UIView, insets: UIEdgeInsets = UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)) {
        super.init(frame: .zero)
        GlassView.add(behind: self, .panel)
        addSubview(content)
        content.pin(to: self, insets: insets)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}

/// A filled button with a title, an icon, or both. At least 44 points high.
final class ActionButton: UIButton {
    private let onTap: () -> Void

    init(_ title: String?, icon: String? = nil, color: UIColor = Theme.accent, textColor: UIColor = .white, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        backgroundColor = color
        tintColor = textColor
        setTitleColor(textColor, for: .normal)
        titleLabel?.font = Theme.bodyFont(size: 17, .semibold)
        titleLabel?.adjustsFontForContentSizeCategory = true
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.7
        layer.cornerCurve = .continuous
        NotificationCenter.default.addObserver(self, selector: #selector(roundAgain), name: GlassStyle.changed, object: nil)
        set(title: title, icon: icon)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func roundAgain() { setNeedsLayout() }

    /// Glass instead of a color, for a button that floats over the map.
    func makeGlass() {
        backgroundColor = .clear
        GlassView.add(behind: self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = GlassStyle.capsuleRadius(bounds.size)
        if let glass = subviews.first(where: { $0 is GlassView }) { sendSubviewToBack(glass) }
    }

    override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { Motion.press(self, isHighlighted) } } }

    func set(title: String?, icon: String?) {
        if self.title(for: .normal) != title { setTitle(title, for: .normal) }
        let size = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        setImage(icon.flatMap { UIImage(systemName: $0, withConfiguration: size) }, for: .normal)
        let gap: CGFloat = title != nil && icon != nil ? 6 : 0
        imageEdgeInsets = UIEdgeInsets(top: 0, left: -gap, bottom: 0, right: gap)
        contentEdgeInsets = UIEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
    }

    @objc private func tapped() { onTap() }
}

/// A round button on the map.
final class MapButton: UIButton {
    private let onTap: () -> Void

    init(_ icon: String, label: String, onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        tintColor = .label
        GlassView.add(behind: self)
        size(50, 50)
        show(icon, label: label)
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ icon: String, label: String) {
        guard accessibilityLabel != label else { return }
        setImage(UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)), for: .normal)
        accessibilityLabel = label
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let glass = subviews.first(where: { $0 is GlassView }) { sendSubviewToBack(glass) }
    }

    override var isHighlighted: Bool { didSet { if isHighlighted != oldValue { Motion.press(self, isHighlighted) } } }

    @objc private func tapped() { onTap() }
}

extension UIViewController {
    func showAlert(_ title: String, _ message: String? = nil) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    func askForText(_ title: String, value: String, button: String, then done: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField {
            $0.text = value
            $0.autocapitalizationType = .sentences
            $0.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: button, style: .default) { [weak alert] _ in
            let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty { done(text) }
        })
        present(alert, animated: true)
    }

    func confirm(_ title: String, _ message: String?, button: String, then done: @escaping () -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: button, style: .destructive) { _ in done() })
        present(alert, animated: true)
    }

    func share(_ items: [Any]) {
        present(UIActivityViewController(activityItems: items, applicationActivities: nil), animated: true)
    }
}
