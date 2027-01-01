import KudariCore
import UIKit

/// How the driver's shared pictures look. It is kept, so the next one starts the same way.
struct ShareLook: Codable, Equatable {
    enum Layout: String, Codable, CaseIterable {
        case route, stats, rally, minimal
        var label: String { ["Route", "All stats", "Rally", "Minimal"][ShareLook.Layout.allCases.firstIndex(of: self) ?? 0] }
    }

    enum Background: String, Codable, CaseIterable {
        case plain, checkered, rally, garage, studio
        var label: String { ["Plain", "Flag", "Rally", "Garage", "Studio"][ShareLook.Background.allCases.firstIndex(of: self) ?? 0] }

        var picture: UIImage? {
            switch self {
            case .plain, .checkered: return nil
            case .rally: return UIImage(named: "scene-rally.jpg")
            case .garage: return UIImage(named: "scene-garage.jpg")
            case .studio: return UIImage(named: "scene-minimal.jpg")
            }
        }
    }

    enum Tint: String, Codable, CaseIterable {
        case orange, red, gold, green, blue, purple, silver

        func color(dark: Bool) -> UIColor { UIColor(rgb: rgb(dark: dark)) }

        func rgb(dark: Bool) -> UInt32 {
            let pair: (UInt32, UInt32)
            switch self {
            case .orange: pair = (0xFF7A3D, 0xE85D1F)
            case .red: pair = (0xFB7185, 0xBE123C)
            case .gold: pair = (0xFBBF24, 0xA16207)
            case .green: pair = (0x4ADE80, 0x15803D)
            case .blue: pair = (0x38BDF8, 0x0369A1)
            case .purple: pair = (0xC084FC, 0x7E22CE)
            case .silver: pair = (0xD4D4D8, 0x3F3F46)
            }
            return dark ? pair.0 : pair.1
        }
    }

    var layout = Layout.route
    var background = Background.plain
    var tint = Tint.orange
    var isDark = true
    var showsCar = false
    var showsDate = true
    /// Nil for the shiniest one the car has unlocked.
    var finish: CardFinish?
}

/// A picture of a drive to send to friends: the shape of the route and its numbers. It has no map
/// and no street names, so it doesn't say where the drive was.
struct ShareCard {
    static let size = CGSize(width: 1080, height: 1350)

    let trip: Trip
    let look: ShareLook
    /// The picture of the car that was driven, when it is to be shown.
    let car: UIImage?
    var finish = CardFinish.plain

    private var accent: UIColor { look.tint.color(dark: look.isDark) }
    private var ink: UIColor { look.isDark ? .white : UIColor(rgb: 0x09090B) }
    /// Small words need to stand out more on a picture.
    private var quiet: UIColor { look.background.picture == nil && finish != .holo ? UIColor(rgb: look.isDark ? 0xA1A1AA : 0x52525B) : ink.withAlphaComponent(0.85) }
    private var paper: UIColor { UIColor(rgb: look.isDark ? 0x09090B : 0xFAFAFA) }

    func image() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: ShareCard.size, format: format).image { _ in draw() }
    }

    private func draw() {
        drawBackground()
        write("KUDARI", Theme.speedFont(size: 60), accent, at: CGPoint(x: 72, y: 60))
        if look.showsDate { write(TripText.date(trip), Theme.cardFont(size: 34), quiet, at: CGPoint(x: 72, y: 136)) }
        if let car = car { drawCar(car, in: CGRect(x: 640, y: 40, width: 380, height: 200)) }
        let stats = TripText.stats(trip)
        switch look.layout {
        case .route:
            drawRoute(in: CGRect(x: 110, y: 260, width: 860, height: 700))
            columns([stats[0], stats[1], stats[3]], top: 1090)
        case .stats:
            drawRoute(in: CGRect(x: 110, y: 260, width: 860, height: 420))
            for (i, stat) in stats.prefix(6).enumerated() {
                block(stat, at: CGPoint(x: i % 2 == 0 ? 72 : 580, y: 760 + CGFloat(i / 2) * 185), valueSize: 84)
            }
        case .rally:
            // Like a stage time board: the time first, the rest as rows.
            write("TIME", Theme.cardFont(size: 36), quiet, at: CGPoint(x: 72, y: 250))
            write(stats[1].value, Theme.speedFont(size: 230), ink, at: CGPoint(x: 66, y: 270))
            drawRoute(in: CGRect(x: 110, y: 590, width: 860, height: 270))
            for (i, stat) in [stats[0], stats[3], stats[2], stats[4]].enumerated() {
                let y = 930 + CGFloat(i) * 92
                ink.withAlphaComponent(0.25).setFill()
                UIRectFill(CGRect(x: 72, y: y, width: 936, height: 2))
                write(stat.name.uppercased(), Theme.cardFont(size: 34), quiet, at: CGPoint(x: 72, y: y + 24))
                let font = Theme.speedFont(size: 62)
                write(stat.value, font, ink, at: CGPoint(x: 1008 - width(stat.value, font), y: y + 8))
            }
        case .minimal:
            block(stats[0], at: CGPoint(x: 72, y: 480), valueSize: 220)
            columns([stats[1], stats[2], stats[3]], top: 1090)
        }
        if finish != .plain { drawFinish() }
    }

    private static let rainbow: [UIColor] = [0xFF3D81, 0xFFB03A, 0xE9FF4D, 0x3DFFA2, 0x3DC8FF, 0x8A5CFF, 0xFF3D81].map { UIColor(rgb: $0) }

    /// A shiny frame, and light (foil) or a rainbow (holofoil) over the whole card.
    private func drawFinish() {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let all = CGRect(origin: .zero, size: ShareCard.size), w = all.width, h = all.height
        func sweep(_ colors: [UIColor], from: CGPoint, to: CGPoint) {
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map { $0.cgColor } as CFArray, locations: nil) else { return }
            context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        // Light can't be added to a white card, so there the finish is a tint instead.
        let none: UIColor = look.isDark ? .black : .white, lit: UIColor = look.isDark ? .white : .black
        context.saveGState()
        context.setBlendMode(look.isDark ? .screen : .multiply)
        if finish == .holo {
            let tints = ShareCard.rainbow.map { none.mixed(with: $0, look.isDark ? 0.18 : 0.24) }
            // The rainbow runs across the card two and a half times.
            sweep(tints + tints.dropFirst() + tints.dropFirst(), from: .zero, to: CGPoint(x: w * 2.25, y: h * 1.65))
        }
        let reach = CGPoint(x: w * 0.95, y: h * 0.45), corner = CGPoint(x: w * 0.45 - reach.x / 2, y: h * 0.3 - reach.y / 2)
        sweep(CardShine.stops.map { none.mixed(with: lit, CGFloat(CardShine.light($0) * CardShine.sheen(finish))) },
              from: corner, to: CGPoint(x: corner.x + reach.x, y: corner.y + reach.y))
        context.restoreGState()
        // White flecks don't show on a white card.
        if look.isDark {
            for fleck in CardShine.flecks {
                let x = CGFloat(fleck.x) * w, y = CGFloat(fleck.y) * h
                let across = ((x - corner.x) * reach.x + (y - corner.y) * reach.y) / (reach.x * reach.x + reach.y * reach.y)
                let alpha = CardShine.light(Double(across)) * fleck.sparkle * (0.4 + fleck.size * 0.55)
                guard alpha > 0.02 else { continue }
                let r = w / 300 * CGFloat(0.3 + fleck.size * 0.5)
                UIColor(white: 1, alpha: CGFloat(alpha)).setFill()
                context.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
            }
        }
        context.addRect(all)
        context.addRect(all.insetBy(dx: 14, dy: 14))
        context.clip(using: .evenOdd)
        let shine = accent.mixed(with: .white, 0.65), shade = accent.mixed(with: .black, 0.35)
        sweep(finish == .holo ? ShareCard.rainbow : [accent, shine, shade, accent, shine, accent, shade], from: .zero, to: CGPoint(x: w, y: h))
    }

    private func columns(_ stats: [(name: String, value: String)], top: CGFloat) {
        for (i, stat) in stats.enumerated() { block(stat, at: CGPoint(x: 72 + CGFloat(i) * 330, y: top), valueSize: 84) }
    }

    private func block(_ stat: (name: String, value: String), at: CGPoint, valueSize: CGFloat) {
        write(stat.name, Theme.cardFont(size: 32), quiet, at: at)
        write(stat.value, Theme.speedFont(size: valueSize), ink, at: CGPoint(x: at.x, y: at.y + 34))
    }

    private func write(_ text: String, _ font: UIFont, _ color: UIColor, at point: CGPoint) {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]).draw(at: point)
    }

    private func width(_ text: String, _ font: UIFont) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width
    }

    private func drawBackground() {
        let all = CGRect(origin: .zero, size: ShareCard.size)
        paper.setFill()
        UIRectFill(all)
        if let picture = look.background.picture {
            let scale = max(all.width / picture.size.width, all.height / picture.size.height)
            let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
            picture.draw(in: CGRect(x: (all.width - size.width) / 2, y: (all.height - size.height) / 2, width: size.width, height: size.height))
            // Toned down, so the words stay readable on top of it.
            paper.withAlphaComponent(0.68).setFill()
            UIRectFillUsingBlendMode(all, .normal)
        } else if look.background == .checkered {
            // A flag along both sides that fades toward the middle, where the numbers are.
            let square: CGFloat = 54
            for row in 0..<Int(all.height / square) {
                for column in 0..<Int(all.width / square) where (row + column) % 2 == 0 {
                    let x = CGFloat(column) * square
                    let fromMiddle = abs(x + square / 2 - all.midX) / all.midX
                    ink.withAlphaComponent(0.16 * fromMiddle * fromMiddle).setFill()
                    UIRectFillUsingBlendMode(CGRect(x: x, y: CGFloat(row) * square, width: square, height: square), .normal)
                }
            }
        }
    }

    private func drawCar(_ car: UIImage, in box: CGRect) {
        let scale = min(box.width / car.size.width, box.height / car.size.height)
        let size = CGSize(width: car.size.width * scale, height: car.size.height * scale)
        car.draw(in: CGRect(x: box.maxX - size.width, y: box.midY - size.height / 2, width: size.width, height: size.height))
    }

    private func drawRoute(in box: CGRect) {
        let points = trip.routePoints
        guard points.count >= 2, let lowLat = points.map({ $0.lat }).min(), let highLat = points.map({ $0.lat }).max(),
              let lowLng = points.map({ $0.lng }).min(), let highLng = points.map({ $0.lng }).max() else { return }
        // A degree of longitude is narrower than one of latitude.
        let narrow = cos((lowLat + highLat) / 2 * .pi / 180)
        let width = max(1e-6, (highLng - lowLng) * narrow), height = max(1e-6, highLat - lowLat)
        let scale = min(Double(box.width) / width, Double(box.height) / height)
        func place(_ p: RoutePoint) -> CGPoint {
            CGPoint(x: box.midX + CGFloat(((p.lng - lowLng) * narrow - width / 2) * scale),
                    y: box.midY - CGFloat((p.lat - lowLat - height / 2) * scale))
        }
        let path = UIBezierPath()
        path.move(to: place(points[0]))
        points.dropFirst().forEach { path.addLine(to: place($0)) }
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = 24
        paper.withAlphaComponent(0.7).setStroke()
        path.stroke()
        path.lineWidth = 14
        accent.setStroke()
        path.stroke()
        for (p, color) in [(points[0], paper), (points[points.count - 1], accent)] {
            let at = place(p)
            let dot = UIBezierPath(ovalIn: CGRect(x: at.x - 16, y: at.y - 16, width: 32, height: 32))
            color.setFill()
            dot.fill()
            ink.setStroke()
            dot.lineWidth = 6
            dot.stroke()
        }
    }
}

/// Shows the picture and lets the driver change it before sharing.
final class ShareCardViewController: UIViewController {
    private let trip: Trip
    private let car: UIImage?
    private var look = Preferences.shareLook
    private let preview = UIImageView()
    private let layouts = UISegmentedControl(items: ShareLook.Layout.allCases.map { $0.label })
    private let backgrounds = UISegmentedControl(items: ShareLook.Background.allCases.map { $0.label })
    private let themes = UISegmentedControl(items: ["Dark", "Light"])
    private let dateSwitch = UISwitch()
    private let carSwitch = UISwitch()
    /// The finishes the car that was driven has unlocked.
    private let unlocked: [CardFinish]
    private lazy var finishes = UISegmentedControl(items: unlocked.map { $0.label })
    private var swatches: [UIButton] = []

    /// The level of the car that was driven decides how shiny the picture can be.
    init(_ trip: Trip, level: Int? = nil) {
        self.trip = trip
        let store = GarageStore.shared
        let driven = store.cars.first { $0.id == trip.vehicleId }
        car = driven.flatMap { store.picture(of: $0) }
        let reached = level ?? driven.map { store.progress(of: $0).level } ?? 1
        unlocked = CardFinish.allCases.filter { $0.fromLevel <= reached }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Share a picture"
        view.backgroundColor = .systemGroupedBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))

        preview.contentMode = .scaleAspectFit
        preview.layer.cornerRadius = Theme.corner
        preview.clipsToBounds = true
        preview.isAccessibilityElement = true
        preview.accessibilityLabel = "The picture to share"
        layouts.selectedSegmentIndex = ShareLook.Layout.allCases.firstIndex(of: look.layout) ?? 0
        backgrounds.selectedSegmentIndex = ShareLook.Background.allCases.firstIndex(of: look.background) ?? 0
        themes.selectedSegmentIndex = look.isDark ? 0 : 1
        finishes.selectedSegmentIndex = unlocked.firstIndex(of: finish) ?? 0
        finishes.accessibilityLabel = "Finish"
        for picker in [layouts, backgrounds, themes, finishes] { picker.addTarget(self, action: #selector(changed), for: .valueChanged) }
        dateSwitch.isOn = look.showsDate
        carSwitch.isOn = look.showsCar
        for item in [dateSwitch, carSwitch] {
            item.onTintColor = Theme.accent
            item.addTarget(self, action: #selector(changed), for: .valueChanged)
        }
        swatches = ShareLook.Tint.allCases.map { tint in
            let button = UIButton(type: .custom)
            button.size(36, 36)
            button.layer.cornerRadius = 18
            button.tintColor = .white
            button.accessibilityLabel = tint.rawValue.capitalized
            button.addTarget(self, action: #selector(pickedTint), for: .touchUpInside)
            return button
        }
        let colors = UIStackView(.horizontal, spacing: 0, swatches)
        colors.distribution = .equalSpacing

        var rows: [UIView] = [layouts, backgrounds, themes, colors, row("Date", dateSwitch)]
        if unlocked.count > 1 { rows.insert(finishes, at: 3) }
        if car != nil { rows.append(row("Your car", carSwitch)) }
        let options = UIStackView(.vertical, spacing: 14, rows)
        let shareButton = ActionButton("Share", icon: "square.and.arrow.up") { [weak self] in
            guard let self = self else { return }
            Preferences.shareLook = self.look
            self.share([self.card.image()])
        }
        for part in [preview, options, shareButton] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let safe = view.safeAreaLayoutGuide
        preview.setContentHuggingPriority(.defaultLow, for: .vertical)
        preview.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            preview.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            preview.widthAnchor.constraint(equalTo: preview.heightAnchor, multiplier: ShareCard.size.width / ShareCard.size.height),
            options.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 14),
            options.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            options.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            shareButton.topAnchor.constraint(equalTo: options.bottomAnchor, constant: 14),
            shareButton.leadingAnchor.constraint(equalTo: options.leadingAnchor),
            shareButton.trailingAnchor.constraint(equalTo: options.trailingAnchor),
            shareButton.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12)
        ])
        redraw()
    }

    private func row(_ title: String, _ control: UISwitch) -> UIView {
        let label = UILabel.make(Theme.bodyFont(size: 17))
        label.text = title
        control.accessibilityLabel = title
        return UIStackView(.horizontal, spacing: 8, alignment: .center, [label, control])
    }

    /// The picked finish, or the best one when none is picked or the picked one isn't unlocked.
    private var finish: CardFinish { look.finish.flatMap { unlocked.contains($0) ? $0 : nil } ?? unlocked.last ?? .plain }
    private var card: ShareCard { ShareCard(trip: trip, look: look, car: look.showsCar ? car : nil, finish: finish) }

    private func redraw() {
        preview.image = card.image()
        for (tint, button) in zip(ShareLook.Tint.allCases, swatches) {
            button.backgroundColor = tint.color(dark: false)
            button.setImage(tint == look.tint ? UIImage(systemName: "checkmark") : nil, for: .normal)
            button.accessibilityTraits = tint == look.tint ? [.button, .selected] : .button
        }
    }

    @objc private func changed() {
        look.layout = ShareLook.Layout.allCases[layouts.selectedSegmentIndex]
        look.background = ShareLook.Background.allCases[backgrounds.selectedSegmentIndex]
        look.isDark = themes.selectedSegmentIndex == 0
        let picked = unlocked[finishes.selectedSegmentIndex]
        // The best one stays unpicked, so the next unlocked finish shows by itself.
        if unlocked.count > 1, picked != finish { look.finish = picked == unlocked.last ? nil : picked }
        look.showsDate = dateSwitch.isOn
        look.showsCar = carSwitch.isOn
        redraw()
    }

    @objc private func pickedTint(_ button: UIButton) {
        guard let i = swatches.firstIndex(of: button) else { return }
        look.tint = ShareLook.Tint.allCases[i]
        redraw()
    }

    @objc private func cancel() { dismiss(animated: true) }
}
