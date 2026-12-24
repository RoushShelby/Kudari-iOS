import KudariCore
import UIKit

/// The limit sign, drawn like a US speed limit sign. An estimate says so and is paler.
final class LimitSignView: UIView {
    private let caption = UILabel.make(Theme.cardFont(size: 9), .black)
    private let number = UILabel.make(Theme.speedFont(size: 28), .black)

    init() {
        super.init(frame: .zero)
        backgroundColor = .white
        layer.cornerRadius = 8
        layer.borderWidth = 2
        layer.borderColor = UIColor.black.cgColor
        let stack = UIStackView(.vertical, spacing: -5, alignment: .center, [caption, number])
        addSubview(stack)
        stack.pin(to: self, insets: UIEdgeInsets(top: 5, left: 4, bottom: 0, right: 4))
        size(46, 54)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Changes a limit that is wrong"
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// For the preview of the glass.
    func showSample() {
        isHidden = false
        caption.text = "LIMIT"
        number.text = "50"
    }

    func show(_ reading: SpeedLimitReading?, speeding: Bool) {
        guard let active = reading?.active else {
            isHidden = true
            return
        }
        isHidden = false
        let text = String(Preferences.unit.display(mph: active.mph))
        number.show(text)
        caption.show(active.known ? "LIMIT" : "EST.")
        number.textColor = speeding ? Theme.danger : .black
        layer.borderColor = (speeding ? Theme.danger : .black).cgColor
        alpha = active.known ? 1 : 0.65
        accessibilityLabel = (active.known ? "Speed limit " : "Estimated speed limit ") + text
    }
}

/// Where the car is being pushed: right in a left turn, forward when braking, like a ball on the
/// dashboard. The rings are half a g and one g.
final class GMeterView: UIView {
    private var reading = CGPoint.zero
    private let label = UILabel.make(Theme.cardFont(size: 11), .secondaryLabel)

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        contentMode = .redraw
        size(58, 70)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
            label.centerXAnchor.constraint(equalTo: centerXAnchor)
        ])
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(lateral: Double, longitudinal: Double) {
        let total = (lateral * lateral + longitudinal * longitudinal).squareRoot()
        label.show(UnitFormatter.g(total))
        accessibilityLabel = "G-force \(UnitFormatter.g(total))"
        let new = CGPoint(x: -lateral, y: longitudinal)
        if abs(new.x - reading.x) + abs(new.y - reading.y) > 0.01 {
            reading = new
            setNeedsDisplay()
        }
    }

    override func draw(_ rect: CGRect) {
        let radius: CGFloat = 26
        let center = CGPoint(x: bounds.midX, y: radius + 1)
        UIColor.tertiaryLabel.setStroke()
        for r in [radius, radius / 2] {
            UIBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)).stroke()
        }
        let length = hypot(reading.x, reading.y)
        let scale = length > 1 ? radius / length : radius
        let dot = CGPoint(x: center.x + reading.x * scale, y: center.y + reading.y * scale)
        Theme.accent.setFill()
        UIBezierPath(ovalIn: CGRect(x: dot.x - 5, y: dot.y - 5, width: 10, height: 10)).fill()
    }
}

/// A pace note sign: colored board, arrow, and the grade underneath.
final class PaceSignView: UIView {
    private var note: PaceNote?

    init(side: CGFloat) {
        super.init(frame: .zero)
        backgroundColor = .clear
        size(side, side)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ new: PaceNote) {
        guard new != note else { return }
        note = new
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let note = note else { return }
        let ink = UIColor(rgb: note.grade.color)
        UIColor(rgb: 0x18181B).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: 18).fill()
        ink.setStroke()
        ink.setFill()

        let sign = PaceSign(note)
        // The arrow gets the upper part of the board, the grade the lower.
        let box = CGRect(x: bounds.width * 0.16, y: 2, width: bounds.width * 0.68, height: bounds.width * 0.68)
        func point(_ p: PaceSign.Point) -> CGPoint { CGPoint(x: box.minX + CGFloat(p.x) * box.width, y: box.minY + CGFloat(p.y) * box.height) }
        for line in sign.lines + [sign.head] where !line.isEmpty {
            let path = UIBezierPath()
            path.move(to: point(line[0]))
            line.dropFirst().forEach { path.addLine(to: point($0)) }
            path.lineWidth = bounds.width * 0.07
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
        if let ring = sign.ring {
            let c = point(ring.center), r = CGFloat(ring.radius) * box.width
            let path = UIBezierPath(ovalIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
            path.lineWidth = bounds.width * 0.05
            path.stroke()
        }
        if sign.lines.isEmpty { drawFlag(in: box, ink) }

        let text = NSAttributedString(string: note.grade.label, attributes: [
            .font: Theme.speedFont(size: bounds.width * 0.3), .foregroundColor: ink
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.maxY - size.height + 1))
    }

    /// Start and finish are a checkered flag.
    private func drawFlag(in box: CGRect, _ ink: UIColor) {
        let cell = box.width / 7
        for row in 0..<4 {
            for column in 0..<6 where (row + column) % 2 == 0 {
                UIBezierPath(rect: CGRect(x: box.minX + cell * (CGFloat(column) + 0.5), y: box.minY + cell * (CGFloat(row) + 1.5), width: cell, height: cell)).fill()
            }
        }
    }
}

/// The next turn: sign, distance, what to do and onto which road.
final class GuidanceView: UIView {
    private let sign = PaceSignView(side: 66)
    private let distance = UILabel.make(Theme.speedFont(size: 30))
    private let instruction = UILabel.make(Theme.bodyFont(size: 17, .semibold), .label, lines: 2)
    private let then = UILabel.make(Theme.bodyFont(size: 13), .secondaryLabel)

    init() {
        super.init(frame: .zero)
        let text = UIStackView(.vertical, spacing: 0, [distance, instruction, then])
        let row = UIStackView(.horizontal, spacing: 14, alignment: .center, [sign, text])
        let panel = PanelView(row, insets: UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 14))
        addSubview(panel)
        panel.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rally stages read as pace notes, other routes as plain directions.
    func show(_ g: Guidance, rally: Bool) {
        sign.show(g.note)
        if g.offRoute {
            distance.show("Off route")
            instruction.show("Finding a new way…")
            then.isHidden = true
            return
        }
        distance.show(PaceNoteGrader.distance(g.distanceToTurnMeters, metric: Preferences.metric))
        var text = rally ? g.note.callout : g.note.instruction
        if let road = g.roadName ?? g.destinations, !rally, ![.start, .finish].contains(g.note.grade) {
            text += (g.roadName != nil ? " onto " : " toward ") + road
        }
        instruction.show(text)
        let next = g.into.map { rally ? "into \($0.callout)" : "then \($0.shortInstruction.lowercased())" }
        then.show(next)
        then.isHidden = next == nil
    }
}

/// A short message that shows for a few seconds.
final class ToastView: UIView {
    private let label = UILabel.make(Theme.bodyFont(size: 15), .white, lines: 0)
    private var hide: DispatchWorkItem?

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor(rgb: 0x18181B)
        layer.cornerRadius = 20
        layer.cornerCurve = .continuous
        label.textAlignment = .center
        addSubview(label)
        label.pin(to: self, insets: UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16))
        alpha = 0
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ text: String) {
        label.text = text
        UIAccessibility.post(notification: .announcement, argument: text)
        hide?.cancel()
        if alpha == 0, !UIAccessibility.isReduceMotionEnabled { transform = CGAffineTransform(scaleX: 0.85, y: 0.85) }
        Motion.spring {
            self.alpha = 1
            self.transform = .identity
        }
        let work = DispatchWorkItem { [weak self] in UIView.animate(withDuration: 0.3) { self?.alpha = 0 } }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }
}
