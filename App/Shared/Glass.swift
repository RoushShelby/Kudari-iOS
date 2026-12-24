import CoreMotion
import KudariCore
import UIKit

/// The driver's choice of glass. It has its own notification, because it changes many times a
/// second while a slider is dragged and only the glass needs to know.
enum GlassStyle {
    static let changed = Notification.Name("KudariGlassChanged")

    private static var saved: GlassLook {
        UserDefaults.standard.data(forKey: "glassLook").flatMap { try? JSONDecoder().decode(GlassLook.self, from: $0) } ?? GlassLook()
    }

    /// After the settings came out of a backup.
    static func reload() { look = saved }

    static var look = saved {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(look), forKey: "glassLook")
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static var isOn: Bool { look.isOn && !UIAccessibility.isReduceTransparencyEnabled }

    /// Set when the map can't keep up, until the app is opened again.
    static var isPlain = false {
        didSet { if isPlain != oldValue { NotificationCenter.default.post(name: changed, object: nil) } }
    }

    static var bend: Double { isPlain ? 0 : look.bend }

    static func capsuleRadius(_ size: CGSize) -> CGFloat { min(size.width, size.height) / 2 * CGFloat(look.capsuleShare) }
}

/// What is behind a view, blurred and bent at the edges. iOS has the parts for this since long before
/// Liquid Glass, and draws them outside of the app without copying the map, but keeps them to itself.
/// Kudari isn't in the App Store, so it may use them. Everything is looked up by name, and what an iOS
/// version doesn't have is left out.
private final class BackdropView: UIView {
    private static let backdrop = NSClassFromString("CABackdropLayer") as? CALayer.Type
    static var isAvailable: Bool { backdrop != nil }

    override class var layerClass: AnyClass { backdrop ?? CALayer.self }

    private var lens: [CGFloat] = []

    /// Every glass over the map shares one copy of what is behind it.
    var group: String? {
        didSet { if Self.isAvailable, group != oldValue { layer.setValue(group, forKey: "groupName") } }
    }

    func setBlur(_ radius: Double) {
        guard Self.isAvailable else { return }
        var filters = [Self.filter("colorSaturate", ["inputAmount": 1.5])]
        if radius > 0.2 { filters.insert(Self.filter("gaussianBlur", ["inputRadius": radius, "inputNormalizeEdges": true]), at: 0) }
        layer.filters = filters.compactMap { $0 }
        // A strong blur hides that it is worked out on fewer pixels.
        layer.setValue(radius > 8 ? 0.25 : radius > 2 ? 0.5 : 1, forKey: "scale")
    }

    func setLens(cornerRadius: CGFloat, bend: Double) {
        let new = [bounds.width, bounds.height, cornerRadius, CGFloat(bend)]
        guard new != lens else { return }
        lens = new
        let shape = GlassLens(width: Double(bounds.width), height: Double(bounds.height), cornerRadius: Double(cornerRadius), bend: bend)
        layer.setValue(shape.flatMap(Self.mesh), forKey: "meshTransform")
    }

    private static func filter(_ type: String, _ values: [String: Any]) -> NSObject? {
        let make = NSSelectorFromString("filterWithType:")
        guard let maker = NSClassFromString("CAFilter") as? NSObject.Type, maker.responds(to: make),
              let filter = maker.perform(make, with: type)?.takeUnretainedValue() as? NSObject else { return nil }
        for (key, value) in values { filter.setValue(value, forKey: key) }
        return filter
    }

    /// `CAMeshVertex` and `CAMeshFace`, as Core Animation has them in memory.
    private struct Vertex { let fromX, fromY, toX, toY, toZ: Double }
    private struct Face {
        let corners: (UInt32, UInt32, UInt32, UInt32)
        let weights: (Float, Float, Float, Float) = (0, 0, 0, 0)
    }

    private static func mesh(_ lens: GlassLens) -> NSObject? {
        typealias Make = @convention(c) (AnyObject, Selector, UInt, UnsafeRawPointer, UInt, UnsafeRawPointer, NSString) -> Unmanaged<AnyObject>?
        let make = NSSelectorFromString("meshTransformWithVertexCount:vertices:faceCount:faces:depthNormalization:")
        guard let maker = NSClassFromString("CAMeshTransform"), let method = class_getClassMethod(maker, make) else { return nil }
        let vertices = lens.points.map { Vertex(fromX: $0.shownX, fromY: $0.shownY, toX: $0.atX, toY: $0.atY, toZ: 0) }
        let faces = lens.cells.map { Face(corners: (UInt32($0[0]), UInt32($0[1]), UInt32($0[2]), UInt32($0[3]))) }
        let call = unsafeBitCast(method_getImplementation(method), to: Make.self)
        let made = vertices.withUnsafeBytes { vertices in
            faces.withUnsafeBytes { faces -> AnyObject? in
                guard let v = vertices.baseAddress, let f = faces.baseAddress else { return nil }
                return call(maker, make, UInt(lens.points.count), v, UInt(lens.cells.count), f, "none")?.takeUnretainedValue()
            }
        } as? NSObject
        // The grid is fine enough already.
        guard let mesh = made?.mutableCopy() as? NSObject else { return made }
        if mesh.responds(to: NSSelectorFromString("setSubdivisionSteps:")) { mesh.setValue(0, forKey: "subdivisionSteps") }
        return mesh
    }
}

/// The material of everything that floats over the map: the map behind it, blurred and bent, a thin
/// layer of color, and a rim that catches the light. The rim is two stretched pictures, which are cheap
/// to draw. It is all solid when the driver turns glass off or iOS is set to reduce transparency.
final class GlassView: UIView {
    enum Shape {
        case capsule, panel
        /// Clear, for the moment that it slides over something.
        case lens
    }

    private let shape: Shape
    private let pane = UIView()
    private let backdrop = BackdropView()
    private let fill = UIView()
    /// Lit from the left and from the right.
    private let rims = [UIImageView(), UIImageView()]
    private var drawnRadius: CGFloat = -1

    init(_ shape: Shape = .capsule) {
        self.shape = shape
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.shadowOpacity = 0.2
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 5)
        // The backdrop is bent, so its corners are cut by the view that holds it.
        pane.clipsToBounds = true
        pane.layer.cornerCurve = .continuous
        pane.addSubview(backdrop)
        pane.addSubview(fill)
        addSubview(pane)
        for part in [pane, backdrop, fill] as [UIView] { part.pin(to: self) }
        // Placed by frame: with constraints, the picture's own size would push the glass bigger.
        rims.forEach(addSubview)
        let center = NotificationCenter.default
        for name in [
            GlassStyle.changed, UIAccessibility.reduceTransparencyStatusDidChangeNotification, UIAccessibility.darkerSystemColorsStatusDidChangeNotification
        ] { center.addObserver(self, selector: #selector(refresh), name: name, object: nil) }
        center.addObserver(self, selector: #selector(lightMoved), name: GlassLight.moved, object: nil)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Puts glass behind everything in a view.
    @discardableResult
    static func add(behind view: UIView, _ shape: Shape = .capsule) -> GlassView {
        let glass = GlassView(shape)
        view.insertSubview(glass, at: 0)
        glass.pin(to: view)
        return glass
    }

    /// Lets all the glass in a view share its work. Only for glass that lies on the same thing.
    static func share(in view: UIView, as group: String) {
        (view as? GlassView)?.backdrop.group = group
        view.subviews.forEach { share(in: $0, as: group) }
    }

    /// Brighter while a finger is on it.
    var isLit = false {
        didSet {
            guard isLit != oldValue else { return }
            Motion.spring(0.3) {
                self.fill.alpha = self.isLit ? 0.75 : 1
                self.lightMoved()
            }
        }
    }

    @objc private func refresh() {
        let look = GlassStyle.look
        let isOn = GlassStyle.isOn
        backdrop.isHidden = !isOn
        if isOn {
            backdrop.setBlur(shape == .lens ? 0 : look.blurRadius)
            fill.backgroundColor = shape == .lens ? UIColor(white: 1, alpha: 0.08) : UIColor { [shape] traits in
                let color = look.fill(
                    dark: traits.userInterfaceStyle == .dark, for: shape == .panel ? .panel : .button, moreContrast: UIAccessibility.isDarkerSystemColorsEnabled
                )
                return UIColor(red: CGFloat(color.red), green: CGFloat(color.green), blue: CGFloat(color.blue), alpha: CGFloat(color.alpha))
            }
        } else {
            fill.backgroundColor = shape == .lens ? .tertiarySystemFill : Theme.card
        }
        lightMoved()
        setNeedsLayout()
    }

    @objc private func lightMoved() {
        let shine = GlassStyle.isOn ? CGFloat(GlassStyle.look.shine) * (isLit ? 1.4 : 1) : 0
        rims[0].alpha = min(1, shine * (1 - GlassLight.shared.side))
        rims[1].alpha = min(1, shine * GlassLight.shared.side)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        lightMoved()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rims.forEach { $0.frame = bounds }
        let radius = shape == .panel ? min(CGFloat(GlassStyle.look.panelRadius), min(bounds.width, bounds.height) / 2)
            : GlassStyle.capsuleRadius(bounds.size)
        // Without a path, the shadow would be worked out again in every frame.
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        backdrop.setLens(cornerRadius: radius, bend: !GlassStyle.isOn ? 0 : shape == .lens ? min(0.4, GlassStyle.bend) : GlassStyle.bend)
        guard abs(radius - drawnRadius) > 0.1 else { return }
        drawnRadius = radius
        pane.layer.cornerRadius = radius
        drawRims()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle, drawnRadius >= 0 { drawRims() }
    }

    private func drawRims() {
        rims[0].image = rimPicture()
        rims[1].image = rimPicture(fromRight: true)
    }

    /// Light caught by the edge: bright at the corner it comes from, a little at the one across, where
    /// it leaves the glass, and a faint glow just inside.
    private func rimPicture(fromRight: Bool = false) -> UIImage {
        let radius = max(1, drawnRadius)
        let isDark = traitCollection.userInterfaceStyle == .dark
        let side = (radius * 2 + 3).rounded(.up)
        let box = CGRect(x: 0, y: 0, width: side, height: side)
        let cap = radius + 1
        return UIGraphicsImageRenderer(size: box.size).image { context in
            let canvas = context.cgContext
            if fromRight {
                canvas.translateBy(x: side, y: 0)
                canvas.scaleBy(x: -1, y: 1)
            }
            func stroke(_ width: CGFloat, _ strengths: [CGFloat]) {
                canvas.saveGState()
                UIBezierPath(roundedRect: box, cornerRadius: radius).addClip()
                canvas.addPath(UIBezierPath(roundedRect: box, cornerRadius: radius).cgPath)
                // Only the inner half of the line is inside.
                canvas.setLineWidth(width * 2)
                canvas.replacePathWithStrokedPath()
                canvas.clip()
                let colors = strengths.map { UIColor(white: 1, alpha: $0).cgColor } as CFArray
                if let light = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 0.6, 1]) {
                    canvas.drawLinearGradient(light, start: .zero, end: CGPoint(x: side, y: side), options: [])
                }
                canvas.restoreGState()
            }
            if !isDark {
                // On a white map, only a shade tells where the glass ends.
                let shade = UIBezierPath(roundedRect: box.insetBy(dx: 0.25, dy: 0.25), cornerRadius: radius)
                UIColor(white: 0, alpha: 0.16).setStroke()
                shade.lineWidth = 0.5
                shade.stroke()
            }
            stroke(5, isDark ? [0.1, 0.02, 0.01, 0.05] : [0.3, 0.08, 0.05, 0.2])
            stroke(2.5, isDark ? [0.14, 0.03, 0.02, 0.08] : [0.35, 0.1, 0.08, 0.25])
            stroke(1, isDark ? [0.8, 0.2, 0.1, 0.45] : [1, 0.4, 0.3, 0.85])
        }.resizableImage(withCapInsets: UIEdgeInsets(top: cap, left: cap, bottom: cap, right: cap), resizingMode: .stretch)
    }
}

/// Where the light on the glass comes from. It moves a little when the phone is tilted.
final class GlassLight {
    static let moved = Notification.Name("KudariGlassLight")
    static let shared = GlassLight()

    /// 0 is the left, 1 the right.
    private(set) var side: CGFloat = 0.25
    private let manager = CMMotionManager()

    private init() {
        let center = NotificationCenter.default
        for name in [
            UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification, GlassStyle.changed,
            UIAccessibility.reduceMotionStatusDidChangeNotification, .NSProcessInfoPowerStateDidChange
        ] { center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() } }
        refresh()
    }

    private func refresh() {
        let wanted = GlassStyle.isOn && GlassStyle.look.shine > 0 && UIApplication.shared.applicationState != .background
            && !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
        guard manager.isDeviceMotionAvailable, wanted != manager.isDeviceMotionActive else { return }
        guard wanted else { return manager.stopDeviceMotionUpdates() }
        manager.deviceMotionUpdateInterval = 1 / 20
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            if let gravity = motion?.gravity { self?.tilted(gravity) }
        }
    }

    private func tilted(_ gravity: CMAcceleration) {
        let across: Double
        switch UIApplication.shared.windows.first?.windowScene?.interfaceOrientation {
        case .landscapeLeft: across = gravity.y
        case .landscapeRight: across = -gravity.y
        default: across = gravity.x
        }
        // A third of a quarter turn takes the light from one side to the other.
        let wanted = CGFloat(min(1, max(0, 0.25 - across * 1.5)))
        let new = side + (wanted - side) * 0.25
        guard abs(new - side) > 0.004 else { return }
        side = new
        NotificationCenter.default.post(name: Self.moved, object: nil)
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

    /// How a floating piece of glass answers a finger: it swells and lights up.
    static func pressGlass(_ view: UIView, _ isDown: Bool) {
        (view.subviews.first { $0 is GlassView } as? GlassView)?.isLit = isDown
        spring(isDown ? 0.25 : 0.55, bounce: isDown ? 0.7 : 0.5) {
            view.transform = isDown && !UIAccessibility.isReduceMotionEnabled ? CGAffineTransform(scaleX: 1.06, y: 1.06) : .identity
        }
    }

    /// Glass that is held gives a little toward the finger, less and less the further it goes.
    static func pull(_ view: UIView, from start: CGPoint, to now: CGPoint) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        func give(_ distance: CGFloat) -> CGFloat { 16 * tanh(distance / 90) }
        let x = give(now.x - start.x), y = give(now.y - start.y)
        let size = view.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let wide = 1.06 + (abs(x) - abs(y) * 0.4) / max(size.width, 60), tall = 1.06 + (abs(y) - abs(x) * 0.4) / max(size.height, 60)
        view.transform = CGAffineTransform(translationX: x * 0.6, y: y * 0.6).scaledBy(x: max(0.9, wide), y: max(0.9, tall))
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
