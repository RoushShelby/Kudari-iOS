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
    }

    private var lines: [Line] = []

    static func coordinates(_ line: [GeoPoint]) -> [CLLocationCoordinate2D] { line.map { $0.coordinate } }

    /// Draws or replaces a line. Lines first drawn later lie on top.
    func set(_ id: String, _ coordinates: [CLLocationCoordinate2D], color: UIColor, width: Double, on map: MLNMapView) {
        set(id, parts: [coordinates], color: color, width: width, on: map)
    }

    func set(_ id: String, parts: [[CLLocationCoordinate2D]], color: UIColor, width: Double, on map: MLNMapView) {
        let line = Line(id: id, parts: parts.filter { $0.count >= 2 }, color: color, width: width)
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
            (style.layer(withIdentifier: line.id) as? MLNLineStyleLayer)?.lineColor = NSExpression(forConstantValue: line.color)
            return
        }
        let source = MLNShapeSource(identifier: line.id, shape: shape, options: nil)
        style.addSource(source)
        let layer = MLNLineStyleLayer(identifier: line.id, source: source)
        layer.lineColor = NSExpression(forConstantValue: line.color)
        layer.lineWidth = NSExpression(forConstantValue: line.width)
        layer.lineCap = NSExpression(forConstantValue: "round")
        layer.lineJoin = NSExpression(forConstantValue: "round")
        // Street names stay readable on top of the lines.
        if let names = style.layer(withIdentifier: "road-label") {
            style.insertLayer(layer, below: names)
        } else {
            style.addLayer(layer)
        }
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
