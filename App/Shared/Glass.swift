import KudariCore
import UIKit

/// The driver's choice of glass. It has its own notification, because it changes many times a
/// second while a slider is dragged and only the glass needs to know.
enum GlassStyle {
    static let changed = Notification.Name("KudariGlassChanged")

    static var look = UserDefaults.standard.data(forKey: "glassLook").flatMap { try? JSONDecoder().decode(GlassLook.self, from: $0) } ?? GlassLook() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(look), forKey: "glassLook")
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static var isOn: Bool { look.isOn && !UIAccessibility.isReduceTransparencyEnabled }

    static func capsuleRadius(_ size: CGSize) -> CGFloat { min(size.width, size.height) / 2 * CGFloat(look.capsuleShare) }
}

/// The material of everything that floats over the map: a system blur, a thin layer of color and a
/// bright rim. iOS 13 has no Liquid Glass of its own. The rim is one stretched picture, which is
/// cheap to draw. It is solid when the driver turns glass off or iOS is set to reduce transparency.
final class GlassView: UIView {
    enum Shape { case capsule, panel }

    private let shape: Shape
    private let blur = UIVisualEffectView()
    private let fill = UIView()
    private let rim = UIImageView()
    private var drawnRadius: CGFloat = -1
    private var frost: GlassLook.Frost?

    init(_ shape: Shape = .capsule) {
        self.shape = shape
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 5)
        for part in [blur, fill] as [UIView] {
            part.clipsToBounds = true
            part.layer.cornerCurve = .continuous
        }
        for part in [blur, fill] as [UIView] {
            addSubview(part)
            part.pin(to: self)
        }
        // Placed by frame: with constraints, the picture's own size would push the glass bigger.
        addSubview(rim)
        let center = NotificationCenter.default
        for name in [
            GlassStyle.changed, UIAccessibility.reduceTransparencyStatusDidChangeNotification, UIAccessibility.darkerSystemColorsStatusDidChangeNotification
        ] { center.addObserver(self, selector: #selector(refresh), name: name, object: nil) }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Puts glass behind everything in a view.
    static func add(behind view: UIView, _ shape: Shape = .capsule) {
        let glass = GlassView(shape)
        view.insertSubview(glass, at: 0)
        glass.pin(to: view)
    }

    @objc private func refresh() {
        let look = GlassStyle.look
        let new: GlassLook.Frost = GlassStyle.isOn ? look.frost : GlassLook.Frost.none
        if new != frost {
            frost = new
            let styles: [UIBlurEffect.Style?] = [nil, .systemUltraThinMaterial, .systemThinMaterial, .systemMaterial]
            blur.effect = styles[new.rawValue].map { UIBlurEffect(style: $0) }
            blur.isHidden = new == GlassLook.Frost.none
        }
        if GlassStyle.isOn {
            let use: GlassLook.Use = shape == .panel ? .panel : .button
            fill.backgroundColor = UIColor { traits in
                let color = look.fill(dark: traits.userInterfaceStyle == .dark, for: use, moreContrast: UIAccessibility.isDarkerSystemColorsEnabled)
                return UIColor(red: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(color.alpha))
            }
            rim.alpha = CGFloat(look.shine)
        } else {
            fill.backgroundColor = Theme.card
            rim.alpha = 0
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rim.frame = bounds
        let radius = shape == .capsule ? GlassStyle.capsuleRadius(bounds.size)
            : min(CGFloat(GlassStyle.look.panelRadius), min(bounds.width, bounds.height) / 2)
        // Without a path, the shadow would be worked out again in every frame.
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        guard abs(radius - drawnRadius) > 0.1 else { return }
        drawnRadius = radius
        blur.layer.cornerRadius = radius
        fill.layer.cornerRadius = radius
        rim.image = rimPicture()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle, drawnRadius >= 0 { rim.image = rimPicture() }
    }

    /// Light caught by the edge: bright at the top, faint at the sides, a little at the bottom.
    private func rimPicture() -> UIImage {
        let radius = max(1, drawnRadius)
        let isDark = traitCollection.userInterfaceStyle == .dark
        let side = (radius * 2 + 3).rounded(.up)
        let box = CGRect(x: 0, y: 0, width: side, height: side)
        let strengths: [CGFloat] = isDark ? [0.55, 0.12, 0.28] : [1, 0.4, 0.8]
        let edge = UIEdgeInsets(top: radius + 1, left: radius + 1, bottom: radius + 1, right: radius + 1)
        return UIGraphicsImageRenderer(size: box.size).image { context in
            let line = UIBezierPath(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), cornerRadius: radius)
            context.cgContext.addPath(line.cgPath)
            context.cgContext.setLineWidth(1)
            context.cgContext.replacePathWithStrokedPath()
            context.cgContext.clip()
            let colors = strengths.map { UIColor(white: 1, alpha: $0).cgColor } as CFArray
            guard let light = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) else { return }
            context.cgContext.drawLinearGradient(light, start: .zero, end: CGPoint(x: 0, y: side), options: [])
        }.resizableImage(withCapInsets: edge, resizingMode: .stretch)
    }
}

/// A soft fade behind the clock and battery, so they stay readable over any map.
final class TopShade: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        applyColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        applyColors()
    }

    private func applyColors() {
        let color = UIColor.systemBackground.resolvedColor(with: traitCollection)
        let fade = layer as? CAGradientLayer
        fade?.colors = [0.85, 0.7, 0].map { color.withAlphaComponent(CGFloat($0)).cgColor }
        fade?.locations = [0, 0.55, 1]
    }
}

/// Springy motion, or a plain fade when iOS is set to reduce motion.
enum Motion {
    static func spring(_ seconds: Double = 0.45, bounce: CGFloat = 0.78, _ changes: @escaping () -> Void, then done: (() -> Void)? = nil) {
        if UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: changes) { _ in done?() }
        } else {
            UIView.animate(
                withDuration: seconds, delay: 0, usingSpringWithDamping: bounce, initialSpringVelocity: 0,
                options: [.allowUserInteraction, .beginFromCurrentState], animations: changes
            ) { _ in done?() }
        }
    }

    /// How a button answers a finger.
    static func press(_ view: UIView, _ isDown: Bool) {
        spring(isDown ? 0.2 : 0.4, bounce: 0.6) {
            view.alpha = isDown ? 0.75 : 1
            view.transform = isDown && !UIAccessibility.isReduceMotionEnabled ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
        }
    }

    /// Shows or hides something that floats, growing out of its place or shrinking back into it.
    static func show(_ view: UIView, _ isShown: Bool) {
        guard view.isHidden == isShown else { return }
        guard view.window != nil else {
            view.isHidden = !isShown
            return
        }
        // Hidden right away for the layout and for touches, so only appearing is animated.
        view.isHidden = !isShown
        guard isShown else { return }
        view.alpha = 0
        view.transform = UIAccessibility.isReduceMotionEnabled ? .identity : CGAffineTransform(scaleX: 0.85, y: 0.85)
        spring {
            view.alpha = 1
            view.transform = .identity
        }
    }
}
