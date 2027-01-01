import Foundation

/// The map looks to choose from. The names match the Android app's.
public enum MapLook: String, CaseIterable {
    case minimal = "MINIMAL"
    case modern = "MODERN"
    case rally = "RALLY"
    case satellite = "SATELLITE"

    public var label: String { rawValue.prefix(1) + rawValue.dropFirst().lowercased() }

    public var detail: String {
        switch self {
        case .minimal: return "Quiet neutral greys"
        case .modern: return "Warm colors, 3D buildings"
        case .rally: return "Dirt roads and grass"
        case .satellite: return "Aerial pictures"
        }
    }

    /// The map style. Only Modern has 3D buildings, as on Android. `tiles` is the tile address of a
    /// saved area, nil for the newest map from the internet. Rally in 3D has sources for `RallyWorld`,
    /// needs the picture `rally-dirt`, and the app puts its grass on the ground.
    /// `places` adds the layers of every `PlaceKind`, which need a picture each.
    public func styleJSON(dark: Bool, buildings3D: Bool = false, tiles: String? = nil, places: Bool = false) -> String {
        theme(dark: dark)?.styleJSON(
            buildings3D: buildings3D && self == .modern, tiles: tiles, rally3D: buildings3D && self == .rally,
            places: places
        ) ?? MapLook.satelliteJSON
    }

    /// The colors, touched up with Kudari's orange as much as the Android app does for each look.
    func theme(dark: Bool) -> MapTheme? {
        let accent = dark ? "#F97316" : "#EA580C"
        let surface = dark ? "#09090B" : "#FAFAFA"
        switch self {
        case .minimal: return (dark ? MapTheme.dark : .light).tinted(accent: accent, surface: surface, strength: 0.35)
        case .modern: return (dark ? MapTheme.modernDark : .modernLight).tinted(accent: accent, surface: surface, strength: 1)
        case .rally: return (dark ? MapTheme.rallyDark : .rallyLight).tinted(accent: accent, surface: surface, strength: 0.35)
        case .satellite: return nil
        }
    }

    private static let satelliteJSON = """
        {
          "version": 8,
          "name": "Kudari satellite",
          "sources": {
            "satellite": {
              "type": "raster",
              "tiles": ["https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"],
              "tileSize": 256,
              "maxzoom": 19,
              "attribution": "Esri, Maxar, Earthstar Geographics"
            }
          },
          "layers": [
            { "id": "background", "type": "background", "paint": { "background-color": "#0E1B1A" } },
            { "id": "satellite", "type": "raster", "source": "satellite" }
          ]
        }
        """
}

/// The colors of a map look, drawn from OpenFreeMap's OpenStreetMap vector tiles. Colors and layers
/// match the Android app's.
public struct MapTheme: Equatable {
    public private(set) var ground: String
    public private(set) var water: String
    public private(set) var park: String
    public private(set) var buildingFill: String
    public private(set) var buildingRim: String
    public private(set) var roadCasing: String
    public private(set) var roadMinor: String
    public private(set) var roadSecondary: String
    public private(set) var roadPrimary: String
    public private(set) var roadPrimaryCasing: String
    public private(set) var motorwayFill: String
    public private(set) var motorwayCasing: String
    public private(set) var rail: String
    public private(set) var labelText: String
    public private(set) var labelHalo: String

    public static let light = MapTheme(
        ground: "#FAFAFA",
        water: "#DCEAFB",
        park: "#ECEFF1",
        buildingFill: "#F0F0F2",
        buildingRim: "#E4E4E7",
        roadCasing: "#8E8E98",
        roadMinor: "#FFFFFF",
        roadSecondary: "#FFFFFF",
        roadPrimary: "#FFFFFF",
        roadPrimaryCasing: "#52525B",
        motorwayFill: "#52525B",
        motorwayCasing: "#27272A",
        rail: "#B4B4BC",
        labelText: "#27272A",
        labelHalo: "#FFFFFF"
    )

    public static let dark = MapTheme(
        ground: "#0E0E11",
        water: "#162130",
        park: "#171F1B",
        buildingFill: "#17171C",
        buildingRim: "#24242C",
        roadCasing: "#26262E",
        roadMinor: "#4A4A56",
        roadSecondary: "#5A5A68",
        roadPrimary: "#6C6C7C",
        roadPrimaryCasing: "#8A8A9C",
        motorwayFill: "#7A7A8C",
        motorwayCasing: "#A1A1B4",
        rail: "#32323D",
        labelText: "#F4F4F5",
        labelHalo: "#09090B"
    )

    static let modernLight = MapTheme(
        ground: "#F1F3F4",
        water: "#AADAFF",
        park: "#CDEAC0",
        buildingFill: "#E3E6EB",
        buildingRim: "#D2D7DF",
        roadCasing: "#7C8696",
        roadMinor: "#FFFFFF",
        roadSecondary: "#FFFBEB",
        roadPrimary: "#FEF08A",
        roadPrimaryCasing: "#CA8A04",
        motorwayFill: "#FDBA74",
        motorwayCasing: "#EA580C",
        rail: "#9AA2AF",
        labelText: "#18181B",
        labelHalo: "#FFFFFF"
    )

    static let modernDark = MapTheme(
        ground: "#0B0E14",
        water: "#0E1E33",
        park: "#0D1214",
        buildingFill: "#242A35",
        buildingRim: "#3A4251",
        roadCasing: "#1E2532",
        roadMinor: "#465068",
        roadSecondary: "#566179",
        roadPrimary: "#6A7690",
        roadPrimaryCasing: "#8792AC",
        motorwayFill: "#7C89A6",
        motorwayCasing: "#9AA6C2",
        rail: "#2A303C",
        labelText: "#D3DAE6",
        labelHalo: "#0B0E14"
    )

    static let rallyLight = MapTheme(
        ground: "#6E8C45",
        water: "#4F8DA6",
        park: "#3F6A2C",
        buildingFill: "#B9A684",
        buildingRim: "#8E7B5B",
        roadCasing: "#6B5A3C",
        roadMinor: "#B0916A",
        roadSecondary: "#B0916A",
        roadPrimary: "#A88A62",
        roadPrimaryCasing: "#6B5A3C",
        motorwayFill: "#A0825A",
        motorwayCasing: "#5E4E33",
        rail: "#5B5446",
        labelText: "#FFF8EC",
        labelHalo: "#2A2116"
    )

    static let rallyDark = MapTheme(
        ground: "#26361C",
        water: "#17323F",
        park: "#1A2C14",
        buildingFill: "#4A4030",
        buildingRim: "#5E523D",
        roadCasing: "#2C2418",
        roadMinor: "#6E5A40",
        roadSecondary: "#6E5A40",
        roadPrimary: "#6A563C",
        roadPrimaryCasing: "#2C2418",
        motorwayFill: "#64513A",
        motorwayCasing: "#B0602A",
        rail: "#3D3A30",
        labelText: "#F2E8D6",
        labelHalo: "#120E0A"
    )

    /// Blends the colors with the app's own. At full strength the ground, buildings and all roads
    /// change; below it only the highway accents do.
    func tinted(accent: String, surface: String, strength: Double) -> MapTheme {
        func mix(_ a: String, _ b: String, _ share: Double) -> String { MapTheme.mix(a, b, share * strength) }
        var t = self
        if strength >= 0.99 {
            let tintedSurface = mix(surface, accent, 0.10)
            t.ground = mix(ground, surface, 0.65)
            t.park = mix(park, tintedSurface, 0.25)
            t.buildingFill = mix(buildingFill, tintedSurface, 0.45)
            t.buildingRim = mix(buildingRim, accent, 0.18)
            t.roadMinor = mix(roadMinor, tintedSurface, 0.25)
            t.roadSecondary = mix(roadSecondary, tintedSurface, 0.2)
            t.labelHalo = mix(labelHalo, surface, 0.65)
        }
        t.roadPrimaryCasing = mix(roadPrimaryCasing, accent, 0.35)
        t.motorwayFill = mix(motorwayFill, accent, 0.45)
        t.motorwayCasing = mix(motorwayCasing, accent, 0.7)
        return t
    }

    /// A color between two `#RRGGBB` ones: `share` 0 is the first, 1 the second.
    static func mix(_ a: String, _ b: String, _ share: Double) -> String {
        guard let from = Int(a.dropFirst(), radix: 16), let to = Int(b.dropFirst(), radix: 16) else { return a }
        let mixed = [16, 8, 0].reduce(0) { sum, shift in
            let x = Double((from >> shift) & 0xFF), y = Double((to >> shift) & 0xFF)
            return sum | (Int((x + (y - x) * min(1, max(0, share))).rounded()) << shift)
        }
        let hex = String(mixed, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: 6 - hex.count) + hex
    }

    /// From 0 for black to 1 for white.
    static func brightness(_ hex: String) -> Double {
        let rgb = Int(hex.dropFirst(), radix: 16) ?? 0
        return (0.299 * Double(rgb >> 16 & 0xFF) + 0.587 * Double(rgb >> 8 & 0xFF) + 0.114 * Double(rgb & 0xFF)) / 255
    }

    /// The full MapLibre style document for this theme.
    public func styleJSON(buildings3D: Bool = false, tiles: String? = nil, rally3D: Bool = false, places: Bool = false) -> String {
        // Raised blocks read a touch lighter than flat ones, so walls and roofs separate.
        let raised = MapTheme.mix(buildingFill, buildingRim, 0.55)
        let buildings = buildings3D ? """
            { "id": "building-3d", "type": "fill-extrusion", "source": "openmaptiles", "source-layer": "building", "minzoom": 14,
              "filter": ["!=", ["get", "hide_3d"], true],
              "paint": {
                "fill-extrusion-color": "\(raised)",
                "fill-extrusion-height": ["interpolate", ["linear"], ["zoom"], 14, 0, 15, ["coalesce", ["get", "render_height"], 6]],
                "fill-extrusion-base": ["coalesce", ["get", "render_min_height"], 0],
                "fill-extrusion-opacity": 0.92,
                "fill-extrusion-vertical-gradient": true
              } },
            """ : """
            { "id": "building-flat", "type": "fill", "source": "openmaptiles", "source-layer": "building", "minzoom": 13,
              "paint": { "fill-color": "\(buildingFill)", "fill-opacity": ["interpolate", ["linear"], ["zoom"], 13, 0, 14, 1] } },
            { "id": "building-outline", "type": "line", "source": "openmaptiles", "source-layer": "building", "minzoom": 14,
              "paint": { "line-color": "\(buildingRim)", "line-width": ["interpolate", ["linear"], ["zoom"], 14, 0.4, 18, 1.4] } },
            """
        return """
        {
          "version": 8,
          "name": "Kudari",
          "glyphs": "\(OfflineArea.glyphs)",
          "sources": {
            "openmaptiles": \(OfflineArea.source(tiles))
            \(rally3D ? MapTheme.rallySources : "")
          },
          "layers": [
            { "id": "background", "type": "background", "paint": { "background-color": "\(ground)" } },
            { "id": "park", "type": "fill", "source": "openmaptiles", "source-layer": "park",
              "paint": { "fill-color": "\(park)", "fill-opacity": 0.9 } },
            { "id": "landcover-green", "type": "fill", "source": "openmaptiles", "source-layer": "landcover",
              "filter": ["in", ["get", "class"], ["literal", ["wood","grass","farmland","wetland"]]],
              "paint": { "fill-color": "\(park)", "fill-opacity": 0.7 } },
            { "id": "water", "type": "fill", "source": "openmaptiles", "source-layer": "water",
              "filter": ["!=", ["get", "brunnel"], "tunnel"],
              "paint": { "fill-color": "\(water)" } },
            { "id": "waterway", "type": "line", "source": "openmaptiles", "source-layer": "waterway",
              "paint": { "line-color": "\(water)", "line-width": ["interpolate", ["linear"], ["zoom"], 10, 0.5, 16, 2.5] } },

            { "id": "path", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 14,
              "filter": ["==", ["get", "class"], "path"],
              "layout": { "line-cap": "round" },
              "paint": { "line-color": "\(roadMinor)", "line-width": ["interpolate", ["linear"], ["zoom"], 14, 0.6, 18, 1.6],
                         "line-dasharray": [2, 2] } },
            { "id": "rail", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 12,
              "filter": ["in", ["get", "class"], ["literal", ["rail","transit"]]],
              "paint": { "line-color": "\(rail)", "line-width": ["interpolate", ["linear"], ["zoom"], 12, 0.6, 18, 2],
                         "line-dasharray": [3, 3] } },

            \(rally3D ? rallyRoads : roads)

            \(buildings)
            \(rally3D ? MapTheme.rallyWorld : "")

            \(places ? PlaceKind.layers(halo: labelHalo) : "")
            { "id": "road-label", "type": "symbol", "source": "openmaptiles", "source-layer": "transportation_name", "minzoom": 13,
              "filter": ["has", "name"],
              "layout": {
                "symbol-placement": "line",
                "text-field": ["coalesce", ["get", "name:latin"], ["get", "name"]],
                "text-font": ["Noto Sans Bold"],
                "text-transform": "uppercase",
                "text-letter-spacing": 0.08,
                "text-size": ["interpolate", ["linear"], ["zoom"], 13, 10, 16, 13, 19, 15.5],
                "text-max-angle": 30,
                "symbol-spacing": 320
              },
              "paint": { "text-color": "\(labelText)", "text-halo-color": "\(labelHalo)", "text-halo-width": 2.0 } },
            { "id": "place-label", "type": "symbol", "source": "openmaptiles", "source-layer": "place",
              "filter": ["in", ["get", "class"], ["literal", ["city","town","village","suburb","neighbourhood","hamlet"]]],
              "layout": {
                "text-field": ["coalesce", ["get", "name:latin"], ["get", "name"]],
                "text-font": ["Noto Sans Bold"],
                "text-transform": "uppercase",
                "text-letter-spacing": 0.1,
                "text-size": ["match", ["get", "class"], "city", 15, "town", 13, 11],
                "text-max-width": 8
              },
              "paint": { "text-color": "\(labelText)", "text-halo-color": "\(labelHalo)", "text-halo-width": 1.6, "text-opacity": 0.85 } }
          ]
        }
        """
    }

    private var roads: String {
        """
            { "id": "road-minor-casing", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 13,
              "filter": ["in", ["get", "class"], ["literal", ["minor","service","track","raceway","busway","bus_guideway"]]],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(roadCasing)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 13, 2.5, 16, 8.5, 19, 26] } },
            { "id": "road-mid-casing", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 10,
              "filter": ["in", ["get", "class"], ["literal", ["secondary","tertiary"]]],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(roadCasing)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 10, 2.2, 16, 12, 19, 34] } },
            { "id": "road-major-casing", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 7,
              "filter": ["in", ["get", "class"], ["literal", ["primary","trunk"]]],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(roadPrimaryCasing)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 7, 2.2, 16, 15, 19, 42] } },
            { "id": "road-motorway-casing", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 5,
              "filter": ["==", ["get", "class"], "motorway"],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(motorwayCasing)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 5, 2.2, 16, 17, 19, 48] } },

            { "id": "road-minor", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 13,
              "filter": ["in", ["get", "class"], ["literal", ["minor","service","track","raceway","busway","bus_guideway"]]],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(roadMinor)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 13, 1.3, 16, 5.5, 19, 21] } },
            { "id": "road-mid", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 10,
              "filter": ["in", ["get", "class"], ["literal", ["secondary","tertiary"]]],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(roadSecondary)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 10, 1.2, 16, 8.5, 19, 28] } },
            { "id": "road-major", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 7,
              "filter": ["in", ["get", "class"], ["literal", ["primary","trunk"]]],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(roadPrimary)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 7, 1.2, 16, 11.5, 19, 36] } },
            { "id": "road-motorway", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 5,
              "filter": ["==", ["get", "class"], "motorway"],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { "line-color": "\(motorwayFill)", "line-width": ["interpolate", ["exponential", 1.5], ["zoom"], 5, 1.2, 16, 13, 19, 42] } },
            """
    }

    // MARK: The Rally world

    private static let rallySources = """
        , "rally-scenery": { "type": "geojson", "data": { "type": "FeatureCollection", "features": [] } },
        "rally-finish": { "type": "geojson", "data": { "type": "FeatureCollection", "features": [] } }
        """

    private static let rallyWorld = ["rally-scenery", "rally-finish"].map { """
        { "id": "\($0)", "type": "fill-extrusion", "source": "\($0)", "minzoom": 15,
          "paint": {
            "fill-extrusion-color": ["get", "color"],
            "fill-extrusion-base": ["get", "base"],
            "fill-extrusion-height": ["get", "height"],
            "fill-extrusion-vertical-gradient": true
          } },
        """ }.joined(separator: "\n")

    private var rallyRoads: String {
        let kinds = RallyWorld.roadKinds.sorted().map { "\"\($0)\"" }.joined(separator: ",")
        func layer(_ id: String, _ extra: Double, _ paint: String) -> String {
            """
            { "id": "\(id)", "type": "line", "source": "openmaptiles", "source-layer": "transportation", "minzoom": 8,
              "filter": ["in", ["get", "class"], ["literal", [\(kinds)]]],
              "layout": { "line-cap": "round", "line-join": "round" },
              "paint": { \(paint), "line-width": \(MapTheme.rallyWidth(extra)) } },
            """
        }
        return layer("rally-verge", 2, "\"line-color\": \"\(roadCasing)\", \"line-opacity\": 0.85")
            + layer("rally-road", 0, "\"line-color\": \"\(roadMinor)\", \"line-pattern\": \"rally-dirt\"")
    }

    /// Pixels that match `RallyWorld.roadWidth` on the ground, so the fences stand at the edge.
    private static func rallyWidth(_ extra: Double) -> String {
        func width(_ kind: String) -> Double { RallyWorld.roadWidth(kind) + extra }
        let meters = """
            ["match", ["get", "class"], "motorway", \(width("motorway")), ["trunk", "primary"], \(width("primary")), \
            ["secondary", "tertiary"], \(width("secondary")), "minor", \(width("minor")), \(width("service"))]
            """
        func pixels(_ zoom: Double) -> Double { 512 / (40_075_016 * RallyWorld.styleCosLat) * pow(2, zoom) }
        return """
            ["interpolate", ["exponential", 2], ["zoom"], 8, 0.6, 14, ["*", \(meters), \(pixels(14))], 20, ["*", \(meters), \(pixels(20))]]
            """
    }
}
