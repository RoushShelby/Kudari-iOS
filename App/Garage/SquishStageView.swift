import KudariCore
import UIKit

/// Shows how a photo becomes a chibi car: a glowing line runs around the car, the photo shatters, the
/// car is squished, its wheels pop, and it drops into the Garage.
final class SquishStageView: UIView {
    private let garage = GarageSceneView()
    private let photo = UIView()
    /// The flying pieces have a layer of their own. They tumble in 3D and would cut through the car otherwise.
    private let shards = CALayer()
    private let actor = CALayer()
    private let line = CAShapeLayer()
    private var steps: [DispatchWorkItem] = []
    private(set) var isPlaying = false

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        layer.cornerRadius = Theme.corner
        layer.cornerCurve = .continuous
        backgroundColor = UIColor(rgb: 0x18181B)
        [garage, photo].forEach(addSubview)
        garage.pin(to: self)
        photo.layer.contentsGravity = .resize
        actor.addSublayer(line)
        layer.addSublayer(shards)
        layer.addSublayer(actor)
        actor.isHidden = true
        line.fillColor = nil
        line.strokeColor = UIColor.white.cgColor
        line.lineWidth = 2.5
        line.lineJoin = .round
        line.shadowColor = Theme.accent.cgColor
        line.shadowOpacity = 1
        line.shadowRadius = 7
        line.shadowOffset = .zero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Only the photo, while the car is being looked for.
    func show(photo picture: UIImage) {
        stop()
        garage.isHidden = true
        photo.isHidden = false
        photo.layer.contents = picture.cgImage
        photo.frame = frame(of: picture, around: CGRect(origin: .zero, size: picture.size), zoom: 0)
    }

    /// Where the photo goes to have a part of it in the middle, without empty edges where that is possible.
    private func frame(of picture: UIImage, around part: CGRect, zoom: CGFloat) -> CGRect {
        let zoom = max(zoom, bounds.width / picture.size.width, bounds.height / picture.size.height)
        func place(_ room: CGFloat, _ whole: CGFloat, _ middle: CGFloat) -> CGFloat { min(0, max(room - whole * zoom, room / 2 - middle * zoom)) }
        return CGRect(
            x: place(bounds.width, picture.size.width, part.midX), y: place(bounds.height, picture.size.height, part.midY),
            width: picture.size.width * zoom, height: picture.size.height * zoom
        )
    }

    /// The finished car in its scene.
    func show(_ car: GarageCar, art: UIImage) {
        stop()
        photo.isHidden = true
        garage.isHidden = false
        garage.show(car, picture: art)
    }

    private func stop() {
        steps.forEach { $0.cancel() }
        steps = []
        isPlaying = false
        actor.isHidden = true
        photo.subviews.forEach { $0.removeFromSuperview() }
        shards.sublayers?.forEach { $0.removeFromSuperlayer() }
    }

    struct Scenes {
        /// The photo, and where the car is in it, in pixels.
        let photo: UIImage
        let carInPhoto: CGRect
        /// The leveled car, its outline and its wheels in shares of its width and height.
        let car: UIImage
        let outline: [CGPoint]
        let wheels: [CarSquish.Wheel]
        let slices: [(from: ClosedRange<Double>, to: ClosedRange<Double>)]
        /// The finished picture, and how wide the car is in it.
        let art: UIImage
    }

    /// Plays everything and ends with the finished car in its scene.
    func play(_ scenes: Scenes, for car: GarageCar) {
        guard bounds.width > 0, !UIAccessibility.isReduceMotionEnabled else {
            show(car, art: scenes.art)
            return
        }
        show(photo: scenes.photo)
        isPlaying = true
        garage.show(car, picture: nil)

        // The photo with the car large in the middle.
        let shape = scenes.car.size
        let first = min(bounds.width * 0.8 / shape.width, bounds.height * 0.72 / shape.height)
        let large = frame(of: scenes.photo, around: scenes.carInPhoto, zoom: shape.width * first / scenes.carInPhoto.width)
        let zoom = large.width / scenes.photo.size.width
        let size = CGSize(width: scenes.carInPhoto.width * zoom, height: scenes.carInPhoto.width * zoom * shape.height / shape.width)
        let start = CGRect(
            origin: CGPoint(x: large.minX + scenes.carInPhoto.minX * zoom, y: large.minY + scenes.carInPhoto.minY * zoom), size: size
        )
        UIView.animate(withDuration: 0.35, delay: 0, options: .curveEaseInOut, animations: { self.photo.frame = large })

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        actor.sublayers?.filter { $0 !== line }.forEach { $0.removeFromSuperlayer() }
        actor.transform = CATransform3DIdentity
        actor.opacity = 1
        actor.frame = start
        actor.isHidden = true
        let slices = scenes.slices.map { slice -> CALayer in
            let layer = CALayer()
            layer.contents = scenes.car.cgImage
            layer.contentsRect = CGRect(x: slice.from.lowerBound, y: 0, width: slice.from.upperBound - slice.from.lowerBound, height: 1)
            layer.frame = SquishStageView.place(slice.from, size)
            layer.isHidden = true
            actor.insertSublayer(layer, below: line)
            return layer
        }
        let path = UIBezierPath()
        for (i, p) in scenes.outline.enumerated() {
            let at = CGPoint(x: p.x * size.width, y: p.y * size.height)
            if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
        }
        path.close()
        line.path = path.cgPath
        line.opacity = 1
        line.strokeEnd = 1
        CATransaction.commit()

        after(0.4) {
            SquishStageView.animate(0, .linear) { self.actor.isHidden = false }
            let trace = CABasicAnimation(keyPath: "strokeEnd")
            trace.fromValue = 0
            trace.duration = 1.1
            trace.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.line.add(trace, forKey: "trace")
        }
        after(1.55) {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            self.shatter()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            slices.forEach { $0.isHidden = false }
            CATransaction.commit()
            SquishStageView.animate(0.35, .easeOut) { self.line.opacity = 0 }
        }
        after(2.15) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            SquishStageView.animate(0.5, SquishStageView.bouncy) {
                for (layer, slice) in zip(slices, scenes.slices) { layer.frame = SquishStageView.place(slice.to, size) }
            }
        }
        let squished = CGFloat(scenes.slices.last?.to.upperBound ?? 1)
        after(2.65) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            for wheel in scenes.wheels { self.pop(wheel, scenes, size) }
        }
        after(3.1) {
            // Down onto the Garage floor, as wide as the finished picture.
            let width = self.bounds.width * CGFloat(GarageScene.carWidth), scale = width / (size.width * squished)
            let floor = self.bounds.height * CGFloat(GarageScene.wheelLine)
            SquishStageView.animate(0.55, SquishStageView.landing) {
                self.actor.transform = CATransform3DMakeScale(scale, scale, 1)
                // The slices start at the left edge, so the car is no longer in the middle of its layer.
                self.actor.position = CGPoint(
                    x: self.bounds.width / 2 + (0.5 - squished / 2) * size.width * scale, y: floor - size.height * scale / 2
                )
            }
        }
        after(3.6) {
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            self.garage.show(car, picture: scenes.art)
            SquishStageView.animate(0.25, .easeOut) { self.actor.opacity = 0 }
        }
        after(3.9) {
            self.actor.isHidden = true
            self.isPlaying = false
        }
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        let step = DispatchWorkItem(block: work)
        steps.append(step)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: step)
    }

    private static let bouncy = CAMediaTimingFunction(controlPoints: 0.3, 1.7, 0.5, 1)
    private static let landing = CAMediaTimingFunction(controlPoints: 0.5, 0, 0.6, 1.25)
    private static func animate(_ seconds: Double, _ curve: CAMediaTimingFunctionName, _ changes: () -> Void) {
        animate(seconds, CAMediaTimingFunction(name: curve), changes)
    }

    private static func animate(_ seconds: Double, _ curve: CAMediaTimingFunction, _ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(seconds)
        CATransaction.setAnimationTimingFunction(curve)
        changes()
        CATransaction.commit()
    }

    /// A slice is a little wider than it should be, so no gaps show between two of them.
    private static func place(_ slice: ClosedRange<Double>, _ size: CGSize) -> CGRect {
        CGRect(x: CGFloat(slice.lowerBound) * size.width, y: 0, width: CGFloat(slice.upperBound - slice.lowerBound) * size.width + 0.6, height: size.height)
    }

    private func pop(_ wheel: CarSquish.Wheel, _ scenes: Scenes, _ size: CGSize) {
        let across = Double(scenes.car.size.width), down = Double(scenes.car.size.height)
        guard let slice = scenes.slices.first(where: { $0.from.upperBound >= wheel.x / across }) else { return }
        let share = (wheel.x / across - slice.from.lowerBound) / (slice.from.upperBound - slice.from.lowerBound)
        let middle = slice.to.lowerBound + share * (slice.to.upperBound - slice.to.lowerBound)
        let radius = CGFloat(wheel.radius / across) * size.width
        let layer = CALayer()
        layer.contents = scenes.car.cgImage
        layer.contentsRect = CGRect(
            x: (wheel.x - wheel.radius) / across, y: (wheel.y - wheel.radius) / down, width: 2 * wheel.radius / across, height: 2 * wheel.radius / down
        )
        layer.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        layer.position = CGPoint(x: CGFloat(middle) * size.width, y: CGFloat(wheel.y / down) * size.height)
        layer.cornerRadius = radius
        layer.masksToBounds = true
        actor.addSublayer(layer)
        let grow = CAKeyframeAnimation(keyPath: "transform.scale")
        grow.values = [1, 1.28, 0.94, 1.05, 1]
        grow.duration = 0.42
        layer.add(grow, forKey: "pop")
    }

    /// The photo breaks into pieces that fly apart, with the Garage behind them.
    private func shatter() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            context.cgContext.translateBy(x: photo.frame.minX, y: photo.frame.minY)
            photo.layer.render(in: context.cgContext)
        }
        photo.isHidden = true
        garage.isHidden = false
        let across = 7, down = 4
        let step = CGSize(width: bounds.width / CGFloat(across), height: bounds.height / CGFloat(down))
        // The corners of the pieces, moved a little so that they don't look like tiles.
        let corners = (0...down).map { row in
            (0...across).map { column -> CGPoint in
                let isEdge = row == 0 || row == down || column == 0 || column == across
                let shift = isEdge ? CGPoint.zero : CGPoint(x: .random(in: -0.35...0.35) * step.width, y: .random(in: -0.35...0.35) * step.height)
                return CGPoint(x: CGFloat(column) * step.width + shift.x, y: CGFloat(row) * step.height + shift.y)
            }
        }
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        for row in 0..<down {
            for column in 0..<across {
                let (a, b, c, d) = (corners[row][column], corners[row][column + 1], corners[row + 1][column + 1], corners[row + 1][column])
                for points in [[a, b, c], [a, c, d]] { fly(points, of: picture, format, from: middle) }
            }
        }
    }

    private func fly(_ points: [CGPoint], of picture: UIImage, _ format: UIGraphicsImageRendererFormat, from middle: CGPoint) {
        let path = UIBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.addLine(to: $0) }
        path.close()
        let box = path.bounds
        guard box.width > 1, box.height > 1 else { return }
        let shard = CALayer()
        shard.frame = box
        shard.contents = UIGraphicsImageRenderer(bounds: box, format: format).image { _ in
            path.addClip()
            picture.draw(at: .zero)
        }.cgImage
        shards.addSublayer(shard)
        let away = CGPoint(x: box.midX - middle.x, y: box.midY - middle.y)
        let move = CAKeyframeAnimation(keyPath: "position")
        let end = CGPoint(x: box.midX + away.x * .random(in: 0.7...1.3), y: box.midY + away.y * 0.6 + bounds.height * .random(in: 0.5...0.9))
        let curve = UIBezierPath()
        curve.move(to: shard.position)
        curve.addQuadCurve(to: end, controlPoint: CGPoint(x: box.midX + away.x * 0.6, y: box.midY + away.y * 0.6 - bounds.height * 0.12))
        move.path = curve.cgPath
        let turn = CABasicAnimation(keyPath: "transform")
        turn.toValue = CATransform3DRotate(
            CATransform3DMakeScale(0.7, 0.7, 1), .random(in: -2.5...2.5), .random(in: -1...1), .random(in: -1...1), .random(in: 0.3...1)
        )
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.6
        fade.toValue = 0
        let all = CAAnimationGroup()
        all.animations = [move, turn, fade]
        all.duration = .random(in: 0.55...0.85)
        all.timingFunction = CAMediaTimingFunction(name: .easeIn)
        shard.opacity = 0
        shard.add(all, forKey: "fly")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { shard.removeFromSuperlayer() }
    }
}
