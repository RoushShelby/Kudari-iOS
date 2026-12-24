import KudariCore
import UIKit

/// A car as a trading card: its picture, level, rarity and the numbers its owner chose to show.
final class FriendCardView: UIView {
    private let scene = UIImageView()
    private let car = UIImageView()
    private let shine = CardShineView()
    private let name = UILabel.make(Theme.speedFont(size: 26), .white)
    private let stars = UILabel.make(.systemFont(ofSize: 13))
    private let owner = UILabel.make(Theme.cardFont(size: 13), UIColor(rgb: 0xA1A1AA))
    private let level = UILabel.make(Theme.speedFont(size: 26), .white)
    private let rank = UILabel.make(Theme.cardFont(size: 14))
    private let stats = UIStackView(.horizontal, spacing: 8, [])
    private let isSmall: Bool

    /// A small card, for the binder, leaves the numbers out.
    init(small: Bool = false) {
        isSmall = small
        super.init(frame: .zero)
        backgroundColor = UIColor(rgb: 0x18181B)
        layer.cornerRadius = small ? 14 : 22
        layer.borderWidth = small ? 2 : 3
        clipsToBounds = true
        if small {
            name.font = Theme.speedFont(size: 18)
            level.font = Theme.speedFont(size: 16)
            stars.font = .systemFont(ofSize: 9)
            owner.font = Theme.cardFont(size: 11)
        }
        for label in [name, rank] {
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.6
        }
        [name, owner].forEach { $0.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        stats.distribution = .fillEqually

        let picture = UIView()
        picture.clipsToBounds = true
        picture.layer.cornerRadius = small ? 8 : 12
        scene.contentMode = .scaleAspectFill
        scene.clipsToBounds = true
        car.contentMode = .scaleAspectFit
        for view in [scene, car] {
            picture.addSubview(view)
            view.translatesAutoresizingMaskIntoConstraints = false
        }
        scene.pin(to: picture)
        // The same places as in the Garage: every cut-out is 800 by 500 with its tires at 440.
        let carWidth = CGFloat(GarageScene.carWidth) * 800 / 640
        let belowTires = carWidth * 60 / 800 * 16 / 9
        let carBottom = CGFloat(GarageScene.wheelLine) + belowTires
        NSLayoutConstraint.activate([
            picture.heightAnchor.constraint(equalTo: picture.widthAnchor, multiplier: 9 / 16),
            car.widthAnchor.constraint(equalTo: picture.widthAnchor, multiplier: carWidth),
            car.heightAnchor.constraint(equalTo: car.widthAnchor, multiplier: 500 / 800),
            car.centerXAnchor.constraint(equalTo: picture.centerXAnchor),
            NSLayoutConstraint(
                item: car, attribute: .bottom, relatedBy: .equal, toItem: picture, attribute: .bottom,
                multiplier: carBottom, constant: 0
            )
        ])

        let top = UIStackView(.horizontal, spacing: 6, alignment: .firstBaseline, [name, UIView(), level])
        let below = UIStackView(.horizontal, spacing: 6, alignment: .firstBaseline, small ? [stars] : [rank, UIView(), stars])
        let content = UIStackView(.vertical, spacing: small ? 4 : 8, small ? [top, picture, below, owner] : [top, owner, picture, below, stats])
        if !small { content.setCustomSpacing(2, after: top) }
        addSubview(content)
        let edge: CGFloat = small ? 10 : 18
        content.pin(to: self, insets: UIEdgeInsets(top: edge, left: edge, bottom: edge, right: edge))
        addSubview(shine)
        shine.pin(to: self)
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// `photo` and `art` stand in for pictures that aren't in the binder, on the driver's own card.
    func show(_ card: FriendCard, photo: UIImage? = nil, art: UIImage? = nil) {
        let color = UIColor(rgb: card.accentRgb ?? card.rarity.rgb)
        layer.borderColor = color.cgColor
        name.text = card.carName
        level.text = "Lv \(card.level)"
        rank.text = "\(card.rank.label), \(card.rarity.label)"
        rank.textColor = color
        stars.text = String(repeating: "★", count: card.rarity.stars) + String(repeating: "☆", count: 5 - card.rarity.stars)
        stars.textColor = color
        owner.text = card.driver.isEmpty ? " " : "Driven by \(card.driver)"

        let binder = FriendBinder.shared
        scene.image = photo ?? binder.picture(card.scene, of: card) ?? UIImage(named: "scene-\(card.room.rawValue).jpg")
        car.image = photo != nil ? nil : art ?? card.preset.flatMap { UIImage(named: "\($0.key).png") } ?? binder.cutOut(of: card)
        shine.finish = card.finish

        stats.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in card.stats {
            let value = UILabel.make(Theme.speedFont(size: 22), .white)
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.6
            value.text = item.stat == .drives ? "\(item.value)" : UnitFormatter.distance(Double(item.value), metric: Preferences.metric)
            let label = UILabel.make(Theme.cardFont(size: 12), UIColor(rgb: 0xA1A1AA))
            label.text = item.stat.label
            stats.addArrangedSubview(UIStackView(.vertical, spacing: 0, [value, label]))
        }
        stats.isHidden = card.stats.isEmpty || isSmall
        accessibilityLabel = "\(card.carName), level \(card.level), \(card.rarity.label)" + (card.driver.isEmpty ? "" : ", driven by \(card.driver)")
    }
}

/// The light on foil and holofoil cards. It moves as the phone is tilted.
private final class CardShineView: UIView {
    private let light = CAGradientLayer()
    private let sheet = UIView()

    var finish = CardFinish.plain {
        didSet {
            isHidden = finish == .plain
            let colors: [UIColor]
            if finish == .holo {
                colors = [0xFB7185, 0xFBBF24, 0x4ADE80, 0x38BDF8, 0xC084FC].map { UIColor(rgb: $0).withAlphaComponent(0.2) }
            } else {
                colors = [UIColor.white.withAlphaComponent(0), UIColor.white.withAlphaComponent(0.22), UIColor.white.withAlphaComponent(0)]
            }
            light.colors = colors.map { $0.cgColor }
        }
    }

    init() {
        super.init(frame: .zero)
        isHidden = true
        isUserInteractionEnabled = false
        clipsToBounds = true
        light.startPoint = CGPoint(x: 0.2, y: 0)
        light.endPoint = CGPoint(x: 0.8, y: 1)
        sheet.layer.addSublayer(light)
        addSubview(sheet)
        // iOS leaves these still when Reduce Motion is on.
        let tilt = UIMotionEffectGroup()
        tilt.motionEffects = [CardShineView.effect("center.x", .tiltAlongHorizontalAxis), CardShineView.effect("center.y", .tiltAlongVerticalAxis)]
        sheet.addMotionEffect(tilt)
    }

    private static func effect(_ path: String, _ type: UIInterpolatingMotionEffect.EffectType) -> UIMotionEffect {
        let effect = UIInterpolatingMotionEffect(keyPath: path, type: type)
        effect.minimumRelativeValue = -90
        effect.maximumRelativeValue = 90
        return effect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Bigger than the card, so its edges never show when it moves.
        sheet.frame = bounds.insetBy(dx: -100, dy: -100)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        light.frame = sheet.bounds
        CATransaction.commit()
    }
}
