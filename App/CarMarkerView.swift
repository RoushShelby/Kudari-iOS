import UIKit

/// The driver's position: an orange arrow in a white ring that points the way the car is going.
final class CarMarkerView: UIView {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "Your position"

        let disc = CAShapeLayer()
        disc.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4)).cgPath
        disc.fillColor = UIColor.white.cgColor
        disc.shadowPath = disc.path
        disc.shadowOpacity = 0.3
        disc.shadowRadius = 4
        disc.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(disc)

        let path = UIBezierPath()
        path.move(to: CGPoint(x: 22, y: 10))
        path.addLine(to: CGPoint(x: 31, y: 31))
        path.addLine(to: CGPoint(x: 22, y: 26.5))
        path.addLine(to: CGPoint(x: 13, y: 31))
        path.close()
        let arrow = CAShapeLayer()
        arrow.path = path.cgPath
        arrow.fillColor = Theme.accent.cgColor
        layer.addSublayer(arrow)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
