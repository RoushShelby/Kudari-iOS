import UIKit

/// The back of a car's card: a road coming down from snowy mountains and their mist to the top of
/// the Kudari name, with a few thin lines of text under it. The drawing is the Android app's.
final class CardBackView: UIView {
    /// Who drives the car, how far and since when, from top to bottom.
    var lines: [String] = [] {
        didSet {
            accessibilityLabel = "Back of the card. " + lines.joined(separator: ". ")
            setNeedsDisplay()
        }
    }
    var accent = Theme.accent { didSet { setNeedsDisplay() } }

    init() {
        super.init(frame: .zero)
        isOpaque = false
        contentMode = .redraw
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), bounds.height > 0 else { return }
        // Everything has its place on a card 420 high.
        let scale = bounds.height / 420
        context.scaleBy(x: scale, y: scale)
        CardBackArt(accent, in: context).draw(CGSize(width: bounds.width / scale, height: 420), lines)
    }
}

private struct CardBackArt {
    private static let ink = UIColor(rgb: 0x0C0C0B)
    private static let moon = CGPoint(x: 150, y: 134)
    private static let glow: CGFloat = 112
    private static let sceneWidth: CGFloat = 300
    private static let edge: CGFloat = 22

    private let context: CGContext
    private let accent: UIColor
    private let paper: UIColor

    init(_ picked: UIColor, in context: CGContext) {
        self.context = context
        // Dark accents would disappear on the black card.
        accent = picked.brightness < 0.35 ? picked.mixed(with: .white, 0.6) : picked
        paper = accent.mixed(with: UIColor(rgb: 0xF4F4F2), 0.9)
    }

    func draw(_ size: CGSize, _ lines: [String]) {
        box(size, 0.6, 22, Self.ink.mixed(with: accent, 0.18))
        box(size, 0.6, 22, accent, line: 1.1)
        box(size, Self.edge * 0.6, 14, accent)
        box(size, Self.edge, 8, Self.ink)
        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: size).insetBy(dx: Self.edge, dy: Self.edge))
        context.translateBy(x: (size.width - Self.sceneWidth) / 2, y: 0)
        drawScene()
        context.restoreGState()
        write(lines, size)
    }

    private func box(_ size: CGSize, _ inset: CGFloat, _ corner: CGFloat, _ color: UIColor, line: CGFloat? = nil) {
        let path = UIBezierPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset), cornerRadius: corner)
        color.set()
        if let line = line {
            path.lineWidth = line
            path.stroke()
        } else {
            path.fill()
        }
    }

    private func write(_ lines: [String], _ size: CGSize) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let heights = lines.indices.map { $0 == lines.count - 1 ? CGFloat(15) : 18 }
        let top: CGFloat = 316, bottom = size.height - Self.edge - 6
        var y = top + (bottom - top - heights.reduce(0, +) - 4 * CGFloat(max(0, lines.count - 1))) / 2
        for (i, line) in lines.enumerated() {
            let isLast = i == lines.count - 1
            line.draw(in: CGRect(x: 28, y: y, width: size.width - 56, height: heights[i]), withAttributes: [
                .font: UIFont.systemFont(ofSize: isLast ? 11 : 14, weight: .light),
                .foregroundColor: isLast ? paper.withAlphaComponent(0.85) : paper, .paragraphStyle: style, .kern: 0.2
            ])
            y += heights[i] + 4
        }
    }

    // MARK: The scene

    private func drawScene() {
        radial([(0, accent.withAlphaComponent(0.16)), (1, accent.withAlphaComponent(0))], at: Self.moon, radius: Self.glow)
        context.setLineCap(.round)
        for (x, y, width) in Self.stars {
            context.saveGState()
            context.translateBy(x: x, y: y)
            context.rotate(by: -10 * .pi / 180)
            context.move(to: .zero)
            context.addLine(to: CGPoint(x: width, y: 0))
            stroke(paper.withAlphaComponent(0.8), 0.9)
            context.restoreGState()
        }
        context.setLineCap(.butt)
        context.addEllipse(in: CGRect(x: Self.moon.x - 40, y: Self.moon.y - 40, width: 80, height: 80))
        stroke(paper.withAlphaComponent(0.55), 0.8)
        context.addEllipse(in: CGRect(x: Self.moon.x - 31, y: Self.moon.y - 31, width: 62, height: 62))
        fill(Self.ink.mixed(with: accent, 0.76))

        mountain(tip: (95, 147), left: 56, right: 132, foot: 213, snow: 0.36, jags: [-5, 4, -6, 3])
        mountain(tip: (204, 145), left: 166, right: 243, foot: 213, snow: 0.36, jags: [4, -6, 4, -5])
        mountain(tip: (150, 122), left: 101, right: 198, foot: 218, snow: 0.42, jags: [-7, 5, -9, 6, -8, 3])
        // The ground is dark, and so are the feet of the mountains.
        context.saveGState()
        context.clip(to: CGRect(x: Self.moon.x - Self.glow, y: 188, width: Self.glow * 2, height: 62))
        fade([(0, Self.ink.withAlphaComponent(0)), (0.4, Self.ink), (1, Self.ink.withAlphaComponent(0))], from: CGPoint(x: 0, y: 188), to: CGPoint(x: 0, y: 250))
        context.restoreGState()

        drawRoad()
        for puff in Self.mist { draw(puff) }
        wisp(from: (66, 212), bend: (140, 219), to: (204, 190), half: 1.5, strength: 0.5)
        wisp(from: (120, 199), bend: (170, 195), to: (240, 162), half: 1.3, strength: 0.45)
        context.addPath(Self.word)
        fill(paper)
    }

    private func drawRoad() {
        context.saveGState()
        // It stops just above the name.
        context.clip(to: CGRect(x: 0, y: 0, width: Self.sceneWidth, height: 255.5))
        outOfTheMist(Self.ink, Self.road.copy(strokingWithWidth: 5, lineCap: .butt, lineJoin: .miter, miterLimit: 4))
        outOfTheMist(Self.ink.mixed(with: accent, 0.14), Self.road)
        outOfTheMist(paper, Self.road.copy(strokingWithWidth: 1.1, lineCap: .butt, lineJoin: .round, miterLimit: 4))
        let dashes = Self.roadMiddle.copy(dashingWithPhase: 0, lengths: [4, 4])
        outOfTheMist(paper.withAlphaComponent(0.8), dashes.copy(strokingWithWidth: 0.9, lineCap: .butt, lineJoin: .miter, miterLimit: 4))
        context.restoreGState()
    }

    private func outOfTheMist(_ color: UIColor, _ path: CGPath) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        fade([(0, color.withAlphaComponent(0)), (1, color)], from: CGPoint(x: 0, y: 207), to: CGPoint(x: 0, y: 220))
        context.restoreGState()
    }

    /// One soft, tilted oval of mist.
    private func draw(_ puff: (x: CGFloat, y: CGFloat, halfWidth: CGFloat, halfHeight: CGFloat, tilt: CGFloat, strength: CGFloat)) {
        context.saveGState()
        context.translateBy(x: puff.x, y: puff.y)
        context.rotate(by: puff.tilt * .pi / 180)
        context.scaleBy(x: puff.halfWidth, y: puff.halfHeight)
        radial([
            (0, paper.withAlphaComponent(puff.strength)), (0.5, paper.withAlphaComponent(puff.strength * 0.55)), (1, paper.withAlphaComponent(0))
        ], at: .zero, radius: 1)
        context.restoreGState()
    }

    /// Snow covers a share of the height, down to a jagged edge.
    private func mountain(tip: (CGFloat, CGFloat), left: CGFloat, right: CGFloat, foot: CGFloat, snow: CGFloat, jags: [CGFloat]) {
        let (x, y) = tip, height = foot - y
        polygon([(left, foot), tip, (right, foot)])
        fill(Self.ink.mixed(with: accent, 0.12))
        polygon([tip, (x + 3, y + height * 0.4), (x - 4, y + height * 0.7), (x + 4, foot), (right, foot)])
        fill(Self.ink.mixed(with: accent, 0.06))
        let a = (x + (left - x) * snow, y + height * snow)
        let b = (x + (right - x) * snow * 1.05, y + height * snow * 1.05)
        let jagged = jags.enumerated().map { i, jag -> (CGFloat, CGFloat) in
            let t = CGFloat(i + 1) / CGFloat(jags.count + 1)
            return (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t + jag)
        }
        polygon([tip, a] + jagged + [b])
        fill(paper)
        context.setLineJoin(.round)
        polygon([(left, foot), tip, (right, foot)], closed: false)
        stroke(paper, 0.9)
    }

    /// A thin streak in the mist along a curve, widest halfway.
    private func wisp(from: (CGFloat, CGFloat), bend: (CGFloat, CGFloat), to: (CGFloat, CGFloat), half: CGFloat, strength: CGFloat) {
        var top: [(CGFloat, CGFloat)] = [], bottom: [(CGFloat, CGFloat)] = []
        for i in 0...24 {
            let t = CGFloat(i) / 24, u = 1 - t
            let x = from.0 * u * u + bend.0 * 2 * t * u + to.0 * t * t
            let y = from.1 * u * u + bend.1 * 2 * t * u + to.1 * t * t
            let thick = half * pow(max(0, sin(.pi * t)), 1.2)
            top.append((x, y - thick))
            bottom.append((x, y + thick * 0.7))
        }
        context.saveGState()
        polygon(top + bottom.reversed())
        context.clip()
        fade(
            [(0, paper.withAlphaComponent(0)), (0.45, paper.withAlphaComponent(strength)), (1, paper.withAlphaComponent(0))],
            from: CGPoint(x: from.0, y: 0), to: CGPoint(x: to.0, y: 0)
        )
        context.restoreGState()
    }

    // MARK: Drawing

    private func polygon(_ points: [(CGFloat, CGFloat)], closed: Bool = true) {
        context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        if closed { context.closePath() }
    }

    private func fill(_ color: UIColor) {
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    private func stroke(_ color: UIColor, _ width: CGFloat) {
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.strokePath()
    }

    private func gradient(_ steps: [(at: CGFloat, color: UIColor)]) -> CGGradient? {
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: steps.map { $0.color.cgColor } as CFArray, locations: steps.map { $0.at })
    }

    private func fade(_ steps: [(at: CGFloat, color: UIColor)], from: CGPoint, to: CGPoint) {
        guard let gradient = gradient(steps) else { return }
        context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func radial(_ steps: [(at: CGFloat, color: UIColor)], at center: CGPoint, radius: CGFloat) {
        guard let gradient = gradient(steps) else { return }
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    /// Reads the few path commands the drawing uses: M, L, H, V, Q and Z.
    private static func path(_ data: String) -> CGPath {
        let path = CGMutablePath()
        let scanner = Scanner(string: data)
        scanner.charactersToBeSkipped = CharacterSet(charactersIn: " ,")
        func number() -> CGFloat { CGFloat(scanner.scanDouble() ?? 0) }
        func point() -> CGPoint {
            let x = number()
            return CGPoint(x: x, y: number())
        }
        while let command = scanner.scanCharacter() {
            switch command {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "H": path.addLine(to: CGPoint(x: number(), y: path.currentPoint.y))
            case "V": path.addLine(to: CGPoint(x: path.currentPoint.x, y: number()))
            case "Q":
                let bend = point()
                path.addQuadCurve(to: point(), control: bend)
            default: path.closeSubpath()
            }
        }
        return path
    }

    // MARK: Shapes

    /// The mist, a little thicker on the left and thinning out as it rises to the right.
    private static let mist: [(x: CGFloat, y: CGFloat, halfWidth: CGFloat, halfHeight: CGFloat, tilt: CGFloat, strength: CGFloat)] = [
        (150, 206, 74, 13, -9, 0.34),
        (86, 208, 26, 8, 2, 0.38),
        (106, 206, 28, 12, 0, 0.5),
        (124, 208, 30, 13, 0, 0.62),
        (144, 204, 30, 14, -6, 0.6),
        (163, 201, 28, 12, -12, 0.52),
        (181, 195, 26, 10.5, -18, 0.46),
        (198, 188, 24, 8.5, -22, 0.4),
        (214, 180, 20, 6, -26, 0.34),
        (132, 215, 40, 7, -2, 0.3),
        (176, 206, 34, 6, -14, 0.2)
    ]

    /// Where each star is, and how long: dots and short dashes.
    private static let stars: [(CGFloat, CGFloat, CGFloat)] = [
        (183, 61.5, 5), (177, 88, 5), (231, 94, 5), (210, 114, 4), (241, 152, 5),
        (151, 64, 0.4), (122, 69, 0.4), (77, 107, 5), (101, 88, 0.4), (57, 136, 0.4),
        (83, 62.5, 0.4), (209, 52, 0.4), (254, 124, 0.4), (49, 83, 0.4)
    ]

    private static let road = path(
        "M115.8,201.5L116.3,202.5L117.2,204.0L118.3,205.9L119.8,208.0L121.8,210.2L124.1,212.4L126.9,214.2L130.0,216.0L133.1,217" +
        ".8L136.3,219.5L139.3,221.2L141.9,222.9L144.8,224.7L147.6,226.5L150.3,228.3L152.5,230.0L154.2,231.6L155.0,233.0L155.5,2" +
        "34.4L155.7,235.7L155.7,236.9L155.5,238.1L155.2,239.1L154.8,240.1L154.6,240.6L154.0,241.6L152.8,243.1L151.3,244.8L149.4" +
        ",246.7L147.4,248.9L145.8,250.8L144.1,252.7L142.4,254.6L140.8,256.4L139.4,257.9L138.4,259.0L163.6,269.0L164.1,267.8L164" +
        ".9,266.0L165.7,263.9L166.7,261.6L167.7,259.3L168.6,257.1L169.2,255.4L170.2,253.3L171.5,251.0L173.0,248.4L174.3,245.4L1" +
        "75.2,241.9L175.0,238.9L174.4,236.1L173.2,233.3L171.6,230.7L169.5,228.3L167.0,226.0L163.9,223.9L160.7,222.1L157.5,220.5" +
        "L154.2,219.0L151.0,217.5L148.1,216.1L144.7,214.6L141.2,213.1L137.9,211.7L134.7,210.3L132.0,209.0L129.9,207.6L128.2,206" +
        ".2L126.7,204.6L125.4,202.9L124.2,201.2L123.2,199.7L122.2,198.5Z"
    )
    private static let roadMiddle = path(
        "M125.0,208.2L127.0,210.0L129.4,211.6L132.3,213.2L135.5,214.8L138.8,216.3L142.0,217.9L145.0,219.5L147.9,221.1L150.9,222" +
        ".7L153.9,224.4L156.6,226.0L159.1,227.7L161.0,229.5L162.5,231.3L163.6,233.2L164.4,235.1L164.9,237.1L165.1,239.0L165.0,2" +
        "41.0L164.5,243.0L163.5,245.0L162.2,247.0L160.7,249.1L159.3,251.1L158.0,253.0L156.8,255.0L155.4,257.1L154.1,259.2L152.8" +
        ",261.2L151.8,262.8L151.0,264.0"
    )
    /// The name in thin Plus Jakarta Sans (SIL OFL 1.1), as outlines.
    private static let word = path(
        "M80.4 296V261H82.8V282.6L81.9 282.2L101.1 261H104.3L90 276.8L90.1 275.1L105.4 296H102.4L89.1 277.7L82.8 284.7V296ZM120" +
        ".5 296.6Q118.1 296.6 116 295.5Q113.8 294.4 112.5 292.3Q111.2 290.3 111.2 287.3V271.3H113.3V287.3Q113.3 289.6 114.3 291" +
        ".3Q115.3 292.9 117 293.7Q118.7 294.5 120.7 294.5Q123.1 294.5 124.8 293.4Q126.4 292.3 127.3 290.5Q128.1 288.6 128.1 286" +
        ".3V271.3H130.2V296H128.1V290.8L128.7 291Q127.9 293.5 125.8 295Q123.6 296.6 120.5 296.6ZM150.9 296.6Q147.4 296.6 144.7 " +
        "294.8Q141.9 293.1 140.3 290.2Q138.7 287.3 138.7 283.6Q138.7 280 140.3 277Q141.9 274.1 144.7 272.4Q147.4 270.7 150.9 27" +
        "0.7Q154.4 270.7 157.2 272.6Q160.1 274.4 161.4 277.5L161 278.3V260.4H163.1V296H161V289L161.4 289.8Q160.1 292.9 157.2 29" +
        "4.7Q154.4 296.6 150.9 296.6ZM150.9 294.4Q153.7 294.4 156 293Q158.2 291.6 159.6 289.2Q160.9 286.7 160.9 283.6Q160.9 280" +
        ".5 159.6 278.1Q158.2 275.6 156 274.2Q153.7 272.8 150.9 272.8Q148 272.8 145.8 274.2Q143.5 275.6 142.2 278.1Q140.9 280.5" +
        " 140.9 283.6Q140.9 286.7 142.2 289.2Q143.5 291.6 145.8 293Q148 294.4 150.9 294.4ZM179.6 296.6Q177.3 296.6 175.5 295.7Q" +
        "173.7 294.8 172.6 293.3Q171.6 291.7 171.6 289.6Q171.6 287.9 172.3 286.3Q173.1 284.8 174.9 283.6Q176.6 282.4 179.6 281." +
        "9L189.9 280.2V282.2L180.3 283.8Q176.6 284.4 175.2 286Q173.7 287.5 173.7 289.5Q173.7 291.9 175.5 293.2Q177.2 294.6 179." +
        "8 294.6Q182.7 294.6 184.7 293.2Q186.8 291.9 188 289.6Q189.2 287.4 189.2 284.8V278.8Q189.2 276.1 187.3 274.4Q185.4 272." +
        "7 182.2 272.7Q179.8 272.7 177.8 273.9Q175.8 275.1 174.7 277L172.8 276Q173.5 274.6 174.9 273.4Q176.3 272.2 178.1 271.5Q" +
        "180 270.7 182.2 270.7Q184.9 270.7 187 271.7Q189 272.8 190.2 274.6Q191.3 276.4 191.3 278.8V296H189.2V290.6H189.4Q188.8 " +
        "292.1 187.4 293.5Q185.9 294.9 184 295.7Q182 296.6 179.6 296.6ZM200.8 296V271.3H202.9V276.5L202.3 276.3Q203 273.8 205.1" +
        " 272.4Q207.3 271 210 271H211.6V273.1H210Q206.6 273.1 204.7 275.3Q202.9 277.5 202.9 281V296ZM218 296V271.3H220.1V296ZM2" +
        "18 266.2V261H220.1V266.2Z"
    )
}

extension UIColor {
    private var parts: (CGFloat, CGFloat, CGFloat) {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    var brightness: CGFloat {
        let (r, g, b) = parts
        return 0.299 * r + 0.587 * g + 0.114 * b
    }

    /// This color with a share of another one, from 0 to 1.
    func mixed(with other: UIColor, _ share: CGFloat) -> UIColor {
        let (a, b) = (parts, other.parts)
        return UIColor(red: a.0 + (b.0 - a.0) * share, green: a.1 + (b.1 - a.1) * share, blue: a.2 + (b.2 - a.2) * share, alpha: 1)
    }
}
