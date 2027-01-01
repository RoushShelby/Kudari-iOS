import Foundation

/// The places a driver may look for on the map. They come with the map itself, so they also show on
/// a saved map without internet.
public enum PlaceKind: String, CaseIterable {
    // The names match the Android app's. The first one wins where two don't fit next to each other.
    case gas = "GAS"
    case parts = "AUTO_PARTS"
    case food = "FOOD_DRINK"
    case shopping = "SHOPPING"
    case health = "HEALTH"

    public var label: String {
        switch self {
        case .gas: return "Gas"
        case .parts: return "Auto service"
        case .food: return "Food"
        case .shopping: return "Stores"
        case .health: return "Medical"
        }
    }

    public var rgb: UInt32 {
        switch self {
        case .gas: return 0x16A34A
        case .parts: return 0x2563EB
        case .food: return 0xEA580C
        case .shopping: return 0xCA8A04
        case .health: return 0xDC2626
        }
    }

    /// The map layer with these places, and the picture it needs.
    public var layerId: String { "places-\(rawValue)" }

    /// What OpenStreetMap calls them. The map has most as a subclass and some as a class.
    private var tags: [String] {
        switch self {
        case .gas: return ["fuel", "charging_station"]
        case .parts: return ["car_parts", "car_repair", "tyres", "car", "motorcycle", "car_wash"]
        case .food: return ["restaurant", "fast_food", "cafe", "bakery", "bar", "pub", "ice_cream", "food_court", "coffee", "biergarten"]
        case .shopping:
            return ["supermarket", "convenience", "grocery", "department_store", "mall", "hardware", "doityourself", "electronics", "variety_store", "wholesale"]
        case .health: return ["hospital", "clinic", "pharmacy", "doctors", "urgent_care"]
        }
    }

    /// Map layers for every kind, each followed by a comma. A layer drawn later gets its room first.
    static func layers(halo: String) -> String {
        // The Rally look has light names with a dark edge by day too.
        let isLight = MapTheme.brightness(halo) < 0.5
        return allCases.reversed().map { kind in
            let tags = #"["literal", ["\#(kind.tags.joined(separator: #"",""#))"]]"#
            let hex = String(format: "#%06X", kind.rgb)
            return """
            { "id": "\(kind.layerId)", "type": "symbol", "source": "openmaptiles", "source-layer": "poi", "minzoom": 14,
              "filter": ["all", ["has", "name"], ["any", ["in", ["get", "class"], \(tags)], ["in", ["get", "subclass"], \(tags)]]],
              "layout": {
                "icon-image": "\(kind.layerId)",
                "icon-size": ["interpolate", ["linear"], ["zoom"], 14, 0.7, 17, 1],
                "icon-padding": 6,
                "symbol-sort-key": ["coalesce", ["get", "rank"], 99],
                "text-field": ["step", ["zoom"], "", 15.5, ["coalesce", ["get", "name:latin"], ["get", "name"]]],
                "text-font": ["Noto Sans Bold"],
                "text-size": 11,
                "text-max-width": 7,
                "text-anchor": "top",
                "text-offset": [0, 1.1],
                "text-optional": true
              },
              "paint": { "text-color": "\(MapTheme.mix(hex, isLight ? "#FFFFFF" : "#000000", isLight ? 0.6 : 0.35))",
                         "text-halo-color": "\(halo)", "text-halo-width": 1.6 } },
            """
        }.joined(separator: "\n")
    }
}
