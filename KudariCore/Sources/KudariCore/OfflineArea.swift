import Foundation

/// A part of the map that was saved on the phone, for driving without internet.
public struct OfflineArea: Codable, Equatable {
    /// OpenFreeMap allows saving areas for offline use up to these limits for each download:
    /// https://openfreemap.org/tos/
    public static let maxTiles = 3_000
    public static let maxBytes: UInt64 = 50_000_000
    /// The deepest map tiles there are. Closer looks are drawn from these too.
    public static let maxZoom = 14

    static let glyphs = "https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf"
    /// Names the current tiles. Their address has a date in it and changes every week.
    public static let sourceAddress = "https://tiles.openfreemap.org/planet"

    public let name: String
    /// The address of this area's tiles. They can only be found again under this one.
    public let tiles: String
    public let savedAtMs: Int64

    public init(name: String, tiles: String, savedAtMs: Int64) {
        self.name = name
        self.tiles = tiles
        self.savedAtMs = savedAtMs
    }

    static func source(_ tiles: String?) -> String {
        guard let tiles = tiles else { return #"{ "type": "vector", "url": "\#(sourceAddress)" }"# }
        return ##"{ "type": "vector", "tiles": ["\##(tiles)"], "maxzoom": \##(maxZoom), "attribution": "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" }"##
    }

    /// The tile address in the answer from `sourceAddress`.
    public static func tiles(in answer: Data) -> String? {
        struct Answer: Decodable { let tiles: [String] }
        guard let found = (try? JSONDecoder().decode(Answer.self, from: answer))?.tiles.first,
              found.hasPrefix("https://"), !found.contains("\""), !found.contains("\\") else { return nil }
        return found
    }

    /// The smallest style that makes the download include the tiles and the letters of the names.
    public static func downloadStyle(tiles: String) -> String {
        """
        {
          "version": 8,
          "glyphs": "\(glyphs)",
          "sources": { "openmaptiles": \(source(tiles)) },
          "layers": [
            { "id": "names", "type": "symbol", "source": "openmaptiles", "source-layer": "place",
              "layout": { "text-field": ["get", "name"], "text-font": ["Noto Sans Bold"] } }
          ]
        }
        """
    }

    /// How many tiles cover an area, at all zoom levels together.
    public static func tileCount(south: Double, west: Double, north: Double, east: Double) -> Int {
        guard south < north, west < east else { return 0 }
        return (0...maxZoom).reduce(0) { sum, zoom in
            let size = Double(1 << zoom)
            func column(_ lng: Double) -> Int { min((1 << zoom) - 1, max(0, Int((lng + 180) / 360 * size))) }
            func row(_ lat: Double) -> Int {
                let angle = min(85.05, max(-85.05, lat)) * .pi / 180
                return min((1 << zoom) - 1, max(0, Int((1 - log(tan(angle) + 1 / cos(angle)) / .pi) / 2 * size)))
            }
            return sum + (column(east) - column(west) + 1) * (row(south) - row(north) + 1)
        }
    }
}
