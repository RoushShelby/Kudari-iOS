import Foundation

/// Turns a photo of a real car, seen from the side, into a chibi one. Everything is done on the phone:
/// the car is cut out along the outline a model found, leveled by its wheels and pushed together only
/// along rows and columns. The wheels keep their shape while the doors, nose and tail get shorter.
public enum CarSquish {
    public struct Wheel: Equatable {
        public var x: Double
        public var y: Double
        public var radius: Double

        public init(x: Double, y: Double, radius: Double) {
            self.x = x
            self.y = y
            self.radius = radius
        }
    }

    public enum Strength: Int, CaseIterable {
        case light, medium, strong

        public var label: String {
            switch self {
            case .light: return "Light"
            case .medium: return "Medium"
            case .strong: return "Strong"
            }
        }

        /// How long the body stays, next to the wheels, and how high the roof does. A roof at its
        /// full height makes a short car look like a truck.
        var body: Double { [0.7, 0.52, 0.4][rawValue] }
        var roof: Double { [0.96, 0.92, 0.88][rawValue] }
    }

    // MARK: Cutting out

    /// How sure the model is that each place is the car, before the sigmoid, for a part of a photo.
    public struct Outline {
        public let size: Int
        public private(set) var values: [Float]

        public init(size: Int, values: [Float]) {
            precondition(values.count == size * size)
            self.size = size
            self.values = values
        }

        /// Keeps only the piece at a point, or the biggest one when nothing is there. `x` and `y` are
        /// shares of the picture. Returns the box around it, also in shares, or nil when it is too small.
        public mutating func keepPiece(x: Double, y: Double) -> (x: Double, y: Double, width: Double, height: Double)? {
            var piece = [Int](repeating: 0, count: values.count)
            var sizes = [0]
            for start in values.indices where values[start] > 0 && piece[start] == 0 {
                let id = sizes.count
                var stack = [start], count = 0
                piece[start] = id
                while let i = stack.popLast() {
                    count += 1
                    let column = i % size, row = i / size
                    for (c, r) in [(column - 1, row), (column + 1, row), (column, row - 1), (column, row + 1)]
                    where (0..<size).contains(c) && (0..<size).contains(r) {
                        let j = r * size + c
                        if values[j] > 0, piece[j] == 0 {
                            piece[j] = id
                            stack.append(j)
                        }
                    }
                }
                sizes.append(count)
            }
            func place(_ share: Double) -> Int { min(size - 1, max(0, Int(share * Double(size)))) }
            var id = piece[place(y) * size + place(x)]
            if id == 0 { id = sizes.indices.max { sizes[$0] < sizes[$1] } ?? 0 }
            guard id > 0, sizes[id] * 100 >= values.count else { return nil }
            var minX = size, minY = size, maxX = 0, maxY = 0
            for i in values.indices where piece[i] == id {
                minX = min(minX, i % size)
                maxX = max(maxX, i % size)
                minY = min(minY, i / size)
                maxY = max(maxY, i / size)
            }
            for i in values.indices where piece[i] != id && values[i] > 0 { values[i] = -8 }
            let s = Double(size)
            return (Double(minX) / s, Double(minY) / s, Double(maxX - minX + 1) / s, Double(maxY - minY + 1) / s)
        }

        /// How solid each pixel of a picture is that this outline covers.
        public func alpha(width: Int, height: Int) -> [Float] {
            var out = [Float](repeating: 0, count: width * height)
            func steps(_ count: Int) -> [(Int, Int, Float)] {
                (0..<count).map { i in
                    let at = min(Double(size - 1), max(0, (Double(i) + 0.5) * Double(size) / Double(count) - 0.5))
                    let low = Int(at)
                    return (low, min(size - 1, low + 1), Float(at - Double(low)))
                }
            }
            let columns = steps(width), rows = steps(height)
            for (y, row) in rows.enumerated() {
                for (x, column) in columns.enumerated() {
                    let a = values[row.0 * size + column.0], b = values[row.0 * size + column.1]
                    let c = values[row.1 * size + column.0], d = values[row.1 * size + column.1]
                    let top = a + (b - a) * column.2, bottom = c + (d - c) * column.2
                    let sure = 1 / (1 + exp(-(top + (bottom - top) * row.2)))
                    // A little inside the outline, where the background no longer shines through.
                    out[y * width + x] = min(1, max(0, (sure - 0.4) / 0.5))
                }
            }
            return out
        }
    }

    /// The car on a see-through background. Pixels on its edge get the color just inside it, so no
    /// background is left around the car.
    public static func cut(_ photo: PixelImage, alpha: [Float]) -> PixelImage {
        precondition(alpha.count == photo.pixels.count)
        let w = photo.width, h = photo.height
        var out = photo
        var known = alpha.map { $0 >= 0.98 }
        for _ in 0..<5 {
            var found: [(Int, UInt32)] = []
            for i in alpha.indices where !known[i] && alpha[i] > 0 {
                let x = i % w, y = i / w
                var r = 0, g = 0, b = 0, count = 0
                for (c, d) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where c >= 0 && c < w && d >= 0 && d < h && known[d * w + c] {
                    let p = out.pixels[d * w + c]
                    r += Pixel.red(p)
                    g += Pixel.green(p)
                    b += Pixel.blue(p)
                    count += 1
                }
                if count > 0 { found.append((i, Pixel.make(255, r / count, g / count, b / count))) }
            }
            for (i, color) in found {
                out.pixels[i] = color
                known[i] = true
            }
        }
        for i in alpha.indices {
            let a = Pixel.byte(Double(alpha[i]) * 255)
            out.pixels[i] = a == 0 ? 0 : out.pixels[i] & 0xFF_FFFF | UInt32(a) << 24
        }
        return out
    }

    // MARK: Wheels

    /// Finds both wheels, left one first. It looks for a dark ring around something lighter that
    /// touches the ground where the car's outline does. A guess is always given, for the driver to correct.
    public static func wheels(of car: PixelImage) -> [Wheel] {
        guard let box = car.bounds(minAlpha: 128) else { return [] }
        // A small gray copy is enough, and leaves out the noise.
        let step = max(1, box.width / 300)
        let w = box.width / step, h = box.height / step
        guard w >= 40, h >= 10 else { return [] }
        var gray = [Double](repeating: 0, count: w * h)
        var bottom = [Double](repeating: 0, count: w)
        for y in 0..<h {
            for x in 0..<w {
                var sum = 0, solid = 0
                for dy in 0..<step {
                    for dx in 0..<step {
                        let p = car.pixels[(box.y + y * step + dy) * car.width + box.x + x * step + dx]
                        sum += Pixel.red(p) * 3 + Pixel.green(p) * 6 + Pixel.blue(p)
                        solid += Pixel.alpha(p) >= 128 ? 1 : 0
                    }
                }
                gray[y * w + x] = Double(sum) / Double(10 * step * step)
                if solid * 2 >= step * step { bottom[x] = Double(y + 1) }
            }
        }
        let circle = (0..<48).map { Double($0) / 48 * 2 * .pi }.map { (cos($0), sin($0)) }
        let arc = (0..<13).map { (0.2 + 0.05 * Double($0)) * .pi }.map { (cos($0), sin($0)) }
        func ring(_ x: Double, _ y: Double, _ r: Double) -> (mean: Double, spread: Double) {
            var sum = 0.0, squares = 0.0
            for (c, s) in circle {
                let v = gray[min(h - 1, max(0, Int(y + s * r))) * w + min(w - 1, max(0, Int(x + c * r)))]
                sum += v
                squares += v * v
            }
            let mean = sum / Double(circle.count)
            return (mean, max(0, squares / Double(circle.count) - mean * mean).squareRoot())
        }
        let radii = stride(from: 0.055, through: 0.105, by: 0.0035).map { $0 * Double(w) }
        /// The best place for a wheel of each size in one half of the car.
        func candidates(_ part: ClosedRange<Double>) -> [(score: Double, wheel: Wheel)] {
            radii.map { r in
                var best = (score: -Double.infinity, wheel: Wheel(x: 0, y: 0, radius: r))
                for x in stride(from: part.lowerBound * Double(w) + r * 0.3, through: part.upperBound * Double(w) - r * 0.3, by: 1) {
                    let floor = bottom[max(0, Int(x - r * 0.35))...min(w - 1, Int(x + r * 0.35))].max() ?? 0
                    for lift in [1.0, 0.94, 0.88] {
                        let y = floor - r * lift
                        let tire = ring(x, y, r * 0.86), rim = ring(x, y, r * 0.62)
                        let off = arc.reduce(0) { $0 + abs(bottom[min(w - 1, max(0, Int(x + $1.0 * r)))] - (y + $1.1 * r)) } / Double(arc.count) / r
                        let score = (rim.mean - tire.mean) / 40 - tire.spread / 40 - off * 2.5 - tire.mean / 120
                        if score > best.score { best = (score, Wheel(x: x, y: y, radius: r)) }
                    }
                }
                return best
            }
        }
        // Both wheels are nearly the same size.
        var best = (score: -Double.infinity, pair: [Wheel]())
        let right = candidates(0.56...0.95)
        for a in candidates(0.05...0.44) {
            for b in right {
                let score = a.score + b.score - 5 * abs(log(a.wheel.radius / b.wheel.radius))
                if score > best.score { best = (score, [a.wheel, b.wheel]) }
            }
        }
        let s = Double(step)
        return best.pair.map { Wheel(x: $0.x * s + Double(box.x), y: $0.y * s + Double(box.y), radius: $0.radius * s) }
    }

    // MARK: Squishing

    /// Where the columns of a leveled car go. `edges[i]` is the column where column `i` of the squished one starts.
    static func columns(width: Int, wheels: [Wheel], body: Double, scale: Double = 1) -> [Double] {
        positions((0..<width).map { x in
            wheels.reduce(body) { size, wheel in
                // Whole over the wheel, and back to the body's size a little past the wheel arch.
                let t = min(1, max(0, 1 - (abs(Double(x) + 0.5 - wheel.x) / wheel.radius - 1.12) / 0.35))
                return max(size, body + (1 - body) * t * t * (3 - 2 * t))
            }
        }, scale: scale)
    }

    static func rows(height: Int, wheels: [Wheel], roof: Double, scale: Double = 1) -> [Double] {
        let top = wheels.map { $0.y - $0.radius }.min() ?? 0
        return positions((0..<height).map { y in
            let t = min(1, max(0, (top - Double(y)) / (0.25 * Double(height))))
            return 1 + (roof - 1) * t * t * (3 - 2 * t)
        }, scale: scale)
    }

    /// Turns the size of each line into where the lines of the result start.
    private static func positions(_ sizes: [Double], scale: Double) -> [Double] {
        var sums = [0.0]
        for size in sizes { sums.append(sums[sums.count - 1] + size * scale) }
        let count = max(1, Int(sums[sums.count - 1].rounded()))
        var out: [Double] = [], i = 0
        for k in 0...count {
            let at = min(Double(k), sums[sums.count - 1])
            while i < sizes.count - 1, sums[i + 1] < at { i += 1 }
            out.append(Double(i) + (at - sums[i]) / (sums[i + 1] - sums[i]))
        }
        return out
    }

    /// The car with both wheels on one level, cropped, and its wheels' new places.
    public static func leveled(_ car: PixelImage, wheels: [Wheel]) -> (car: PixelImage, wheels: [Wheel]) {
        guard wheels.count == 2 else { return (car, wheels) }
        // The bottoms of the wheels are what stands on the ground.
        let (a, b) = (wheels[0], wheels[1])
        let angle = atan2(b.y + b.radius - a.y - a.radius, b.x - a.x)
        var out = car, moved = wheels
        if abs(angle) > 0.003, abs(angle) < 0.2 {
            let c = cos(angle), s = sin(angle), middleX = Double(car.width) / 2, middleY = Double(car.height) / 2
            let margin = Int((abs(s) * middleX).rounded(.up)) + 2
            out = PixelImage(width: car.width, height: car.height + 2 * margin)
            for y in 0..<out.height {
                for x in 0..<out.width {
                    let dx = Double(x) + 0.5 - middleX, dy = Double(y - margin) + 0.5 - middleY
                    out.pixels[y * out.width + x] = sample(car, middleX + dx * c - dy * s - 0.5, middleY + dx * s + dy * c - 0.5)
                }
            }
            moved = wheels.map {
                let dx = $0.x - middleX, dy = $0.y - middleY
                return Wheel(x: middleX + dx * c + dy * s, y: middleY - dx * s + dy * c + Double(margin), radius: $0.radius)
            }
        }
        out = withoutGround(out, wheels: moved)
        guard let box = out.bounds(minAlpha: 40) else { return (out, moved) }
        return (out.cropped(x: box.x, y: box.y, width: box.width, height: box.height),
                moved.map { Wheel(x: $0.x - Double(box.x), y: $0.y - Double(box.y), radius: $0.radius) })
    }

    /// Takes away ground and shadow that were cut out along with the car: below the sills only the tires stay.
    private static func withoutGround(_ car: PixelImage, wheels: [Wheel]) -> PixelImage {
        var out = car
        let (a, b) = (wheels[0], wheels[1])
        for x in 0..<car.width {
            let share = min(1, max(0, (Double(x) - a.x) / max(1, b.x - a.x)))
            let sill = a.y + a.radius * 0.6 + (b.y + b.radius * 0.6 - a.y - a.radius * 0.6) * share
            for y in max(0, Int(sill))..<max(max(0, Int(sill)), car.height) {
                let inTire = wheels.map { wheel -> Double in
                    let dx = Double(x) + 0.5 - wheel.x, dy = Double(y) + 0.5 - wheel.y
                    return wheel.radius * 1.03 - (dx * dx + dy * dy).squareRoot() + 0.5
                }.max() ?? 0
                let keep = min(1, max(0, max(inTire, sill + 1 - Double(y))))
                let p = out.pixels[y * car.width + x]
                out.pixels[y * car.width + x] = p & 0xFF_FFFF | UInt32(Double(Pixel.alpha(p)) * keep) << 24
            }
        }
        return out
    }

    private static func sample(_ image: PixelImage, _ x: Double, _ y: Double) -> UInt32 {
        let left = Int(x.rounded(.down)), top = Int(y.rounded(.down)), fx = x - Double(left), fy = y - Double(top)
        var a = 0.0, r = 0.0, g = 0.0, b = 0.0
        for (c, d, share) in [(left, top, (1 - fx) * (1 - fy)), (left + 1, top, fx * (1 - fy)), (left, top + 1, (1 - fx) * fy), (left + 1, top + 1, fx * fy)]
        where c >= 0 && d >= 0 && c < image.width && d < image.height {
            let p = image.pixels[d * image.width + c], solid = share * Double(Pixel.alpha(p))
            a += solid
            r += solid * Double(Pixel.red(p))
            g += solid * Double(Pixel.green(p))
            b += solid * Double(Pixel.blue(p))
        }
        return a < 0.5 ? 0 : Pixel.make(Pixel.byte(a), Pixel.byte(r / a), Pixel.byte(g / a), Pixel.byte(b / a))
    }

    /// The picture on new lines: each pixel of the result is the average of the part it covers.
    static func resampled(_ image: PixelImage, columns: [Double], rows: [Double]) -> PixelImage {
        let w = columns.count - 1, h = rows.count - 1
        /// Which lines a new one is made of, and how much of each.
        func parts(_ edges: [Double], _ limit: Int) -> [[(Int, Float)]] {
            (0..<edges.count - 1).map { i in
                // At least a whole pixel wide, so an enlarged picture is smooth.
                let middle = (edges[i] + edges[i + 1]) / 2, half = max(1, edges[i + 1] - edges[i]) / 2
                let from = max(0, middle - half), to = min(Double(limit), middle + half)
                return (Int(from)..<max(Int(from) + 1, min(limit, Int(to.rounded(.up))))).compactMap { line in
                    let share = min(to, Double(line + 1)) - max(from, Double(line))
                    return share > 0 && line < limit ? (line, Float(share / (to - from))) : nil
                }
            }
        }
        let across = parts(columns, image.width), down = parts(rows, image.height)
        // First to the new columns, multiplied by the alpha, then to the new rows.
        var narrow = [Float](repeating: 0, count: w * image.height * 4)
        for y in 0..<image.height {
            for x in 0..<w {
                var a: Float = 0, r: Float = 0, g: Float = 0, b: Float = 0
                for (line, share) in across[x] {
                    let p = image.pixels[y * image.width + line], solid = share * Float(Pixel.alpha(p))
                    a += solid
                    r += solid * Float(Pixel.red(p))
                    g += solid * Float(Pixel.green(p))
                    b += solid * Float(Pixel.blue(p))
                }
                let at = (y * w + x) * 4
                narrow[at] = a
                narrow[at + 1] = r
                narrow[at + 2] = g
                narrow[at + 3] = b
            }
        }
        var out = PixelImage(width: w, height: h)
        for y in 0..<h {
            for x in 0..<w {
                var a: Float = 0, r: Float = 0, g: Float = 0, b: Float = 0
                for (line, share) in down[y] {
                    let at = (line * w + x) * 4
                    a += share * narrow[at]
                    r += share * narrow[at + 1]
                    g += share * narrow[at + 2]
                    b += share * narrow[at + 3]
                }
                guard a >= 0.5 else { continue }
                out.pixels[y * w + x] = Pixel.make(Pixel.byte(Double(a)), Pixel.byte(Double(r / a)), Pixel.byte(Double(g / a)), Pixel.byte(Double(b / a)))
            }
        }
        return out
    }

    // MARK: Garage picture

    /// Every cut-out picture in the Garage has this size, with a car up to `carWidth` wide in the
    /// middle on tires at `floor`.
    public static let canvas = (width: 800, height: 500)
    static let carWidth = 640.0
    static let floor = 440

    /// The chibi car as the Garage shows it, on its own soft shadow. `car` and `wheels` come from `leveled`.
    public static func picture(_ car: PixelImage, wheels: [Wheel], strength: Strength) -> PixelImage {
        let length = Double(columns(width: car.width, wheels: wheels, body: strength.body).count - 1)
        let tall = Double(rows(height: car.height, wheels: wheels, roof: strength.roof).count - 1)
        let scale = min(carWidth / length, Double(floor - 10) / tall)
        return onCanvas(resampled(
            car, columns: columns(width: car.width, wheels: wheels, body: strength.body, scale: scale),
            rows: rows(height: car.height, wheels: wheels, roof: strength.roof, scale: scale)
        ), addsShadow: true)
    }

    /// A finished cut-out, such as a chibi render with a shadow of its own, as the Garage shows it.
    public static func picture(ofFinished car: PixelImage) -> PixelImage {
        // Shadows are never this solid, so this is the car alone.
        guard let box = car.bounds(minAlpha: 200) else { return PixelImage(width: canvas.width, height: canvas.height) }
        let scale = min(carWidth / Double(box.width), Double(floor - 10) / Double(box.height))
        // Lines for the whole canvas, of which the car's own box gets the middle. Lines outside the picture are cut below.
        func lines(_ limit: Int) -> [Double] { positions([Double](repeating: 1, count: limit), scale: scale) }
        let small = resampled(car, columns: lines(car.width), rows: lines(car.height))
        let left = Int((Double(box.x) + Double(box.width) / 2) * scale), bottom = Int(Double(box.y + box.height) * scale)
        return placed(small, x: canvas.width / 2 - left, y: floor - bottom)
    }

    private static func onCanvas(_ car: PixelImage, addsShadow: Bool) -> PixelImage {
        let x = (canvas.width - car.width) / 2
        var under = PixelImage(width: canvas.width, height: canvas.height)
        if addsShadow {
            // Darkest right under the car, and gone a little below the tires and past the bumpers.
            let middle = Double(canvas.width) / 2, half = Double(car.width) / 2 * 1.04
            for row in floor - 34..<floor + 18 {
                let up = (Double(row) + 0.5 - Double(floor - 6)) / (row < floor - 6 ? 28 : 24)
                for column in 0..<canvas.width {
                    let along = (Double(column) + 0.5 - middle) / half
                    let away = max(0, 1 - up * up) * max(0, 1 - pow(abs(along), 5))
                    let dark = 0.62 * away * away * (3 - 2 * away)
                    if dark > 0.004 { under.pixels[row * canvas.width + column] = Pixel.make(Pixel.byte(dark * 255), 0, 0, 0) }
                }
            }
        }
        return placed(car, x: x, y: floor - car.height, on: under)
    }

    private static func placed(_ car: PixelImage, x: Int, y: Int, on under: PixelImage? = nil) -> PixelImage {
        var out = under ?? PixelImage(width: canvas.width, height: canvas.height)
        for row in max(0, y)..<max(max(0, y), min(out.height, y + car.height)) {
            for column in max(0, x)..<max(max(0, x), min(out.width, x + car.width)) {
                let top = car.pixels[(row - y) * car.width + column - x], at = row * out.width + column
                out.pixels[at] = over(top, out.pixels[at])
            }
        }
        return out
    }

    private static func over(_ top: UInt32, _ bottom: UInt32) -> UInt32 {
        let a = Double(Pixel.alpha(top)) / 255, b = Double(Pixel.alpha(bottom)) / 255 * (1 - a), sum = a + b
        guard sum > 0 else { return 0 }
        func mix(_ part: (UInt32) -> Int) -> Int { Pixel.byte((Double(part(top)) * a + Double(part(bottom)) * b) / sum) }
        return Pixel.make(Pixel.byte(sum * 255), mix(Pixel.red), mix(Pixel.green), mix(Pixel.blue))
    }

    /// A guess at which way a car seen from the side faces: it is higher over its rear wheel, where the
    /// cabin ends, than over the front one, where the hood is.
    public static func facesRight(_ car: PixelImage, wheels: [Wheel]) -> Bool {
        guard wheels.count == 2 else { return false }
        let tops = columnEnds(car).map { $0?.top }
        func height(over wheel: Wheel) -> Double {
            let near = tops.indices.filter { abs(Double($0) - wheel.x) <= wheel.radius * 1.2 }.compactMap { tops[$0] }
            return near.isEmpty ? 0 : Double(car.height) - Double(near.reduce(0, +)) / Double(near.count)
        }
        let sides = wheels.sorted { $0.x < $1.x }.map(height)
        return sides[0] > sides[1]
    }

    /// The first and last solid pixel of every column.
    private static func columnEnds(_ car: PixelImage) -> [(top: Int, bottom: Int)?] {
        (0..<car.width).map { x in
            let solid = (0..<car.height).filter { Pixel.alpha(car.pixels[$0 * car.width + x]) >= 128 }
            return solid.first.flatMap { top in solid.last.map { (top, $0 + 1) } }
        }
    }

    // MARK: Animation

    /// The line around a car, in shares of its width and height: along the top and back along the bottom.
    public static func outline(_ car: PixelImage) -> [(x: Double, y: Double)] {
        let ends = columnEnds(car).enumerated().compactMap { x, end in end.map { (x: x, end: $0) } }
        guard let last = ends.last else { return [] }
        let some = ends.filter { ($0.x - ends[0].x) % 4 == 0 && $0.x != last.x } + [last]
        let w = Double(car.width), h = Double(car.height)
        return some.map { ((Double($0.x) + 0.5) / w, Double($0.end.top) / h) } + some.reversed().map { ((Double($0.x) + 0.5) / w, Double($0.end.bottom) / h) }
    }

    /// Narrow upright slices of a leveled car, each with where it is before and after the squish, in
    /// shares of the car's width before it. For showing the squish without drawing every step of it.
    public static func slices(_ car: PixelImage, wheels: [Wheel], strength: Strength, count: Int = 60) -> [(from: ClosedRange<Double>, to: ClosedRange<Double>)] {
        let w = Double(car.width)
        let edges = columns(width: car.width, wheels: wheels, body: strength.body)
        /// Where a column of the car ends up.
        func after(_ x: Double) -> Double {
            guard let i = edges.firstIndex(where: { $0 >= x }), i > 0 else { return 0 }
            return Double(i - 1) + (x - edges[i - 1]) / max(1e-9, edges[i] - edges[i - 1])
        }
        return (0..<count).map { i in
            let a = w * Double(i) / Double(count), b = w * Double(i + 1) / Double(count)
            return (a / w...b / w, after(a) / w...max(after(a), i == count - 1 ? Double(edges.count - 1) : after(b)) / w)
        }
    }
}
