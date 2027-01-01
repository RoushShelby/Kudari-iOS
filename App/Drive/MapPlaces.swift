import KudariCore
import MapLibre
import UIKit

/// The gas stations, cafes and other places on the drive map.
enum MapPlaces {
    /// The dot that a map layer asks for, which has the layer's name.
    static func picture(named name: String) -> UIImage? {
        PlaceKind.allCases.first { $0.layerId == name }.map { picture($0) }
    }

    /// Shows only the kinds the driver wants to see.
    static func show(on style: MLNStyle) {
        let hidden = Preferences.hiddenPlaces
        for kind in PlaceKind.allCases {
            guard let layer = style.layer(withIdentifier: kind.layerId), layer.isVisible == hidden.contains(kind) else { continue }
            layer.isVisible.toggle()
        }
    }

    /// The place closest to a finger and what it is, if there is one under it.
    static func place(at point: CGPoint, on map: MLNMapView) -> (Place, String)? {
        let finger = CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44)
        var best: (place: Place, kind: String, distance: CGFloat)?
        for kind in PlaceKind.allCases {
            for feature in map.visibleFeatures(in: finger, styleLayerIdentifiers: [kind.layerId]) {
                guard let text = (feature.attribute(forKey: "name:latin") ?? feature.attribute(forKey: "name")) as? String else { continue }
                let name = Trip.plainText(text, max: 100), spot = feature.coordinate
                let on = map.convert(spot, toPointTo: map), distance = hypot(on.x - point.x, on.y - point.y)
                if !name.isEmpty, distance < best?.distance ?? .infinity {
                    let charges = ["class", "subclass"].contains { feature.attribute(forKey: $0) as? String == "charging_station" }
                    best = (Place(name: name, lat: spot.latitude, lng: spot.longitude), charges ? "Charging" : kind.label, distance)
                }
            }
        }
        return best.map { ($0.place, $0.kind) }
    }

    /// A white symbol on a round dot with a white rim. Apple's own symbols have no fuel pump,
    /// fork or cross before iOS 14, so those are drawn here.
    static func picture(_ kind: PlaceKind, side: CGFloat = 24) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).fill()
            let color = UIColor(rgb: kind.rgb)
            color.setFill()
            UIBezierPath(ovalIn: CGRect(x: 1.5, y: 1.5, width: side - 3, height: side - 3)).fill()
            UIColor.white.setFill()
            UIColor.white.setStroke()
            // The drawings below are made for a dot of 24 points.
            context.cgContext.scaleBy(x: side / 24, y: side / 24)
            switch kind {
            case .gas:
                UIBezierPath(roundedRect: CGRect(x: 7, y: 6.5, width: 6.6, height: 11), cornerRadius: 1.2).fill()
                let hose = UIBezierPath()
                hose.move(to: CGPoint(x: 13.6, y: 12))
                hose.addLine(to: CGPoint(x: 14.6, y: 12))
                hose.addLine(to: CGPoint(x: 14.6, y: 15.2))
                hose.addQuadCurve(to: CGPoint(x: 17, y: 15.2), controlPoint: CGPoint(x: 15.8, y: 17))
                hose.addLine(to: CGPoint(x: 17, y: 9.6))
                hose.addLine(to: CGPoint(x: 15.2, y: 7.6))
                hose.lineWidth = 1.2
                hose.lineJoinStyle = .round
                hose.lineCapStyle = .round
                hose.stroke()
                color.setFill()
                UIBezierPath(roundedRect: CGRect(x: 8.4, y: 8, width: 3.8, height: 3), cornerRadius: 0.5).fill()
            case .food:
                let lines = UIBezierPath()
                for x in [7.6, 9.4, 11.2] as [CGFloat] {
                    lines.move(to: CGPoint(x: x, y: 6.8))
                    lines.addLine(to: CGPoint(x: x, y: 10))
                }
                lines.move(to: CGPoint(x: 7.6, y: 10))
                lines.addQuadCurve(to: CGPoint(x: 11.2, y: 10), controlPoint: CGPoint(x: 9.4, y: 13))
                lines.move(to: CGPoint(x: 9.4, y: 11.4))
                lines.addLine(to: CGPoint(x: 9.4, y: 17.2))
                lines.move(to: CGPoint(x: 15, y: 12.4))
                lines.addLine(to: CGPoint(x: 15, y: 17.2))
                lines.lineWidth = 1.2
                lines.lineCapStyle = .round
                lines.stroke()
                let blade = UIBezierPath()
                blade.move(to: CGPoint(x: 15.6, y: 6.4))
                blade.addQuadCurve(to: CGPoint(x: 13.4, y: 12.8), controlPoint: CGPoint(x: 13, y: 8))
                blade.addLine(to: CGPoint(x: 15.6, y: 12.8))
                blade.close()
                blade.fill()
            case .health:
                UIBezierPath(roundedRect: CGRect(x: 10, y: 6.5, width: 4, height: 11), cornerRadius: 0.8).fill()
                UIBezierPath(roundedRect: CGRect(x: 6.5, y: 10, width: 11, height: 4), cornerRadius: 0.8).fill()
            case .parts, .shopping:
                let name = kind == .parts ? "wrench.fill" : "cart.fill"
                let setup = UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)
                guard let symbol = UIImage(systemName: name, withConfiguration: setup)?.withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
                let fit = min(1, 12.5 / max(symbol.size.width, symbol.size.height))
                let size = CGSize(width: symbol.size.width * fit, height: symbol.size.height * fit)
                symbol.draw(in: CGRect(x: 12 - size.width / 2, y: 12 - size.height / 2, width: size.width, height: size.height))
            }
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// Picks which places show on the map.
final class MapPlacesViewController: ListViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Places on the map"
        navigationItem.largeTitleDisplayMode = .never
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { PlaceKind.allCases.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        "They show when the map is close. Tap one to get directions there. The Satellite look has none."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let kind = PlaceKind.allCases[indexPath.row]
        let cell = RowCell(style: .default, reuseIdentifier: nil)
        cell.textLabel?.text = kind.label
        cell.imageView?.image = MapPlaces.picture(kind, side: 30)
        cell.tintColor = Theme.accent
        cell.accessoryType = Preferences.hiddenPlaces.contains(kind) ? .none : .checkmark
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        UISelectionFeedbackGenerator().selectionChanged()
        var hidden = Preferences.hiddenPlaces
        let kind = PlaceKind.allCases[indexPath.row]
        if hidden.remove(kind) == nil { hidden.insert(kind) }
        Preferences.hiddenPlaces = hidden
        tableView.reloadData()
    }
}
