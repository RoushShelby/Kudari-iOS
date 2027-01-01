import Foundation

/// A picture as plain pixels, row by row, each 0xAARRGGBB and not multiplied by its alpha.
public struct PixelImage: Equatable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt32]

    public init(width: Int, height: Int, pixels: [UInt32]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int) {
        self.init(width: width, height: height, pixels: [UInt32](repeating: 0, count: width * height))
    }

    /// The box around everything at least this solid, or nil when nothing is.
    public func bounds(minAlpha: Int) -> (x: Int, y: Int, width: Int, height: Int)? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where Pixel.alpha(pixels[y * width + x]) >= minAlpha {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        return maxX < 0 ? nil : (minX, minY, maxX - minX + 1, maxY - minY + 1)
    }

    public func cropped(x: Int, y: Int, width w: Int, height h: Int) -> PixelImage {
        var out = PixelImage(width: w, height: h)
        for row in 0..<h {
            let from = (y + row) * width + x
            out.pixels.replaceSubrange(row * w..<(row + 1) * w, with: pixels[from..<from + w])
        }
        return out
    }

    /// The part that isn't see-through, with a small margin.
    func croppedToContent() -> PixelImage {
        guard let box = bounds(minAlpha: 25) else { return self }
        let margin = Int((Double(max(box.width, box.height) - 1) * 0.03).rounded())
        let x0 = max(0, box.x - margin), y0 = max(0, box.y - margin)
        let x1 = min(width, box.x + box.width + margin), y1 = min(height, box.y + box.height + margin)
        return cropped(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}

enum Pixel {
    @inline(__always) static func alpha(_ c: UInt32) -> Int { Int(c >> 24) }
    @inline(__always) static func red(_ c: UInt32) -> Int { Int(c >> 16 & 0xFF) }
    @inline(__always) static func green(_ c: UInt32) -> Int { Int(c >> 8 & 0xFF) }
    @inline(__always) static func blue(_ c: UInt32) -> Int { Int(c & 0xFF) }
    @inline(__always) static func make(_ a: Int, _ r: Int, _ g: Int, _ b: Int) -> UInt32 {
        UInt32(a) << 24 | UInt32(r) << 16 | UInt32(g) << 8 | UInt32(b)
    }
    @inline(__always) static func byte(_ value: Double) -> Int { Int(min(255, max(0, value)).rounded()) }

    static func distance(_ a: UInt32, _ b: UInt32) -> Double {
        let r = red(a) - red(b), g = green(a) - green(b), b = blue(a) - blue(b)
        return Double(r * r + g * g + b * b).squareRoot()
    }

    /// How colorful a pixel is: 0 for gray, black and white.
    static func chroma(_ c: UInt32) -> Int {
        max(red(c), green(c), blue(c)) - min(red(c), green(c), blue(c))
    }
}

/// Cuts a car out of a picture with one flat studio backdrop, such as the chibi renders the Gemini
/// app makes, with the Android app's rules. The backdrop's color is read from the picture's edges
/// and removed from there inward, so a part of the car in the same color stays. A pool of light on
/// the floor is followed step by step, and the soft shadow under the car is kept as a see-through
/// one. A picture that is already cut out is only cropped.
public enum ChibiCutout {
    public enum Failure: Error {
        /// The edges are not one flat color.
        case noFlatBackdrop
        /// The backdrop is black or dark gray, the same as tires, shadows and dark paint.
        case darkBackdrop
        /// Almost nothing, or almost everything, was backdrop.
        case noCar
    }

    /// Within this distance of the backdrop a pixel is backdrop, and up to `soft` it is partly.
    static let hard = 44.0
    static let soft = 120.0
    /// How much a pixel may differ from the backdrop or shadow next to it.
    private static let localStep = 24.0
    private static let shadowStep = 36.0
    /// The same on a gray or white backdrop, and the darkest shadow there.
    private static let neutralHard = 26.0
    private static let neutralShadowStep = 20.0
    private static let neutralShadowMax = 0.6
    private static let neutralChroma = 24
    /// Pixels this close to the removed backdrop get its tint taken out.
    private static let spillBand = 3

    /// The backdrop's color, or nil when the picture's edges are not one flat color.
    static func backdrop(of image: PixelImage) -> UInt32? {
        let (w, h) = (image.width, image.height)
        guard w >= 8, h >= 8 else { return nil }
        var samples: [UInt32] = []
        for ring in 0..<max(1, min(w, h) / 100) {
            for x in stride(from: 0, to: w, by: max(1, w / 160)) {
                samples += [image.pixels[ring * w + x], image.pixels[(h - 1 - ring) * w + x]]
            }
            for y in stride(from: 0, to: h, by: max(1, h / 160)) {
                samples += [image.pixels[y * w + ring], image.pixels[y * w + w - 1 - ring]]
            }
        }
        func middle(_ part: (UInt32) -> Int) -> Int { samples.map(part).sorted()[samples.count / 2] }
        let color = Pixel.make(255, middle(Pixel.red), middle(Pixel.green), middle(Pixel.blue))
        let flat = samples.filter { Pixel.distance($0, color) < hard }.count
        return Double(flat) >= Double(samples.count) * 0.6 ? color : nil
    }

    /// The car on a see-through background, cropped to it with a small margin.
    public static func cut(_ image: PixelImage) -> Result<PixelImage, Failure> {
        let (w, h, n) = (image.width, image.height, image.pixels.count)
        let clear = image.pixels.reduce(0) { $0 + (Pixel.alpha($1) <= 8 ? 1 : 0) }
        if Double(clear) >= Double(n) * 0.1 {
            guard Double(clear) <= Double(n) * 0.98 else { return .failure(.noCar) }
            var out = image
            for i in 0..<n where Pixel.alpha(out.pixels[i]) <= 8 { out.pixels[i] = 0 }
            return .success(out.croppedToContent())
        }
        guard let backdrop = backdrop(of: image) else { return .failure(.noFlatBackdrop) }
        let isNeutral = Pixel.chroma(backdrop) < neutralChroma
        // Better no cut-out than a car without its tires.
        if isNeutral, max(Pixel.red(backdrop), Pixel.green(backdrop), Pixel.blue(backdrop)) < 96 { return .failure(.darkBackdrop) }

        var fill = Fill(image, backdrop, isNeutral: isNeutral)
        fill.run()
        guard Double(fill.queue.count) >= Double(n) * 0.15, Double(fill.queue.count) <= Double(n) * 0.98 else { return .failure(.noCar) }

        // How far each kept pixel is from the removed backdrop, and that backdrop's color.
        var near = [UInt8](repeating: 0, count: n)
        var nearColor = [UInt32](repeating: 0, count: n)
        var frontier: [Int] = []
        for i in 0..<n where fill.kind[i] == .car {
            guard let next = neighbors(i, w, h).first(where: { fill.kind[$0] == .backdrop }) else { continue }
            near[i] = 1
            nearColor[i] = fill.light[next]
            frontier.append(i)
        }
        for step in 2...spillBand {
            var next: [Int] = []
            for i in frontier {
                for j in neighbors(i, w, h) where fill.kind[j] == .car && near[j] == 0 {
                    near[j] = UInt8(step)
                    nearColor[j] = nearColor[i]
                    next.append(j)
                }
            }
            frontier = next
        }

        var out = PixelImage(width: w, height: h)
        for i in 0..<n {
            switch fill.kind[i] {
            case .backdrop: break
            case .shadow: out.pixels[i] = Pixel.make(Pixel.byte(fill.shadow[i] * 255), 0, 0, 0)
            case .car:
                let p = image.pixels[i] | 0xFF00_0000
                switch near[i] {
                case 0: out.pixels[i] = p
                case 1: out.pixels[i] = withoutTint(edge(p, nearColor[i]), nearColor[i], strength: 1)
                default: out.pixels[i] = withoutTint(p, nearColor[i], strength: 1 - Double(near[i] - 1) / Double(spillBand))
                }
            }
        }
        return .success(out.croppedToContent())
    }

    private static func neighbors(_ i: Int, _ w: Int, _ h: Int) -> [Int] {
        let x = i % w, y = i / w
        var all: [Int] = []
        if x > 0 { all.append(i - 1) }
        if x < w - 1 { all.append(i + 1) }
        if y > 0 { all.append(i - w) }
        if y < h - 1 { all.append(i + w) }
        return all
    }

    private enum Kind: UInt8 { case car, backdrop, shadow }

    /// Spreads from the picture's edges through backdrop and shadow.
    private struct Fill {
        let image: PixelImage
        let backdrop: UInt32
        let isNeutral: Bool
        let shadowTop: Int
        var kind: [Kind]
        var shadow: [Double]
        /// The lit backdrop at each removed pixel. In a shadow it is the color around it.
        var light: [UInt32]
        var queue: [Int] = []

        init(_ image: PixelImage, _ backdrop: UInt32, isNeutral: Bool) {
            self.image = image
            self.backdrop = backdrop
            self.isNeutral = isNeutral
            // Black, gray and white paint has no color to tell it from a gray or white backdrop, so
            // there a shadow has to be fainter, softer and down by the floor.
            shadowTop = isNeutral ? Fill.floorTop(image, backdrop) : 0
            kind = [Kind](repeating: .car, count: image.pixels.count)
            shadow = [Double](repeating: 0, count: image.pixels.count)
            light = [UInt32](repeating: 0, count: image.pixels.count)
            queue.reserveCapacity(image.pixels.count)
        }

        private static func floorTop(_ image: PixelImage, _ backdrop: UInt32) -> Int {
            let busy = (0..<image.height).filter { y in
                (0..<image.width).filter { Pixel.distance(image.pixels[y * image.width + $0], backdrop) >= soft }.count > image.width / 20
            }
            guard let first = busy.first, let last = busy.last else { return 0 }
            return first + Int((Double(last - first) * 0.6).rounded())
        }

        mutating func run() {
            let (w, h) = (image.width, image.height)
            for x in 0..<w {
                visit(x, backdrop, from: nil)
                visit((h - 1) * w + x, backdrop, from: nil)
            }
            for y in 0..<h {
                visit(y * w, backdrop, from: nil)
                visit(y * w + w - 1, backdrop, from: nil)
            }
            var head = 0
            while head < queue.count {
                let i = queue[head]
                head += 1
                let x = i % w, y = i / w, local = light[i]
                if x > 0 { visit(i - 1, local, from: i) }
                if x < w - 1 { visit(i + 1, local, from: i) }
                if y > 0 { visit(i - w, local, from: i) }
                if y < h - 1 { visit(i + w, local, from: i) }
            }
        }

        private mutating func visit(_ i: Int, _ local: UInt32, from: Int?) {
            guard kind[i] == .car else { return }
            let p = image.pixels[i]
            let isBackdrop: Bool
            if from == nil {
                isBackdrop = Pixel.distance(p, backdrop) < hard
            } else {
                // Only brighter than the edges: a darker patch of the backdrop's hue is shadow or a
                // reflection on the paint.
                isBackdrop = Pixel.distance(p, local) < localStep
                    && (Pixel.distance(p, backdrop) < (isNeutral ? neutralHard : hard)
                        || (sameHue(p, backdrop) && (1.0...2.5).contains(brightness(p) / brightness(backdrop))))
            }
            if isBackdrop {
                kind[i] = .backdrop
                light[i] = p | 0xFF00_0000
            } else {
                // A shadow fades in softly. A hard jump is the car's outline.
                if let from = from, Pixel.distance(p, image.pixels[from]) >= (isNeutral ? neutralShadowStep : shadowStep) { return }
                guard i / image.width >= shadowTop, let dark = shadowOpacity(p, local), !isNeutral || dark <= neutralShadowMax else { return }
                kind[i] = .shadow
                shadow[i] = dark
                light[i] = local
            }
            queue.append(i)
        }

        private func brightness(_ c: UInt32) -> Double { Double(Pixel.red(c) + Pixel.green(c) + Pixel.blue(c) + 1) }
    }

    /// How dark a shadow this pixel is, when it is the backdrop with less light, or nil when it is
    /// something else. Very dark pixels are more likely tires or dark paint.
    static func shadowOpacity(_ p: UInt32, _ backdrop: UInt32) -> Double? {
        let b = (Double(Pixel.red(backdrop)), Double(Pixel.green(backdrop)), Double(Pixel.blue(backdrop)))
        let c = (Double(Pixel.red(p)), Double(Pixel.green(p)), Double(Pixel.blue(p)))
        let bb = b.0 * b.0 + b.1 * b.1 + b.2 * b.2, cc = c.0 * c.0 + c.1 * c.1 + c.2 * c.2
        guard bb >= 1, cc >= 1 else { return nil }
        let dot = c.0 * b.0 + c.1 * b.1 + c.2 * b.2
        let share = dot / bb
        guard share >= 0.04, share <= 1, dot / (cc * bb).squareRoot() >= 0.985 else { return nil }
        // In deep shadow the hue is unreliable; it must still show some of the backdrop's color.
        let chroma = Double(Pixel.chroma(p))
        if share < 0.2, chroma < 14 { return nil }
        // Gray paint that reflects a pale backdrop is much less saturated than a shadow on it.
        let saturation = chroma / max(1, c.0, c.1, c.2), full = Double(Pixel.chroma(backdrop)) / max(1, b.0, b.1, b.2)
        if share >= 0.2, saturation < full * 0.85 { return nil }
        return min(0.75, max(0, (1 - share) * 0.9))
    }

    /// Whether this is the backdrop's color under brighter or dimmer light.
    static func sameHue(_ p: UInt32, _ backdrop: UInt32) -> Bool {
        let chroma = Pixel.chroma(backdrop)
        if chroma < neutralChroma { return Pixel.chroma(p) < neutralChroma }
        guard Double(Pixel.chroma(p)) >= Double(chroma) * 0.35 else { return false }
        let u = tint(backdrop), v = tint(p)
        let length = ((u.0 * u.0 + u.1 * u.1 + u.2 * u.2) * (v.0 * v.0 + v.1 * v.1 + v.2 * v.2)).squareRoot()
        return length > 0 && (u.0 * v.0 + u.1 * v.1 + u.2 * v.2) / length >= 0.94
    }

    /// How far a color leans from gray in each part.
    private static func tint(_ c: UInt32) -> (Double, Double, Double) {
        let r = Double(Pixel.red(c)), g = Double(Pixel.green(c)), b = Double(Pixel.blue(c)), mean = (r + g + b) / 3
        return (r - mean, g - mean, b - mean)
    }

    /// An outline pixel is a blend of car and backdrop. This takes the backdrop's share back out.
    static func edge(_ p: UInt32, _ backdrop: UInt32) -> UInt32 {
        let far = Pixel.distance(p, backdrop)
        guard far < soft else { return p | 0xFF00_0000 }
        let a = min(1, max(0.15, (far - hard) / (soft - hard)))
        func unmix(_ part: (UInt32) -> Int) -> Int { Pixel.byte((Double(part(p)) - (1 - a) * Double(part(backdrop))) / a) }
        return Pixel.make(Pixel.byte(a * 255), unmix(Pixel.red), unmix(Pixel.green), unmix(Pixel.blue))
    }

    /// Takes out the part of the color that leans toward the backdrop's hue.
    static func withoutTint(_ p: UInt32, _ backdrop: UInt32, strength: Double) -> UInt32 {
        let u = tint(backdrop), c = tint(p)
        let length = u.0 * u.0 + u.1 * u.1 + u.2 * u.2, along = c.0 * u.0 + c.1 * u.1 + c.2 * u.2
        guard length >= 1, along > 0 else { return p }
        let k = along * strength / length
        return Pixel.make(
            Pixel.alpha(p), Pixel.byte(Double(Pixel.red(p)) - k * u.0),
            Pixel.byte(Double(Pixel.green(p)) - k * u.1), Pixel.byte(Double(Pixel.blue(p)) - k * u.2)
        )
    }
}

/// What a driver's own Gemini app is asked to draw, word for word as in the Android app, so the cars
/// of both match.
public enum ChibiPrompt {
    /// The Kudari car style, shared from Gemini. The prompt also works without it.
    public static let styleLink = "https://gemini.google.com/shared-style/8df910f8-db05-42df-988b-b11efc5ebfb8.gL5joBa4VVv4AeBweU2H8Q"

    /// `car` is what the driver typed, such as "2015 Subaru WRX, black".
    public static func text(car: String) -> String {
        let plain = Trip.plainText(car, max: 80)
        return """
        Turn the car in the attached photo into a chibi, toy-like version of itself.
        \(plain.isEmpty ? "" : "Car: \(plain).\n")Keep its real details: wheels, spoiler or wing, lights and other mods.
        Keep the paint color and wheel color exactly as in the photo.
        Style: compress the wheelbase and exaggerate cabin height and wheel size for a playful, toy-like chibi silhouette. Crisp, photorealistic automotive lighting, glossy reflections and accurate vehicle details.
        Lighting: a distinct spotlight from above, casting a clean, soft-edged pool of light and natural contact shadows on the floor.
        View: clean front three-quarter angle, whole car in frame with margin.
        Background: a simple, uncluttered studio in one bright, solid color that contrasts with the car (e.g. yellow for a black or dark car, blue for a yellow car). Never a black, gray or white background.
        No license plate, no text, no people, no props, no outdoor scene. Square image.
        """
    }
}
