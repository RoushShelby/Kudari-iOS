import KudariCore
import UIKit

/// Speed over the drive against the limit. Parts over a known limit are marked. Drag across it to
/// read any moment.
final class SpeedGraphView: UIView {
    static let speedColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: 0x3B82F6) : UIColor(rgb: 0x2563EB) }
    static let overColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: 0xEF4444) : UIColor(rgb: 0xDC2626) }
    private static let maxPoints = 600

    /// Called with the sample under the finger.
    var onScrub: ((Double) -> Void)?
    /// Position of the cursor, 0 to 1 of the drive's time.
    var cursor: Double? { didSet { setNeedsDisplay() } }

    private let samples: [SpeedSample]
    private let lastSecond: Double
    private let topSpeed: Double
    private let stepSpeed: Double

    init(_ all: [SpeedSample]) {
        // More points than this can't be told apart on the screen.
        samples = Trip.thin(all, max: SpeedGraphView.maxPoints)
        lastSecond = Double(max(1, all.last?.t ?? 1))
        let highest = samples.map { max($0.speed, $0.limitKnown ? $0.limit : 0) }.max() ?? 0
        let unit = Preferences.metric ? 1.609344 : 1
        // About four round grid lines.
        let step = [10.0, 20, 25, 50, 100].first { highest * unit / $0 <= 4.5 } ?? 100
        stepSpeed = step / unit
        topSpeed = max(1, (highest * unit / step).rounded(.up)) * step / unit
        super.init(frame: .zero)
        backgroundColor = .clear
        contentMode = .redraw
        heightAnchor.constraint(equalToConstant: 190).isActive = true
        isAccessibilityElement = true
        accessibilityLabel = "Speed graph. Top speed \(UnitFormatter.speed(mph: samples.map { $0.speed }.max() ?? 0, metric: Preferences.metric))."
        let drag = UIPanGestureRecognizer(target: self, action: #selector(scrub))
        drag.delegate = self
        addGestureRecognizer(drag)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(scrub)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var plot: CGRect { CGRect(x: 30, y: 8, width: bounds.width - 34, height: bounds.height - 30) }
    private func x(_ second: Double) -> CGFloat { plot.minX + CGFloat(second / lastSecond) * plot.width }
    private func y(_ mph: Double) -> CGFloat { plot.maxY - CGFloat(mph / topSpeed) * plot.height }

    @objc private func scrub(_ gesture: UIGestureRecognizer) {
        let position = Double((gesture.location(in: self).x - plot.minX) / plot.width)
        onScrub?(min(1, max(0, position)))
    }

    override func draw(_ rect: CGRect) {
        drawGrid()
        guard samples.count >= 2 else { return }

        // The limit: a quiet line that breaks where only an estimate is known.
        let limit = UIBezierPath()
        var previous: SpeedSample?
        for s in samples {
            defer { previous = s }
            guard s.limitKnown, s.limit > 0 else { continue }
            let point = CGPoint(x: x(Double(s.t)), y: y(s.limit))
            if let last = previous, last.limitKnown, last.limit > 0 {
                limit.addLine(to: CGPoint(x: point.x, y: y(last.limit)))
                limit.addLine(to: point)
            } else {
                limit.move(to: point)
            }
        }
        limit.lineWidth = 1.5
        limit.setLineDash([5, 3], count: 2, phase: 0)
        UIColor.secondaryLabel.setStroke()
        limit.stroke()

        let speed = UIBezierPath(), over = UIBezierPath()
        for (i, s) in samples.enumerated() {
            let point = CGPoint(x: x(Double(s.t)), y: y(s.speed))
            if i == 0 { speed.move(to: point) } else { speed.addLine(to: point) }
            if i > 0, s.isSpeeding {
                let last = samples[i - 1]
                // Starts where the speed crosses the limit, not at the slower point before it.
                let share = last.speed < s.limit ? (s.limit - last.speed) / (s.speed - last.speed) : 0
                over.move(to: CGPoint(x: x(Double(last.t) + share * Double(s.t - last.t)), y: y(last.speed + share * (s.speed - last.speed))))
                over.addLine(to: point)
            }
        }
        for (path, color, width) in [(speed, SpeedGraphView.speedColor, 2), (over, SpeedGraphView.overColor, 4)] as [(UIBezierPath, UIColor, CGFloat)] {
            path.lineWidth = width
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            color.setStroke()
            path.stroke()
        }
        drawCursor()
    }

    private func drawGrid() {
        let style: [NSAttributedString.Key: Any] = [.font: Theme.cardFont(size: 11), .foregroundColor: UIColor.secondaryLabel]
        UIColor.separator.setStroke()
        for mph in stride(from: 0, through: topSpeed + 0.01, by: stepSpeed) {
            let line = UIBezierPath()
            line.move(to: CGPoint(x: plot.minX, y: y(mph)))
            line.addLine(to: CGPoint(x: plot.maxX, y: y(mph)))
            line.lineWidth = 0.5
            line.stroke()
            let text = NSAttributedString(string: "\(Preferences.unit.display(mph: mph))", attributes: style)
            text.draw(at: CGPoint(x: plot.minX - 6 - text.size().width, y: y(mph) - text.size().height / 2))
        }
        for (part, align) in [(0.0, 0.0), (0.5, 0.5), (1.0, 1.0)] {
            let text = NSAttributedString(string: UnitFormatter.duration(Int(lastSecond * part)), attributes: style)
            text.draw(at: CGPoint(x: x(lastSecond * part) - text.size().width * CGFloat(align), y: plot.maxY + 6))
        }
    }

    private func drawCursor() {
        guard let cursor = cursor else { return }
        let second = cursor * lastSecond
        guard let nearest = samples.min(by: { abs(Double($0.t) - second) < abs(Double($1.t) - second) }) else { return }
        let point = CGPoint(x: x(Double(nearest.t)), y: y(nearest.speed))
        let line = UIBezierPath()
        line.move(to: CGPoint(x: point.x, y: plot.minY))
        line.addLine(to: CGPoint(x: point.x, y: plot.maxY))
        line.lineWidth = 1
        UIColor.label.setStroke()
        line.stroke()
        let dot = UIBezierPath(ovalIn: CGRect(x: point.x - 5, y: point.y - 5, width: 10, height: 10))
        (nearest.isSpeeding ? SpeedGraphView.overColor : SpeedGraphView.speedColor).setFill()
        dot.fill()
        UIColor.systemBackground.setStroke()
        dot.lineWidth = 2
        dot.stroke()
    }
}

extension SpeedGraphView: UIGestureRecognizerDelegate {
    /// Sideways drags read the graph; up and down ones scroll the page.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let drag = gesture as? UIPanGestureRecognizer else { return true }
        let v = drag.velocity(in: self)
        return abs(v.x) > abs(v.y)
    }
}
