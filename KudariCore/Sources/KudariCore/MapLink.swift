import Foundation

/// A place in a link: `geo:` and `google.navigation:` like on Android, and links copied out of
/// Apple Maps and Google Maps.
public enum MapLink: Equatable {
    /// An exact spot, with the name the link gave it.
    case spot(lat: Double, lng: Double, name: String?)
    /// Words to search for, usually an address, close to a spot if the link had one.
    case search(String, near: GeoSpot?)

    public struct GeoSpot: Equatable {
        public let lat: Double
        public let lng: Double
    }

    /// Nil for anything that isn't a link to a place.
    public static func parse(_ text: String) -> MapLink? {
        // Sharing from a map app can put the place's name on the line before the link.
        let text = text.split(whereSeparator: { $0.isWhitespace }).last { $0.contains(":") }.map(String.init) ?? text
        guard let colon = text.firstIndex(of: ":") else { return nil }
        var rest = String(text[text.index(after: colon)...])
        if rest.hasPrefix("//") { rest = String(rest.dropFirst(2)) }
        switch text[..<colon].lowercased() {
        case "geo": return geo(rest)
        case "google.navigation": return directions(parameters(rest.hasPrefix("?") ? String(rest.dropFirst()) : rest))
        case "http", "https", "maps": return web(rest)
        default: return nil
        }
    }

    // geo:lat,lng  geo:lat,lng;u=35  geo:0,0?q=address  geo:0,0?q=lat,lng(Label)
    private static func geo(_ rest: String) -> MapLink? {
        let (path, query) = split(rest, at: "?")
        let near = spot(split(path, at: ";").0).flatMap { $0.lat == 0 && $0.lng == 0 ? nil : $0 }
        if let words = parameters(query)["q"], !words.isEmpty { return place(words, near: near) }
        return near.map { .spot(lat: $0.lat, lng: $0.lng, name: nil) }
    }

    private static func directions(_ values: [String: String]) -> MapLink? {
        if let words = values["q"], !words.isEmpty { return place(words, near: nil) }
        return values["ll"].flatMap(spot).map { .spot(lat: $0.lat, lng: $0.lng, name: nil) }
    }

    private static func web(_ rest: String) -> MapLink? {
        let (address, query) = split(split(rest, at: "#").0, at: "?")
        let (host, path) = split(address, at: "/")
        let values = parameters(query)
        let name = host.lowercased()
        if name == "maps.apple.com" || name.isEmpty {
            let title = [values["q"], values["name"], values["address"]].compactMap { $0 }.first { !$0.isEmpty }
            if let at = [values["ll"], values["coordinate"], values["daddr"], values["destination"]].compactMap({ $0 }).compactMap(spot).first {
                return .spot(lat: at.lat, lng: at.lng, name: title.flatMap { spot($0) == nil ? $0 : nil })
            }
            return [values["daddr"], values["destination"], values["address"], values["q"]].compactMap { $0 }
                .first { !$0.isEmpty }.flatMap { place($0, near: nil) }
        }
        let parts = name.split(separator: ".")
        guard let google = parts.firstIndex(of: "google"), google <= 1, name.hasPrefix("maps.") || path.hasPrefix("maps") else { return nil }
        for key in ["destination", "daddr", "query", "q"] {
            if let words = values[key], !words.isEmpty { return place(words, near: nil) }
        }
        // /maps/place/Name/@30.1,-97.2,17z/data=…!3d30.1!4d-97.2, where the last pair is the place itself.
        let steps = path.split(separator: "/").map { decode(String($0)) }
        let title = steps.firstIndex(of: "place").flatMap { steps.indices.contains($0 + 1) ? steps[$0 + 1] : nil }.flatMap { $0.hasPrefix("@") ? nil : $0 }
        let exact = path.range(of: #"!3d-?\d+(\.\d+)?!4d-?\d+(\.\d+)?"#, options: .regularExpression).flatMap {
            spot(path[$0].replacingOccurrences(of: "!3d", with: "").replacingOccurrences(of: "!4d", with: ","))
        }
        let shown = steps.first { $0.hasPrefix("@") }.flatMap { spot($0.dropFirst().split(separator: ",").prefix(2).joined(separator: ",")) }
        if let title = title, exact == nil, spot(title) == nil { return place(title, near: shown) }
        return (exact ?? title.flatMap(spot) ?? shown).map {
            .spot(lat: $0.lat, lng: $0.lng, name: title.flatMap { spot($0) == nil ? $0 : nil })
        }
    }

    /// "lat,lng", "lat,lng(Name)" or words to search for.
    private static func place(_ text: String, near: GeoSpot?) -> MapLink? {
        if let at = spot(text) { return .spot(lat: at.lat, lng: at.lng, name: nil) }
        if text.hasSuffix(")"), let open = text.firstIndex(of: "("), let at = spot(String(text[..<open])) {
            let name = text[text.index(after: open)...].dropLast().trimmingCharacters(in: .whitespaces)
            return .spot(lat: at.lat, lng: at.lng, name: name.isEmpty ? nil : name)
        }
        // Line breaks in an address become commas.
        let words = text.split(whereSeparator: { $0.isNewline }).map { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
            .filter { !$0.isEmpty }.joined(separator: ", ")
        return words.isEmpty ? nil : .search(String(words.prefix(200)), near: near)
    }

    private static func spot(_ text: String) -> GeoSpot? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts.allSatisfy({ $0.range(of: #"^-?\d+(\.\d+)?$"#, options: .regularExpression) != nil }),
              let lat = Double(parts[0]), let lng = Double(parts[1]), abs(lat) <= 90, abs(lng) <= 180
        else { return nil }
        return GeoSpot(lat: lat, lng: lng)
    }

    private static func split(_ text: String, at mark: Character) -> (String, String) {
        guard let i = text.firstIndex(of: mark) else { return (text, "") }
        return (String(text[..<i]), String(text[text.index(after: i)...]))
    }

    /// The first value of each name wins.
    private static func parameters(_ query: String) -> [String: String] {
        query.split(separator: "&").reduce(into: [:]) { out, part in
            let (key, value) = split(String(part), at: "=")
            let name = decode(key).lowercased()
            if out[name] == nil { out[name] = decode(value).trimmingCharacters(in: .whitespacesAndNewlines) }
        }
    }

    fileprivate static func title(_ name: String?, _ lat: Double, _ lng: Double) -> String {
        let clean = Trip.plainText(name ?? "", max: 80)
        return clean.isEmpty ? String(format: "%.5f, %.5f", lat, lng) : clean
    }

    private static func decode(_ text: String) -> String {
        let spaced = text.replacingOccurrences(of: "+", with: " ")
        return spaced.removingPercentEncoding ?? spaced
    }
}

extension Place {
    /// A spot from a link, named after its coordinates when the link had no name.
    public init(link name: String?, lat: Double, lng: Double) {
        self.init(name: MapLink.title(name, lat, lng), lat: lat, lng: lng)
    }
}
