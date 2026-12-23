import KudariCore
import UIKit

/// A picture of a drive to send to friends: the shape of the route and its numbers. It has no map
/// and no street names, so it doesn't say where the drive was.
enum ShareCard {
    private static let size = CGSize(width: 1080, height: 1350)

    static func image(for trip: Trip) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor(rgb: 0x09090B).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            write("KUDARI", Theme.speedFont(size: 60), Theme.accent, at: CGPoint(x: 72, y: 60))
            write(TripText.date(trip), Theme.bodyFont(size: 34), UIColor(rgb: 0xA1A1AA), at: CGPoint(x: 72, y: 136))
            drawRoute(trip, in: CGRect(x: 110, y: 250, width: 860, height: 600))
            for (i, stat) in TripText.stats(trip).prefix(4).enumerated() {
                let at = CGPoint(x: i % 2 == 0 ? 72 : 580, y: i < 2 ? 930 : 1130)
                write(stat.name, Theme.bodyFont(size: 32), UIColor(rgb: 0xA1A1AA), at: at)
                write(stat.value, Theme.speedFont(size: 92), .white, at: CGPoint(x: at.x, y: at.y + 34))
            }
        }
    }

    private static func write(_ text: String, _ font: UIFont, _ color: UIColor, at point: CGPoint) {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]).draw(at: point)
    }

    private static func drawRoute(_ trip: Trip, in box: CGRect) {
        let points = trip.routePoints
        guard points.count >= 2, let lowLat = points.map({ $0.lat }).min(), let highLat = points.map({ $0.lat }).max(),
              let lowLng = points.map({ $0.lng }).min(), let highLng = points.map({ $0.lng }).max() else { return }
        // A degree of longitude is narrower than one of latitude.
        let narrow = cos((lowLat + highLat) / 2 * .pi / 180)
        let width = max(1e-6, (highLng - lowLng) * narrow), height = max(1e-6, highLat - lowLat)
        let scale = min(Double(box.width) / width, Double(box.height) / height)
        func place(_ p: RoutePoint) -> CGPoint {
            CGPoint(x: box.midX + CGFloat(((p.lng - lowLng) * narrow - width / 2) * scale),
                    y: box.midY - CGFloat((p.lat - lowLat - height / 2) * scale))
        }
        let path = UIBezierPath()
        path.move(to: place(points[0]))
        points.dropFirst().forEach { path.addLine(to: place($0)) }
        path.lineWidth = 14
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        Theme.accent.setStroke()
        path.stroke()
        for (p, color) in [(points[0], UIColor.white), (points[points.count - 1], Theme.accent)] {
            let at = place(p)
            let dot = UIBezierPath(ovalIn: CGRect(x: at.x - 16, y: at.y - 16, width: 32, height: 32))
            color.setFill()
            dot.fill()
            UIColor.white.setStroke()
            dot.lineWidth = 6
            dot.stroke()
        }
    }
}
