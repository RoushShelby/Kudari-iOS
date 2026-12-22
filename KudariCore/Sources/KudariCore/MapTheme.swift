/// The Minimal map look: neutral greys, drawn from OpenFreeMap's OpenStreetMap vector tiles.
/// Colors and layers match the Android app's Minimal style, with flat buildings only.
public struct MapTheme: Equatable {
    public let ground: String
    public let water: String
    public let park: String
    public let buildingFill: String
    public let buildingRim: String
    public let roadCasing: String
    public let roadMinor: String
    public let roadSecondary: String
    public let roadPrimary: String
    public let roadPrimaryCasing: String
    public let motorwayFill: String
    public let motorwayCasing: String
    public let rail: String
    public let labelText: String
    public let labelHalo: String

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

    /// The full MapLibre style document for this theme.
    public var styleJSON: String {
        """
        {
          "version": 8,
          "name": "Kudari",
          "glyphs": "https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf",
          "sources": {
            "openmaptiles": { "type": "vector", "url": "https://tiles.openfreemap.org/planet" }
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

            { "id": "building-flat", "type": "fill", "source": "openmaptiles", "source-layer": "building", "minzoom": 13,
              "paint": { "fill-color": "\(buildingFill)", "fill-opacity": ["interpolate", ["linear"], ["zoom"], 13, 0, 14, 1] } },
            { "id": "building-outline", "type": "line", "source": "openmaptiles", "source-layer": "building", "minzoom": 14,
              "paint": { "line-color": "\(buildingRim)", "line-width": ["interpolate", ["linear"], ["zoom"], 14, 0.4, 18, 1.4] } },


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
}
