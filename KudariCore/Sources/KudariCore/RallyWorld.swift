import Foundation

/// The Rally map's 3D world, as in the Android app: pines on open ground, fences and guard rails
/// along the roads, houses, and a checkered arch at the finish.
///
/// MapLibre can only raise flat shapes straight up, so everything is built from stacked blocks.
public enum RallyWorld {
    public struct Spot: Hashable {
        public let lat: Double
        public let lng: Double

        public init(lat: Double, lng: Double) {
            self.lat = lat
            self.lng = lng
        }
    }

    /// Blocks of the same color between the same two heights, in meters. The map draws one of
    /// these about as fast as a single block.
    public struct Blocks: Equatable {
        public let color: String
        public let base: Double
        public let height: Double
        /// The closed outline of each block.
        public var rings: [[Spot]]
    }

    public struct Road {
        public let points: [Spot]
        public let kind: String

        public init(points: [Spot], kind: String) {
            self.points = points
            self.kind = kind
        }
    }

    /// How much is built, so that an iPhone 6s keeps up.
    public struct Budget {
        public var treeRadius = 330.0
        public var trees = 260
        public var fenceRadius = 200.0
        public var fencePieces = 600
        public var houseRadius = 300.0
        public var houses = 110

        public init() {}
    }

    public static let roadKinds: Set<String> = ["motorway", "trunk", "primary", "secondary", "tertiary", "minor", "service", "track"]

    /// How wide the Rally map draws a road, in meters.
    public static func roadWidth(_ kind: String) -> Double {
        switch kind {
        case "motorway": return 16
        case "trunk", "primary": return 12
        case "secondary", "tertiary": return 9
        case "minor": return 6.5
        default: return 4.5
        }
    }

    /// The style's road widths are right at this latitude, and a little off elsewhere.
    static let styleCosLat = 0.82
    static func drawnWidthScale(_ lat: Double) -> Double { cos(Geo.radians(lat)) / styleCosLat }

    // MARK: Geometry

    private struct Point {
        var x: Double
        var y: Double
        func distance(to p: Point) -> Double { hypot(p.x - x, p.y - y) }
    }

    /// Meters east and north of a place, right enough over a few kilometers.
    private struct Frame {
        let origin: Spot
        let metersPerLng: Double

        init(_ origin: Spot) {
            self.origin = origin
            metersPerLng = 111_320 * cos(Geo.radians(origin.lat))
        }

        func point(_ s: Spot) -> Point { Point(x: (s.lng - origin.lng) * metersPerLng, y: (s.lat - origin.lat) * 110_540) }
        func spot(_ p: Point) -> Spot { Spot(lat: origin.lat + p.y / 110_540, lng: origin.lng + p.x / metersPerLng) }
    }

    private struct Segment {
        let a: Point
        let b: Point
        let halfWidth: Double
        let kind: String
        var length: Double { a.distance(to: b) }

        func distance(to p: Point) -> Double { RallyWorld.distance(p, a, b) }
    }

    private static func distance(_ p: Point, _ a: Point, _ b: Point) -> Double {
        let vx = b.x - a.x, vy = b.y - a.y
        let squared = vx * vx + vy * vy
        let t = squared <= 1e-9 ? 0 : min(1, max(0, ((p.x - a.x) * vx + (p.y - a.y) * vy) / squared))
        return hypot(p.x - (a.x + t * vx), p.y - (a.y + t * vy))
    }

    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    /// Road pieces sorted into squares of ground, so the nearest one is found quickly.
    private struct RoadIndex {
        static let size = 40.0
        let segments: [Segment]
        private var cells: [Cell: [Int]] = [:]

        init(_ segments: [Segment]) {
            self.segments = segments
            func cell(_ v: Double) -> Int { Int((v / RoadIndex.size).rounded(.down)) }
            for (i, s) in segments.enumerated() {
                for x in cell(min(s.a.x, s.b.x) - s.halfWidth)...cell(max(s.a.x, s.b.x) + s.halfWidth) {
                    for y in cell(min(s.a.y, s.b.y) - s.halfWidth)...cell(max(s.a.y, s.b.y) + s.halfWidth) {
                        cells[Cell(x: x, y: y), default: []].append(i)
                    }
                }
            }
        }

        /// Whether a point is within `margin` meters of the edge of a road other than `skip`.
        func isNear(_ p: Point, margin: Double, skip: Int = -1) -> Bool {
            let x = Int((p.x / RoadIndex.size).rounded(.down)), y = Int((p.y / RoadIndex.size).rounded(.down))
            for dx in -1...1 {
                for dy in -1...1 {
                    for i in cells[Cell(x: x + dx, y: y + dy)] ?? [] where i != skip {
                        if segments[i].distance(to: p) < segments[i].halfWidth + margin { return true }
                    }
                }
            }
            return false
        }
    }

    /// A building or water, where no tree grows.
    private struct Area {
        let ring: [Point]
        let low: Point
        let high: Point
        private static let margin = 2.5

        init?(_ outline: [Spot], _ frame: Frame) {
            var ring = outline.map(frame.point)
            if let first = ring.first, let last = ring.last, ring.count > 1, first.distance(to: last) < 0.01 { ring.removeLast() }
            guard ring.count >= 3 else { return nil }
            self.ring = ring
            low = Point(x: ring.map { $0.x }.min() ?? 0, y: ring.map { $0.y }.min() ?? 0)
            high = Point(x: ring.map { $0.x }.max() ?? 0, y: ring.map { $0.y }.max() ?? 0)
        }

        func blocks(_ p: Point) -> Bool {
            guard p.x > low.x - Area.margin, p.x < high.x + Area.margin, p.y > low.y - Area.margin, p.y < high.y + Area.margin else { return false }
            var isInside = false
            var last = ring[ring.count - 1]
            for q in ring {
                if RallyWorld.distance(p, last, q) < Area.margin { return true }
                if (q.y > p.y) != (last.y > p.y), p.x < (last.x - q.x) * (p.y - q.y) / (last.y - q.y) + q.x { isInside.toggle() }
                last = q
            }
            return isInside
        }
    }

    /// The same number from 0 to 1 for the same spot, so each spot always grows the same tree.
    private static func chance(_ a: Int, _ b: Int, _ salt: UInt64) -> Double {
        var h = (UInt64(bitPattern: Int64(a)) &* 0x9E37_79B9_7F4A_7C15) ^ (UInt64(bitPattern: Int64(b)) &* 0xC2B2_AE3D_27D4_EB4F) ^ salt
        h = (h ^ (h >> 31)) &* 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 29)) &* 0x94D0_49BB_1331_11EB
        h ^= h >> 32
        return Double(h >> 11) / Double(UInt64(1) << 53)
    }

    /// Rounded, so that many blocks share their heights and are drawn together.
    private static func rounded(_ v: Double, to step: Double) -> Double { (v / step).rounded() * step }

    private struct Builder {
        private struct Key: Hashable {
            let color: String
            let base: Double
            let height: Double
        }

        let frame: Frame
        private var places: [Key: Int] = [:]
        private(set) var blocks: [Blocks] = []

        init(_ frame: Frame) { self.frame = frame }

        /// `ring` goes around once, without repeating its first point.
        mutating func add(_ ring: [Point], _ base: Double, _ height: Double, _ color: String) {
            var spots = ring.map(frame.spot)
            spots.append(spots[0])
            let key = Key(color: color, base: rounded(base, to: 0.01), height: rounded(height, to: 0.01))
            if let i = places[key] {
                blocks[i].rings.append(spots)
            } else {
                places[key] = blocks.count
                blocks.append(Blocks(color: color, base: key.base, height: key.height, rings: [spots]))
            }
        }
    }

    // MARK: Scenery

    /// Trees, fences and houses around a place. `water` and `buildings` are outlines.
    public static func scenery(roads: [Road], buildings: [[Spot]], water: [[Spot]], around center: Spot, budget: Budget = Budget()) -> [Blocks] {
        // The frame starts at a rounded place, so trees stay where they are while the car moves.
        let frame = Frame(Spot(lat: (center.lat * 20).rounded(.down) / 20, lng: (center.lng * 20).rounded(.down) / 20))
        let here = frame.point(center)
        let scale = drawnWidthScale(center.lat)
        let reach = max(budget.treeRadius, budget.fenceRadius) + 30

        var segments: [Segment] = []
        for road in roads where roadKinds.contains(road.kind) && road.points.count >= 2 {
            let points = road.points.map(frame.point)
            for (a, b) in zip(points, points.dropFirst()) {
                let s = Segment(a: a, b: b, halfWidth: roadWidth(road.kind) * scale / 2, kind: road.kind)
                if s.length >= 0.5, s.distance(to: here) < reach { segments.append(s) }
            }
        }
        let index = RoadIndex(segments)
        let homes = buildings.compactMap { Area($0, frame) }
        var builder = Builder(frame)
        addFences(&builder, index, here, budget)
        addHouses(&builder, homes, here, budget)
        addTrees(&builder, index, homes + water.compactMap { Area($0, frame) }, here, budget)
        return builder.blocks
    }

    private static let treeCell = 15.0
    private static let treeShades = ["#1F3D1E", "#244522", "#2A4F26", "#1B361C", "#305628"]
    static let trunk = "#4A3424"

    private static func addTrees(_ builder: inout Builder, _ index: RoadIndex, _ areas: [Area], _ here: Point, _ budget: Budget) {
        guard budget.trees > 0, budget.treeRadius > 0 else { return }
        struct Tree {
            let at: Point
            let distance: Double
            let size: Double
            let shade: String
        }
        let near = areas.filter {
            $0.low.x < here.x + budget.treeRadius && $0.high.x > here.x - budget.treeRadius
                && $0.low.y < here.y + budget.treeRadius && $0.high.y > here.y - budget.treeRadius
        }
        func cell(_ v: Double) -> Int { Int((v / treeCell).rounded(.down)) }
        var trees: [Tree] = []
        for x in cell(here.x - budget.treeRadius)...cell(here.x + budget.treeRadius) {
            for y in cell(here.y - budget.treeRadius)...cell(here.y + budget.treeRadius) {
                // Dense patches of forest, and open meadows.
                let isForest = chance(x / 6, y / 6, 7) > 0.45
                guard chance(x, y, 1) <= (isForest ? 0.85 : 0.25) else { continue }
                let at = Point(x: (Double(x) + 0.15 + 0.7 * chance(x, y, 2)) * treeCell, y: (Double(y) + 0.15 + 0.7 * chance(x, y, 3)) * treeCell)
                let distance = at.distance(to: here)
                guard distance <= budget.treeRadius, !index.isNear(at, margin: 4.5), !near.contains(where: { $0.blocks(at) }) else { continue }
                trees.append(Tree(
                    at: at, distance: distance, size: rounded(0.75 + 0.55 * chance(x, y, 4), to: 0.15),
                    shade: treeShades[min(treeShades.count - 1, Int(chance(x, y, 5) * Double(treeShades.count)))]
                ))
            }
        }
        for tree in trees.sorted(by: { $0.distance < $1.distance }).prefix(budget.trees) {
            let s = tree.size
            builder.add(polygon(tree.at, 0.32 * s, 5, 0), 0, 2 * s, trunk)
            // Shrinking tiers look like a conifer from the tilted camera.
            builder.add(polygon(tree.at, 2.7 * s, 7, 0.3), 1.6 * s, 4.4 * s, tree.shade)
            builder.add(polygon(tree.at, 2 * s, 6, 0.9), 4 * s, 6.8 * s, tree.shade)
            builder.add(polygon(tree.at, 1.25 * s, 6, 0.2), 6.4 * s, 9 * s, tree.shade)
            builder.add(polygon(tree.at, 0.5 * s, 4, 0.6), 8.6 * s, 10.6 * s, tree.shade)
        }
    }

    private static func polygon(_ at: Point, _ radius: Double, _ sides: Int, _ turn: Double) -> [Point] {
        (0..<sides).map { i in
            let angle = turn + 2 * .pi * Double(i) / Double(sides)
            return Point(x: at.x + radius * cos(angle), y: at.y + radius * sin(angle))
        }
    }

    private static let postSpacing = 3.6
    static let woodPost = "#6A4E33"

    private static func addFences(_ builder: inout Builder, _ index: RoadIndex, _ here: Point, _ budget: Budget) {
        guard budget.fencePieces > 0, budget.fenceRadius > 0 else { return }
        struct Piece {
            let a: Point
            let b: Point
            let distance: Double
            let isSteel: Bool
        }
        var pieces: [Piece] = []
        for (i, s) in index.segments.enumerated() where s.distance(to: here) < budget.fenceRadius + 20 {
            let length = s.length
            let along = Point(x: (s.b.x - s.a.x) / length, y: (s.b.y - s.a.y) / length)
            let isSteel = ["motorway", "trunk", "primary"].contains(s.kind)
            let count = max(1, Int(length / postSpacing))
            let step = length / Double(count)
            for side in [-1.0, 1] {
                let offset = (s.halfWidth + 1.4) * side
                func point(_ k: Int) -> Point {
                    let t = Double(k) * step
                    return Point(x: s.a.x + along.x * t - along.y * offset, y: s.a.y + along.y * t + along.x * offset)
                }
                for k in 0..<count {
                    let a = point(k), b = point(k + 1)
                    let distance = Point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2).distance(to: here)
                    // Gaps where another road comes in.
                    guard distance <= budget.fenceRadius, !index.isNear(a, margin: 0.8, skip: i), !index.isNear(b, margin: 0.8, skip: i) else { continue }
                    pieces.append(Piece(a: a, b: b, distance: distance, isSteel: isSteel))
                }
            }
        }
        for piece in pieces.sorted(by: { $0.distance < $1.distance }).prefix(budget.fencePieces) {
            if piece.isSteel {
                builder.add(strip(piece.a, piece.b, 0.10), 0.48, 0.78, "#B9C0C7")
                builder.add(square(piece.a, 0.14), 0, 0.82, "#7C858F")
            } else {
                builder.add(strip(piece.a, piece.b, 0.09), 0.42, 0.56, "#8B6B47")
                builder.add(strip(piece.a, piece.b, 0.09), 0.86, 1, "#8B6B47")
                builder.add(square(piece.a, 0.13), 0, 1.12, woodPost)
            }
        }
    }

    private static func strip(_ a: Point, _ b: Point, _ half: Double) -> [Point] {
        let length = max(1e-6, a.distance(to: b))
        let nx = -(b.y - a.y) / length * half, ny = (b.x - a.x) / length * half
        func beside(_ p: Point, _ side: Double) -> Point { Point(x: p.x + nx * side, y: p.y + ny * side) }
        return [beside(a, 1), beside(b, 1), beside(b, -1), beside(a, -1)]
    }

    private static func square(_ at: Point, _ half: Double) -> [Point] {
        let west = at.x - half, east = at.x + half, south = at.y - half, north = at.y + half
        return [Point(x: west, y: south), Point(x: east, y: south), Point(x: east, y: north), Point(x: west, y: north)]
    }

    // MARK: Houses

    private static let walls = ["#7A5233", "#8F633F", "#9E2B25", "#E6DFD2", "#D6C39C", "#8B8782", "#56704A"]
    private static let roofs = ["#3A2E29", "#5B2C21", "#2E3A41", "#4A5937", "#6A4A2D", "#7A7A78"]

    private static func pick(_ list: [String], _ share: Double) -> String { list[min(list.count - 1, max(0, Int(share * Double(list.count))))] }

    private static func addHouses(_ builder: inout Builder, _ homes: [Area], _ here: Point, _ budget: Budget) {
        var seen: Set<Cell> = []
        var found: [(area: Area, middle: Point, distance: Double)] = []
        for home in homes {
            let count = Double(home.ring.count)
            let middle = Point(x: home.ring.reduce(0) { $0 + $1.x } / count, y: home.ring.reduce(0) { $0 + $1.y } / count)
            let distance = middle.distance(to: here)
            // Map tiles next to each other repeat buildings.
            guard distance <= budget.houseRadius, seen.insert(Cell(x: Int((middle.x * 2).rounded()), y: Int((middle.y * 2).rounded()))).inserted else { continue }
            found.append((home, middle, distance))
        }
        for home in found.sorted(by: { $0.distance < $1.distance }).prefix(budget.houses) { addHouse(&builder, home.area.ring, home.middle) }
    }

    private static func addHouse(_ builder: inout Builder, _ ring: [Point], _ middle: Point) {
        // Lined up with the longest wall.
        var longest = -1.0, along = Point(x: 1, y: 0), twiceArea = 0.0
        for (i, a) in ring.enumerated() {
            let b = ring[(i + 1) % ring.count]
            twiceArea += a.x * b.y - b.x * a.y
            let length = a.distance(to: b)
            if length > longest {
                longest = length
                along = Point(x: (b.x - a.x) / max(1e-6, length), y: (b.y - a.y) / max(1e-6, length))
            }
        }
        func size(_ v: [Double]) -> Double { (v.max() ?? 0) - (v.min() ?? 0) }
        var us = ring.map { ($0.x - middle.x) * along.x + ($0.y - middle.y) * along.y }
        var vs = ring.map { -($0.x - middle.x) * along.y + ($0.y - middle.y) * along.x }
        if size(vs) > size(us) {
            // u is always the long side.
            along = Point(x: -along.y, y: along.x)
            (us, vs) = (vs, us.map { -$0 })
        }
        let u0 = us.min() ?? 0, u1 = us.max() ?? 0, v0 = vs.min() ?? 0, v1 = vs.max() ?? 0
        let length = u1 - u0, depth = v1 - v0, box = length * depth, area = abs(twiceArea) / 2
        guard box >= 4, depth > 0.5 else { return }
        func rect(_ a0: Double, _ a1: Double, _ b0: Double, _ b1: Double) -> [Point] {
            func corner(_ u: Double, _ v: Double) -> Point {
                Point(x: middle.x + u * along.x - v * along.y, y: middle.y + u * along.y + v * along.x)
            }
            return [corner(a0, b0), corner(a1, b0), corner(a1, b1), corner(a0, b1)]
        }
        let x = Int(middle.x.rounded()), y = Int(middle.y.rounded())

        guard area / box > 0.78 else {
            // An odd shape keeps its outline, a little smaller, under a flat roof.
            let share = min(1, max(0.6, 1 - 1.1 / max(2, min(length, depth))))
            let outline = ring.map { Point(x: middle.x + ($0.x - middle.x) * share, y: middle.y + ($0.y - middle.y) * share) }
            let seed = chance(x, y, 21)
            let wall = rounded(area > 650 ? 5.5 + seed * 3 : 3 + seed * 2, to: 0.5)
            builder.add(outline, 0, wall, pick(walls, seed))
            builder.add(outline, wall, wall + 0.45, pick(roofs, chance(x, y, 22)))
            return
        }

        // Long rows become houses next to each other.
        let units = length >= 16 && length / depth >= 1.9 ? min(14, max(2, Int((length / 9).rounded()))) : 1
        let inset = 0.55, unit = length / Double(units)
        for k in 0..<units {
            let a0 = u0 + Double(k) * unit + inset, a1 = u0 + Double(k + 1) * unit - inset
            let b0 = v0 + inset, b1 = v1 - inset
            guard a1 - a0 >= 1.5, b1 - b0 >= 1.5 else { continue }
            let seed = chance(x * 31 + k, y, 21)
            let isBig = (a1 - a0) * (b1 - b0) > 650
            let wall = rounded(isBig ? 5.5 + seed * 2.5 : 2.8 + seed * 1.8, to: 0.5)
            let roof = pick(roofs, chance(x * 31 + k, y, 22))
            builder.add(rect(a0, a1, b0, b1), 0, wall, isBig ? (seed < 0.5 ? "#8A3A2A" : "#7B5A3C") : pick(walls, seed))
            // The roof: slabs that get narrower toward the ridge, along the longer side.
            let alongU = a1 - a0 >= b1 - b0
            let span = alongU ? b1 - b0 : a1 - a0
            let steps = 3
            let rise = rounded(min(4, max(0.8, span * (isBig ? 0.18 : 0.42))) / Double(steps), to: 0.1)
            for step in 0..<steps {
                let half = span / 2 * (1 - Double(step) / Double(steps)) + (step == 0 ? 0.3 : 0)
                let slab = alongU
                    ? rect(a0 - 0.3, a1 + 0.3, (b0 + b1) / 2 - half, (b0 + b1) / 2 + half)
                    : rect((a0 + a1) / 2 - half, (a0 + a1) / 2 + half, b0 - 0.3, b1 + 0.3)
                let base = wall + Double(step) * rise
                builder.add(slab, base, base + rise, roof)
            }
        }
    }

    // MARK: Finish

    /// An arch over the road where the route ends, facing the way it arrives.
    public static func finishArch(at end: Spot, heading: Double, roadWidth: Double = 9) -> [Blocks] {
        var builder = Builder(Frame(end))
        let angle = Geo.radians(heading)
        let forward = Point(x: sin(angle), y: cos(angle)), across = Point(x: cos(angle), y: -sin(angle))
        let half = max(5, roadWidth / 2 + 2), top = 7.4, bannerBase = 5.6, bannerMiddle = 6.5
        func box(_ offset: Double, _ along: Double, _ wide: Double, _ base: Double, _ height: Double, _ color: String) {
            func corner(_ f: Double, _ side: Double) -> Point {
                Point(x: forward.x * f + across.x * (offset + side), y: forward.y * f + across.y * (offset + side))
            }
            builder.add([corner(along, wide), corner(along, -wide), corner(-along, -wide), corner(-along, wide)], base, height, color)
        }
        for side in [-1.0, 1] {
            for band in 0..<6 {
                box((half + 0.6) * side, 0.6, 0.6, top * Double(band) / 6, top * Double(band + 1) / 6, band % 2 == 0 ? "#D7261E" : "#F4F4F4")
            }
        }
        let columns = max(8, Int(half * 2))
        let width = (half * 2 + 1.2) / Double(columns)
        for column in 0..<columns {
            let offset = -half - 0.6 + width * (Double(column) + 0.5)
            box(offset, 0.35, width / 2, bannerBase, bannerMiddle, column % 2 == 0 ? "#111111" : "#FAFAFA")
            box(offset, 0.35, width / 2, bannerMiddle, top, column % 2 == 0 ? "#FAFAFA" : "#111111")
        }
        return builder.blocks
    }

    /// The arch at the end of a route.
    public static func finishArch(of route: [GeoPoint]) -> [Blocks] {
        guard let end = route.last, let before = route.last(where: { Geo.haversineMeters($0.lat, $0.lng, end.lat, end.lng) > 8 }) else { return [] }
        return finishArch(at: Spot(lat: end.lat, lng: end.lng), heading: Geo.bearing(before.lat, before.lng, end.lat, end.lng))
    }
}
