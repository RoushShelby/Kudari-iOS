import KudariCore
import MapLibre
import UIKit

/// Lines drawn on a map. They come back by themselves after the map changes its look.
final class MapLines {
    private struct Line {
        let id: String
        var parts: [[CLLocationCoordinate2D]]
        var color: UIColor
        var width: Double
        /// Lengths of the dashes and gaps, in line widths. Empty for a solid line.
        var dash: [Double]
    }

    private var lines: [Line] = []

    static func coordinates(_ line: [GeoPoint]) -> [CLLocationCoordinate2D] { line.map { $0.coordinate } }

    /// Draws or replaces a line. Lines first drawn later lie on top.
    func set(_ id: String, _ coordinates: [CLLocationCoordinate2D], color: UIColor, width: Double, dash: [Double] = [], on map: MLNMapView) {
        set(id, parts: [coordinates], color: color, width: width, dash: dash, on: map)
    }

    func set(_ id: String, parts: [[CLLocationCoordinate2D]], color: UIColor, width: Double, dash: [Double] = [], on map: MLNMapView) {
        let line = Line(id: id, parts: parts.filter { $0.count >= 2 }, color: color, width: width, dash: dash)
        if let i = lines.firstIndex(where: { $0.id == id }) {
            lines[i] = line
        } else if line.parts.isEmpty {
            return
        } else {
            lines.append(line)
        }
        if let style = map.style { draw(line, on: style) }
    }

    /// Call when a new style has loaded.
    func redraw(on style: MLNStyle) { lines.forEach { draw($0, on: style) } }

    private func draw(_ line: Line, on style: MLNStyle) {
        let polylines = line.parts.map { MLNPolyline(coordinates: $0, count: UInt($0.count)) }
        let shape: MLNShape? = polylines.isEmpty ? nil : MLNShapeCollection(shapes: polylines)
        if let source = style.source(withIdentifier: line.id) as? MLNShapeSource {
            source.shape = shape
            if let layer = style.layer(withIdentifier: line.id) as? MLNLineStyleLayer { paint(layer, as: line) }
            return
        }
        let source = MLNShapeSource(identifier: line.id, shape: shape, options: nil)
        style.addSource(source)
        let layer = MLNLineStyleLayer(identifier: line.id, source: source)
        layer.lineJoin = NSExpression(forConstantValue: "round")
        paint(layer, as: line)
        // Trees stand in front of the lines, and street names stay readable on top of them.
        if let names = style.layer(withIdentifier: "rally-scenery") ?? style.layer(withIdentifier: "road-label") {
            style.insertLayer(layer, below: names)
        } else {
            style.addLayer(layer)
        }
    }

    private func paint(_ layer: MLNLineStyleLayer, as line: Line) {
        layer.lineColor = NSExpression(forConstantValue: line.color)
        layer.lineWidth = NSExpression(forConstantValue: line.width)
        // Round ends turn very short dashes into dots, and would fill the gaps between long ones.
        layer.lineCap = NSExpression(forConstantValue: (line.dash.first ?? 0) > 1 ? "butt" : "round")
        layer.lineDashPattern = line.dash.isEmpty ? nil : NSExpression(forConstantValue: line.dash)
    }
}

/// Slow to fast, each a quarter of the drive's top speed.
enum SpeedSteps {
    static let colors: [UInt32] = [0xFDBA74, 0xF97316, 0xC2410C, 0x7C2D12]

    /// The pieces of a route in each step.
    static func split(_ route: [RoutePoint]) -> [[[CLLocationCoordinate2D]]] {
        let top = max(1, route.map { $0.speed }.max() ?? 1)
        var parts = [[[CLLocationCoordinate2D]]](repeating: [], count: colors.count)
        var current: [CLLocationCoordinate2D] = []
        var step = -1
        for p in route {
            let here = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng)
            let next = min(colors.count - 1, max(0, Int(p.speed / top * Double(colors.count))))
            if next != step {
                // Pieces share their end point, so the line has no gaps.
                if step >= 0 { parts[step].append(current + [here]) }
                current = []
                step = next
            }
            current.append(here)
        }
        if step >= 0 { parts[step].append(current) }
        return parts
    }
}

extension MLNMapView {
    /// Shows all of the points, with some room around them.
    func show(_ points: [CLLocationCoordinate2D], padding: UIEdgeInsets, animated: Bool) {
        guard let first = points.first else { return }
        var bounds = MLNCoordinateBounds(sw: first, ne: first)
        for p in points {
            bounds.sw.latitude = min(bounds.sw.latitude, p.latitude)
            bounds.sw.longitude = min(bounds.sw.longitude, p.longitude)
            bounds.ne.latitude = max(bounds.ne.latitude, p.latitude)
            bounds.ne.longitude = max(bounds.ne.longitude, p.longitude)
        }
        setVisibleCoordinateBounds(bounds, edgePadding: padding, animated: animated, completionHandler: nil)
    }
}
