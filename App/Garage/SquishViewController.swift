import KudariCore
import UIKit

/// Turns a photo of the driver's car into a chibi one, right on the phone.
final class SquishViewController: UIViewController {
    private let photo: UIImage
    private let scene: String
    private let onDone: (UIImage, _ facesRight: Bool) -> Void

    private let stage = SquishStageView()
    private let status = UILabel.make(Theme.bodyFont(size: 16), .secondaryLabel, lines: 0)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let strengths = UISegmentedControl(items: CarSquish.Strength.allCases.map { $0.label })
    private let facing = UISegmentedControl(items: ["Faces left", "Faces right"])
    private var controls: [UIView] = []

    private var mask: CarMask?
    private var cut: PixelImage?
    /// Where the cut-out is in the photo.
    private var place = CGRect.zero
    private var wheels: [CarSquish.Wheel] = []
    private var level: (car: PixelImage, wheels: [CarSquish.Wheel])?
    private var art: UIImage?
    /// Goes up with every new picture, so that an older one that is still being made is dropped.
    private var turn = 0
    private var hasStarted = false

    init(photo: UIImage, scene: String, onDone: @escaping (UIImage, Bool) -> Void) {
        self.photo = photo.scaled(toFit: CarFinder.maxSide)
        self.scene = scene
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Chibi my car"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemGroupedBackground

        strengths.selectedSegmentIndex = CarSquish.Strength.medium.rawValue
        strengths.addTarget(self, action: #selector(restyled), for: .valueChanged)
        facing.selectedSegmentIndex = 0
        spinner.hidesWhenStopped = true
        status.textAlignment = .center
        func gray(_ title: String, _ icon: String, _ work: @escaping () -> Void) -> ActionButton {
            ActionButton(title, icon: icon, color: .tertiarySystemFill, textColor: .label, onTap: work)
        }
        let fix = UIStackView(.horizontal, spacing: 10, [
            gray("Cut-out", "scissors") { [weak self] in self?.fixCutOut() },
            gray("Wheels", "smallcircle.fill.circle") { [weak self] in self?.fixWheels() },
            gray("Replay", "play.fill") { [weak self] in self?.remake(plays: true) }
        ])
        fix.distribution = .fillEqually
        let use = ActionButton("Use this car", icon: "checkmark") { [weak self] in self?.finish() }
        controls = [strengths, facing, fix, use]
        controls.forEach { $0.isHidden = true }
        let wait = UIStackView(.vertical, spacing: 8, alignment: .center, [spinner, status])
        let stack = UIStackView(.vertical, spacing: 16, [stage, wait] + controls)
        let scroll = UIScrollView()
        view.addSubview(scroll)
        scroll.pin(to: view)
        scroll.addSubview(stack)
        stack.pin(to: scroll, insets: UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16))
        stack.widthAnchor.constraint(equalTo: scroll.widthAnchor, constant: -32).isActive = true
        stage.heightAnchor.constraint(equalTo: stage.widthAnchor, multiplier: 9 / 16).isActive = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasStarted else { return }
        hasStarted = true
        stage.show(photo: photo)
        wait("Looking for your car\u{2026}")
        CarFinder.shared.find(in: photo, at: nil) { [weak self] mask in
            guard let self = self else { return }
            guard let mask = mask else {
                self.spinner.stopAnimating()
                self.status.text = "Kudari couldn't find a car in this photo. One that shows the whole car from the side works best."
                return
            }
            self.use(mask)
        }
    }

    private func wait(_ text: String) {
        status.text = text
        spinner.startAnimating()
    }

    // MARK: Making it

    /// Cuts the car out and looks for its wheels.
    private func use(_ new: CarMask) {
        mask = new
        wait("Cutting it out\u{2026}")
        turn += 1
        let (photo, alpha, current) = (self.photo, new.alpha, turn)
        DispatchQueue.global(qos: .userInitiated).async {
            let whole = photo.pixels().flatMap { $0.pixels.count == alpha.count ? CarSquish.cut($0, alpha: alpha) : nil }
            let box = whole?.bounds(minAlpha: 40)
            let cut = box.flatMap { whole?.cropped(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
            let wheels = cut.map(CarSquish.wheels) ?? []
            DispatchQueue.main.async {
                guard current == self.turn else { return }
                guard let cut = cut, let box = box, wheels.count == 2 else {
                    self.spinner.stopAnimating()
                    self.status.text = "There is too little of the car left. Try another photo."
                    return
                }
                self.cut = cut
                self.place = CGRect(x: box.x, y: box.y, width: box.width, height: box.height)
                self.use(wheels, guessesSide: true)
            }
        }
    }

    private func use(_ new: [CarSquish.Wheel], guessesSide: Bool = false) {
        guard let cut = cut else { return }
        wheels = new
        turn += 1
        let current = turn
        DispatchQueue.global(qos: .userInitiated).async {
            let level = CarSquish.leveled(cut, wheels: new)
            let facesRight = CarSquish.facesRight(level.car, wheels: level.wheels)
            DispatchQueue.main.async {
                guard current == self.turn else { return }
                self.level = level
                if guessesSide { self.facing.selectedSegmentIndex = facesRight ? 1 : 0 }
                self.remake(plays: true)
            }
        }
    }

    @objc private func restyled() { remake(plays: false) }

    private func remake(plays: Bool) {
        guard let level = level, let strength = CarSquish.Strength(rawValue: strengths.selectedSegmentIndex) else { return }
        turn += 1
        let current = turn
        DispatchQueue.global(qos: .userInitiated).async {
            let art = UIImage(CarSquish.picture(level.car, wheels: level.wheels, strength: strength))
            let car = plays ? UIImage(level.car) : nil
            let outline = plays ? CarSquish.outline(level.car).map { CGPoint(x: $0.x, y: $0.y) } : []
            let slices = plays ? CarSquish.slices(level.car, wheels: level.wheels, strength: strength) : []
            DispatchQueue.main.async {
                guard current == self.turn, let art = art else { return }
                self.art = art
                self.spinner.stopAnimating()
                self.status.text = "Made on this phone. Your photo was not sent anywhere."
                self.controls.forEach { $0.isHidden = false }
                let shown = GarageCar(name: "Your chibi car", presetKey: "", backgroundKey: self.scene, createdAtMs: 0)
                if let car = car {
                    self.stage.play(.init(
                        photo: self.photo, carInPhoto: self.place, car: car, outline: outline, wheels: level.wheels, slices: slices, art: art
                    ), for: shown)
                } else {
                    self.stage.show(shown, art: art)
                }
            }
        }
    }

    func finish() {
        if let art = art { onDone(art, facing.selectedSegmentIndex == 1) }
    }

    // MARK: Correcting it

    func fixCutOut() {
        guard let mask = mask else { return }
        navigationController?.pushViewController(CutOutViewController(photo: photo, mask: mask) { [weak self] in self?.use($0) }, animated: true)
    }

    func fixWheels() {
        guard let picture = cut.flatMap({ UIImage($0) }) else { return }
        navigationController?.pushViewController(WheelsViewController(car: picture, wheels: wheels) { [weak self] in self?.use($0) }, animated: true)
    }
}

/// Corrects which part of the photo is the car: tap another car, or paint with a finger.
final class CutOutViewController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private enum Tool: Int, CaseIterable {
        case erase, add, pick
        var label: String { ["Erase", "Add back", "Pick car"][rawValue] }
        var help: String {
            ["Paint over what isn't your car. Pinch to zoom in.", "Paint over parts of your car that are missing.", "Tap the car you want."][rawValue]
        }
    }

    private let photo: UIImage
    private var mask: CarMask
    private let onDone: (CarMask) -> Void
    private let scroll = UIScrollView()
    private let picture: UIImageView
    private let veil = UIView()
    private let veilShape = CALayer()
    private let tools = UISegmentedControl(items: Tool.allCases.map { $0.label })
    private let help = UILabel.make(Theme.bodyFont(size: 15), .secondaryLabel, lines: 0)
    private var paint = UILongPressGestureRecognizer()
    private lazy var undoButton = UIBarButtonItem(barButtonSystemItem: .undo, target: self, action: #selector(undoStroke))
    private var last: CGPoint?
    private var fitted = CGSize.zero

    private var tool: Tool { Tool(rawValue: tools.selectedSegmentIndex) ?? .erase }

    init(photo: UIImage, mask: CarMask, onDone: @escaping (CarMask) -> Void) {
        self.photo = photo
        self.mask = mask
        self.onDone = onDone
        picture = UIImageView(image: photo)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Cut-out"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItems = [UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(finish)), undoButton]
        scroll.backgroundColor = .black
        scroll.delegate = self
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        // One finger paints, two move the photo.
        scroll.panGestureRecognizer.minimumNumberOfTouches = 2
        scroll.addSubview(picture)
        picture.addSubview(veil)
        veil.backgroundColor = UIColor(rgb: 0x0B0B0F).withAlphaComponent(0.78)
        veil.layer.mask = veilShape
        paint = UILongPressGestureRecognizer(target: self, action: #selector(painted))
        paint.minimumPressDuration = 0
        paint.delegate = self
        picture.isUserInteractionEnabled = true
        picture.addGestureRecognizer(paint)
        picture.isAccessibilityElement = true
        picture.accessibilityLabel = "Your photo. What is dark is left out."

        tools.selectedSegmentIndex = 0
        tools.addTarget(self, action: #selector(changedTool), for: .valueChanged)
        help.textAlignment = .center
        let below = UIStackView(.vertical, spacing: 10, [tools, help])
        [scroll, below].forEach {
            view.addSubview($0)
            $0.translatesAutoresizingMaskIntoConstraints = false
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor), scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: below.topAnchor, constant: -14),
            below.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16), below.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            below.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -14)
        ])
        // A swipe from the edge would go back instead of painting.
        navigationController?.interactivePopGestureRecognizer?.isEnabled = false
        changedTool()
        redraw()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.interactivePopGestureRecognizer?.isEnabled = true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard scroll.bounds.size != fitted, scroll.bounds.width > 0 else { return }
        fitted = scroll.bounds.size
        scroll.zoomScale = 1
        let scale = min(fitted.width / photo.size.width, fitted.height / photo.size.height)
        picture.frame = CGRect(x: 0, y: 0, width: photo.size.width * scale, height: photo.size.height * scale)
        veil.frame = picture.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        veilShape.frame = picture.bounds
        CATransaction.commit()
        scroll.contentSize = picture.frame.size
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 6
        center()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { cancelStroke() }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { cancelStroke() }
    func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// Two fingers move the photo, so what the first one drew before that is taken back.
    private func cancelStroke() {
        guard last != nil else { return }
        last = nil
        mask.undo()
        redraw()
        paint.isEnabled = false
        paint.isEnabled = true
    }

    private func center() {
        scroll.contentInset = UIEdgeInsets(
            top: max(0, (scroll.bounds.height - picture.frame.height) / 2), left: max(0, (scroll.bounds.width - picture.frame.width) / 2), bottom: 0, right: 0
        )
    }

    private func redraw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        veilShape.contents = mask.background
        CATransaction.commit()
        undoButton.isEnabled = mask.canUndo
    }

    @objc private func changedTool() { help.text = tool.help }

    @objc private func undoStroke() {
        mask.undo()
        redraw()
    }

    @objc private func finish() {
        onDone(mask)
        navigationController?.popViewController(animated: true)
    }

    @objc private func painted(_ touch: UILongPressGestureRecognizer) {
        let at = touch.location(in: picture), scale = photo.size.width / max(1, picture.bounds.width)
        let point = CGPoint(x: at.x * scale, y: at.y * scale)
        if tool == .pick {
            if touch.state == .ended { pick(CGPoint(x: at.x / picture.bounds.width, y: at.y / picture.bounds.height)) }
            return
        }
        switch touch.state {
        case .began: mask.remember()
        case .changed: break
        default:
            last = nil
            return
        }
        mask.draw(from: last ?? point, to: CGPoint(x: point.x + 0.1, y: point.y), width: 26 * scale / scroll.zoomScale, erases: tool == .erase)
        last = point
        redraw()
    }

    private func pick(_ point: CGPoint) {
        help.text = "Looking\u{2026}"
        view.isUserInteractionEnabled = false
        CarFinder.shared.find(in: photo, at: point) { [weak self] found in
            guard let self = self else { return }
            self.view.isUserInteractionEnabled = true
            self.help.text = found == nil ? "There is nothing to cut out there. Tap the middle of the car." : self.tool.help
            guard let found = found else { return }
            self.mask = found
            self.redraw()
        }
    }
}

/// Puts two circles on the wheels, so they stay round.
final class WheelsViewController: UIViewController {
    /// A circle to drag by its middle, with a dot on its edge that makes it bigger or smaller.
    private final class Ring: UIView {
        let dot = UIView()

        init() {
            super.init(frame: .zero)
            layer.borderWidth = 3
            layer.borderColor = Theme.accent.cgColor
            backgroundColor = Theme.accent.withAlphaComponent(0.18)
            dot.backgroundColor = .white
            dot.layer.cornerRadius = 11
            dot.layer.borderWidth = 3
            dot.layer.borderColor = Theme.accent.cgColor
            addSubview(dot)
            isAccessibilityElement = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            layer.cornerRadius = bounds.width / 2
            dot.frame = CGRect(x: bounds.width - 11, y: bounds.midY - 11, width: 22, height: 22)
        }

        // The dot sticks out, and a finger is wider than the line.
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: -24, dy: -24).contains(point) }
    }

    private let car: UIImage
    private var wheels: [CarSquish.Wheel]
    private let onDone: ([CarSquish.Wheel]) -> Void
    private let picture = UIImageView()
    private let rings = [Ring(), Ring()]
    private var resizes = false
    private var before = CarSquish.Wheel(x: 0, y: 0, radius: 0)

    init(car: UIImage, wheels: [CarSquish.Wheel], onDone: @escaping ([CarSquish.Wheel]) -> Void) {
        self.car = car
        self.wheels = wheels
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Wheels"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(finish))
        picture.image = car
        picture.isUserInteractionEnabled = true
        view.addSubview(picture)
        for (i, ring) in rings.enumerated() {
            ring.accessibilityLabel = i == 0 ? "Left wheel" : "Right wheel"
            ring.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged)))
            picture.addSubview(ring)
        }
        let help = UILabel.make(Theme.bodyFont(size: 16), .secondaryLabel, lines: 0)
        help.text = "Drag each circle onto a wheel, and its dot until the circle is as big as the tire."
        help.textAlignment = .center
        view.addSubview(help)
        help.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            help.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 24), help.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -24),
            help.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -24)
        ])
    }

    private var scale: CGFloat { picture.bounds.width / car.size.width }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let room = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 28, dy: 60)
        let fit = min(room.width / car.size.width, room.height / car.size.height)
        let size = CGSize(width: car.size.width * fit, height: car.size.height * fit)
        picture.frame = CGRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height)
        placeRings()
    }

    private func placeRings() {
        for (ring, wheel) in zip(rings, wheels) {
            let r = CGFloat(wheel.radius) * scale
            ring.frame = CGRect(x: CGFloat(wheel.x) * scale - r, y: CGFloat(wheel.y) * scale - r, width: 2 * r, height: 2 * r)
        }
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        guard let ring = pan.view as? Ring, let i = rings.firstIndex(of: ring) else { return }
        let moved = pan.translation(in: picture)
        if pan.state == .began {
            before = wheels[i]
            let start = pan.location(in: ring)
            resizes = start.x - moved.x > ring.bounds.width * 0.8
        }
        let w = Double(car.size.width), dx = Double(moved.x / scale), dy = Double(moved.y / scale)
        if resizes {
            wheels[i].radius = min(w * 0.16, max(w * 0.03, before.radius + dx))
        } else {
            wheels[i].x = min(w, max(0, before.x + dx))
            wheels[i].y = min(Double(car.size.height), max(0, before.y + dy))
        }
        placeRings()
    }

    @objc private func finish() {
        onDone(wheels.sorted { $0.x < $1.x })
        navigationController?.popViewController(animated: true)
    }
}
