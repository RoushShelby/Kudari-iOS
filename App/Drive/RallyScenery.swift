import KudariCore
import MapLibre
import UIKit

/// Fills the Rally map with trees, fences, houses and the finish arch around the car. The shapes are
/// worked out in the background from the map tiles that are already loaded.
final class RallyScenery {
    private static let minZoom = 14.9
    /// New scenery after this many meters. It reaches much further than that.
    private static let rebuildMeters = 80.0
    /// While parked, a few more tries for tiles that were still loading.
    private static let retryMs = 5_000.0
    private static let retries = 3

    private let queue = DispatchQueue(label: "com.kudari.rally", qos: .utility)
    private var isBuilding = false
    private var builtAt: RallyWorld.Spot?
    private var builtMs = 0.0
    private var retriesHere = 0
    /// Counts the styles, so that scenery made for an old one is dropped.
    private var generation = 0

    /// Call when a style has loaded, which starts out empty.
    func styleLoaded(_ style: MLNStyle, route: Route?) {
        generation += 1
        builtAt = nil
        isBuilding = false
        showFinish(of: route, on: style)
    }

    func showFinish(of route: Route?, on style: MLNStyle?) {
        guard let source = style?.source(withIdentifier: "rally-finish") as? MLNShapeSource else { return }
        source.shape = RallyScenery.shape(RallyWorld.finishArch(of: route?.points ?? []))
    }

    /// Call about once a second. Does nothing unless the car has moved on.
    func update(_ map: MLNMapView, around center: CLLocationCoordinate2D, nowMs: Double) {
        guard !isBuilding, map.zoomLevel >= RallyScenery.minZoom, let style = map.style,
              let scenery = style.source(withIdentifier: "rally-scenery") as? MLNShapeSource,
              let tiles = style.source(withIdentifier: "openmaptiles") as? MLNVectorTileSource else { return }
        let here = RallyWorld.Spot(lat: center.latitude, lng: center.longitude)
        if let last = builtAt, Geo.haversineMeters(last.lat, last.lng, here.lat, here.lng) < RallyScenery.rebuildMeters {
            guard retriesHere < RallyScenery.retries, nowMs - builtMs >= RallyScenery.retryMs else { return }
            retriesHere += 1
        } else {
            retriesHere = 0
        }
        isBuilding = true
        builtAt = here
        builtMs = nowMs
        // Only this question to the map has to be asked on the main thread.
        let roads = tiles.features(sourceLayerIdentifiers: ["transportation"], predicate: nil)
        let buildings = tiles.features(sourceLayerIdentifiers: ["building"], predicate: nil)
        let water = tiles.features(sourceLayerIdentifiers: ["water"], predicate: nil)
        let mine = generation
        queue.async { [weak self] in
            let blocks = RallyWorld.scenery(
                roads: RallyScenery.roads(roads, near: here),
                buildings: RallyScenery.outlines(buildings, near: here),
                water: RallyScenery.outlines(water, near: here),
                around: here
            )
            let shape = RallyScenery.shape(blocks)
            DispatchQueue.main.async {
                guard let self = self, self.generation == mine else { return }
                self.isBuilding = false
                scenery.shape = shape
            }
        }
    }

    // MARK: To and from the map

    private static let reachDegrees = 500 / 111_000.0

    private static func isNear(_ ring: [RallyWorld.Spot], _ here: RallyWorld.Spot) -> Bool {
        guard let first = ring.first else { return false }
        var (south, north, west, east) = (first.lat, first.lat, first.lng, first.lng)
        for s in ring {
            south = min(south, s.lat)
            north = max(north, s.lat)
            west = min(west, s.lng)
            east = max(east, s.lng)
        }
        let wide = reachDegrees / max(0.1, cos(here.lat * .pi / 180))
        return north > here.lat - reachDegrees && south < here.lat + reachDegrees && east > here.lng - wide && west < here.lng + wide
    }

    private static func spots(_ shape: MLNMultiPoint) -> [RallyWorld.Spot] {
        UnsafeBufferPointer(start: shape.coordinates, count: Int(shape.pointCount)).map { RallyWorld.Spot(lat: $0.latitude, lng: $0.longitude) }
    }

    private static func roads(_ features: [MLNFeature], near here: RallyWorld.Spot) -> [RallyWorld.Road] {
        struct Key: Hashable {
            let first: RallyWorld.Spot
            let last: RallyWorld.Spot
            let count: Int
        }
        var seen: Set<Key> = []
        var roads: [RallyWorld.Road] = []
        for feature in features {
            guard let kind = feature.attribute(forKey: "class") as? String, RallyWorld.roadKinds.contains(kind),
                  feature.attribute(forKey: "brunnel") as? String != "tunnel" else { continue }
            let lines = (feature as? MLNMultiPolyline)?.polylines ?? (feature as? MLNPolyline).map { [$0] } ?? []
            for points in lines.map(spots) where isNear(points, here) {
                // Map tiles next to each other repeat roads.
                guard let first = points.first, let last = points.last,
                      seen.insert(Key(first: first, last: last, count: points.count)).inserted else { continue }
                roads.append(RallyWorld.Road(points: points, kind: kind))
            }
        }
        return roads
    }

    private static func outlines(_ features: [MLNFeature], near here: RallyWorld.Spot) -> [[RallyWorld.Spot]] {
        features.flatMap { feature -> [[RallyWorld.Spot]] in
            let shapes = (feature as? MLNMultiPolygon)?.polygons ?? (feature as? MLNPolygon).map { [$0] } ?? []
            return shapes.map(spots).filter { isNear($0, here) }
        }
    }

    private static func shape(_ blocks: [RallyWorld.Blocks]) -> MLNShape {
        MLNShapeCollectionFeature(shapes: blocks.map { block -> MLNShape & MLNFeature in
            let polygons = block.rings.map { ring -> MLNPolygon in
                let corners = ring.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
                return MLNPolygon(coordinates: corners, count: UInt(corners.count))
            }
            let feature = MLNMultiPolygonFeature(polygons: polygons)
            feature.attributes = ["color": block.color, "base": block.base, "height": block.height]
            return feature
        })
    }

    // MARK: Ground

    /// Gravel with two worn wheel tracks, and grass. Drawn here, so they repeat without seams.
    static func addPictures(to style: MLNStyle, dark: Bool) {
        style.setImage(dirt(dark), forName: "rally-dirt")
        style.setImage(grass(dark), forName: "rally-grass")
        // Added only now: a ground that is drawn once before its picture is there stays empty for good in MapLibre 6.27.
        guard style.layer(withIdentifier: "rally-ground") == nil, let below = style.layer(withIdentifier: "background") else { return }
        let ground = MLNBackgroundStyleLayer(identifier: "rally-ground")
        ground.backgroundPattern = NSExpression(forConstantValue: "rally-grass")
        style.insertLayer(ground, above: below)
    }

    private static func dirt(_ dark: Bool) -> UIImage {
        let size = CGSize(width: 64, height: 32)
        let base: [CGFloat] = dark ? [104, 86, 62] : [172, 144, 106]
        return picture(size, base, seed: 7) { random, context in
            shade(base, -14).setFill()
            for top in [0.24, 0.62] as [CGFloat] { context.fill(CGRect(x: 0, y: top * size.height, width: size.width, height: size.height * 0.14)) }
            for _ in 0..<220 {
                let radius = CGFloat.random(in: 0.25...0.9, using: &random)
                shade(base, Bool.random(using: &random) ? 30 : -28).withAlphaComponent(0.8).setFill()
                wrapped(size, &random) { context.fillEllipse(in: CGRect(x: $0.x - radius, y: $0.y - radius, width: radius * 2, height: radius * 2)) }
            }
        }
    }

    private static func grass(_ dark: Bool) -> UIImage {
        let size = CGSize(width: 96, height: 96)
        let base: [CGFloat] = dark ? [36, 54, 28] : [104, 136, 64]
        return picture(size, base, seed: 11) { random, context in
            context.setLineWidth(0.8)
            for _ in 0..<900 {
                let length = CGFloat.random(in: 1.2...3.4, using: &random), lean = CGFloat.random(in: -0.8...0.8, using: &random)
                shade(base, Int.random(in: 0..<3, using: &random) == 0 ? -20 : 14).withAlphaComponent(0.7).setStroke()
                wrapped(size, &random) {
                    context.move(to: $0)
                    context.addLine(to: CGPoint(x: $0.x + lean, y: $0.y - length))
                    context.strokePath()
                }
            }
        }
    }

    private static func picture(_ size: CGSize, _ base: [CGFloat], seed: UInt64, _ draw: (inout Repeatable, CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        var random = Repeatable(state: seed)
        return UIGraphicsImageRenderer(size: size, format: format).image {
            shade(base, 0).setFill()
            $0.fill(CGRect(origin: .zero, size: size))
            draw(&random, $0.cgContext)
        }
    }

    /// Draws at a random spot, and again over the opposite edges.
    private static func wrapped(_ size: CGSize, _ random: inout Repeatable, _ draw: (CGPoint) -> Void) {
        let x = CGFloat.random(in: 0..<size.width, using: &random), y = CGFloat.random(in: 0..<size.height, using: &random)
        for dx in [-size.width, 0, size.width] {
            for dy in [-size.height, 0, size.height] { draw(CGPoint(x: x + dx, y: y + dy)) }
        }
    }

    private static func shade(_ base: [CGFloat], _ change: CGFloat) -> UIColor {
        UIColor(red: (base[0] + change) / 255, green: (base[1] + change) / 255, blue: (base[2] + change) / 255, alpha: 1)
    }

    /// Always gives the same numbers, so the ground looks the same every time.
    private struct Repeatable: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
