import KudariCore
import UIKit

/// A car standing in its scene, or the photo of the real one.
final class GarageSceneView: UIView {
    private let scene = UIImageView()
    private let car = UIImageView()

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        layer.cornerRadius = Theme.corner
        backgroundColor = UIColor(rgb: 0x18181B)
        scene.contentMode = .scaleAspectFill
        scene.clipsToBounds = true
        [scene, car].forEach(addSubview)
        heightAnchor.constraint(equalTo: widthAnchor, multiplier: 9 / 16).isActive = true
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ new: GarageCar?) {
        accessibilityLabel = new?.name ?? "Empty garage"
        let picture = new.flatMap(GarageStore.shared.picture)
        let isCutOut = new?.preset != nil
        let room = new?.scene ?? .garage
        scene.image = new == nil || isCutOut ? UIImage(named: "scene-\(room.rawValue).jpg") : picture
        car.image = isCutOut ? picture : nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scene.frame = bounds
        // Every cut-out picture is 800 by 500, with a car 640 wide in the middle on tires at 440.
        let width = bounds.width * CGFloat(GarageScene.carWidth) * 800 / 640
        let height = width * 500 / 800
        car.frame = CGRect(
            x: bounds.width * CGFloat(GarageScene.carMiddle) - width / 2,
            y: bounds.height * CGFloat(GarageScene.wheelLine) - height * 440 / 500, width: width, height: height
        )
    }
}
