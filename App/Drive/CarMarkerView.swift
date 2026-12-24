import KudariCore
import UIKit

/// The driver's position: the Garage car being driven, or an orange arrow in a white ring.
final class CarMarkerView: UIView {
    private let arrow = CAShapeLayer()
    private let disc = CAShapeLayer()
    private let car = UIImageView()
    private var shown: GarageCar?
    private var isPhoto = false
    private var facesRight = false

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 88, height: 88))
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "Your position"

        disc.fillColor = UIColor.white.cgColor
        disc.shadowOpacity = 0.3
        disc.shadowRadius = 4
        disc.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(disc)
        arrow.frame = bounds
        arrow.fillColor = Theme.accent.cgColor
        layer.addSublayer(arrow)
        addSubview(car)
        show(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Draws a car, or the arrow for nil.
    func show(_ new: GarageCar?) {
        guard new == nil || new != shown else { return }
        shown = new
        let picture = new.flatMap(GarageStore.shared.picture)
        isPhoto = new?.photoFirst ?? true
        car.isHidden = picture == nil
        car.transform = .identity
        facesRight = false
        defer { mirror() }
        let shape = UIBezierPath()
        if let picture = picture {
            // The arrow becomes a small tip on a circle around the car, pointing the way it goes.
            shape.move(to: CGPoint(x: 44, y: 0))
            shape.addLine(to: CGPoint(x: 53, y: 12))
            shape.addLine(to: CGPoint(x: 35, y: 12))
            disc.isHidden = !isPhoto
            disc.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 18, dy: 18)).cgPath
            // The photo fills a round frame. The cut-out stands with its middle on the position.
            car.frame = isPhoto ? bounds.insetBy(dx: 20, dy: 20) : CGRect(x: 4, y: 15, width: 80, height: 50)
            car.contentMode = isPhoto ? .scaleAspectFill : .scaleAspectFit
            car.clipsToBounds = isPhoto
            car.layer.cornerRadius = isPhoto ? car.frame.height / 2 : 0
            car.image = isPhoto ? picture.thumbnail(CGSize(width: 128, height: 72)) : picture.thumbnail(car.frame.size)
        } else {
            shape.move(to: CGPoint(x: 44, y: 32))
            shape.addLine(to: CGPoint(x: 53, y: 53))
            shape.addLine(to: CGPoint(x: 44, y: 48.5))
            shape.addLine(to: CGPoint(x: 35, y: 53))
            disc.isHidden = false
            disc.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 26, dy: 26)).cgPath
            car.image = nil
        }
        shape.close()
        disc.shadowPath = disc.path
        arrow.path = shape.cgPath
    }

    /// Points the way the car goes, in degrees clockwise from the top of the screen.
    func turn(to heading: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arrow.transform = CATransform3DMakeRotation(CGFloat(heading * .pi / 180), 0, 0, 1)
        CATransaction.commit()
        guard !car.isHidden, !isPhoto else { return }
        let right = GarageCar.facesRight(screenHeading: heading, before: facesRight)
        guard right != facesRight else { return }
        facesRight = right
        mirror()
    }

    /// Turns the picture around when it doesn't face the way the car goes.
    private func mirror() {
        let artFacesRight = shown.map { $0.preset == nil && $0.artFacesRight } ?? false
        car.transform = !isPhoto && facesRight != artFacesRight ? CGAffineTransform(scaleX: -1, y: 1) : .identity
    }
}
