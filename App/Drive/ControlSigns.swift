import KudariCore
import MapLibre
import UIKit

/// The traffic lights and stop signs of the route, drawn on the map. They come back by themselves
/// after the map changes its look.
final class ControlSigns {
    private var shown: [RouteControl] = []

    func show(_ controls: [RouteControl], on style: MLNStyle?) {
        guard controls != shown else { return }
        shown = controls
        if let style = style { draw(on: style) }
    }

    /// Also to be called when a new style has loaded.
    func draw(on style: MLNStyle) {
        for type in RoadControlType.allCases {
            let id = "control-\(type.rawValue)"
            let points = shown.filter { $0.type == type }.map { control -> MLNPointFeature in
                let point = MLNPointFeature()
                point.coordinate = CLLocationCoordinate2D(latitude: control.lat, longitude: control.lng)
                return point
            }
            let shape = MLNShapeCollectionFeature(shapes: points)
            if let source = style.source(withIdentifier: id) as? MLNShapeSource {
                source.shape = shape
                continue
            }
            guard !points.isEmpty else { continue }
            style.setImage(ControlSigns.picture(type), forName: id)
            let source = MLNShapeSource(identifier: id, shape: shape, options: nil)
            style.addSource(source)
            let layer = MLNSymbolStyleLayer(identifier: id, source: source)
            layer.minimumZoomLevel = 12
            layer.iconImageName = NSExpression(forConstantValue: id)
            layer.iconAllowsOverlap = NSExpression(forConstantValue: true)
            layer.iconIgnoresPlacement = NSExpression(forConstantValue: true)
            layer.iconScale = NSExpression(
                forMLNInterpolating: .zoomLevelVariable, curveType: .linear, parameters: nil,
                stops: NSExpression(forConstantValue: [12: 0.6, 15: 1])
            )
            style.addLayer(layer)
        }
    }

    private static func picture(_ type: RoadControlType) -> UIImage {
        let half: CGFloat = 11, rim: CGFloat = 1.5
        let side = (half + rim) * 2, middle = side / 2
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            switch type {
            case .trafficLight:
                let width = half * 0.62
                func body(_ extra: CGFloat, _ color: UIColor) {
                    color.setFill()
                    let box = CGRect(x: middle - width - extra, y: middle - half - extra, width: (width + extra) * 2, height: (half + extra) * 2)
                    UIBezierPath(roundedRect: box, cornerRadius: width * 0.7 + extra).fill()
                }
                body(rim, .white)
                body(0, UIColor(rgb: 0x1B1D22))
                for (color, y) in [(0xFF3B30, -0.6), (0xFFC21A, 0), (0x22C55E, 0.6)] as [(UInt32, CGFloat)] {
                    UIColor(rgb: color).setFill()
                    UIBezierPath(arcCenter: CGPoint(x: middle, y: middle + half * y), radius: half * 0.25, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill()
                }
            case .stopSign:
                func octagon(_ radius: CGFloat, _ color: UIColor) {
                    let path = UIBezierPath()
                    for corner in 0..<8 {
                        let angle = (22.5 + 45 * CGFloat(corner)) * .pi / 180
                        let point = CGPoint(x: middle + cos(angle) * radius, y: middle + sin(angle) * radius)
                        if corner == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    path.close()
                    color.setFill()
                    path.fill()
                }
                octagon(half + rim, .white)
                octagon(half, UIColor(rgb: 0xC81E1E))
                // A white bar stands in for the word, which can't be read at this size.
                UIColor.white.setFill()
                UIBezierPath(roundedRect: CGRect(x: middle - half * 0.58, y: middle - half * 0.17, width: half * 1.16, height: half * 0.34), cornerRadius: 1).fill()
            }
        }
    }
}
