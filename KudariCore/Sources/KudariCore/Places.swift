import Foundation

/// A place to drive to.
public struct Place: Codable, Equatable {
    public var name: String
    public var address: String
    public var lat: Double
    public var lng: Double

    public init(name: String, address: String = "", lat: Double, lng: Double) {
        self.name = name
        self.address = address
        self.lat = lat
        self.lng = lng
    }

    public func isSameSpot(as other: Place) -> Bool {
        let meters = Geo.haversineMeters(lat, lng, other.lat, other.lng)
        return meters < 90 || (meters < 250 && name.caseInsensitiveCompare(other.name) == .orderedSame)
    }
}

public enum PlaceSearch {
    /// Photon, a free OpenStreetMap search, for places Apple's search doesn't know.
    public static func photonURL(_ query: String, near: Stage.Spot?) -> URL? {
        var parts = URLComponents(string: "https://photon.komoot.io/api/")
        var items = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "limit", value: "10"), URLQueryItem(name: "lang", value: "en")]
        if let near = near {
            // About a kilometer is close enough to rank results, so the exact position isn't sent.
            items.append(URLQueryItem(name: "lat", value: UnitFormatter.format("%.2f", near.lat)))
            items.append(URLQueryItem(name: "lon", value: UnitFormatter.format("%.2f", near.lng)))
        }
        parts?.queryItems = items
        // URLComponents leaves "+" alone, which servers read as a space.
        let query = parts?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        parts?.percentEncodedQuery = query
        return parts?.url
    }

    private struct Answer: Decodable {
        let features: [Feature]
        struct Feature: Decodable {
            let geometry: Point
            let properties: Properties
        }
        struct Point: Decodable { let coordinates: [Double] }
        struct Properties: Decodable {
            let name, housenumber, street, city, town, locality, state, country: String?
        }
    }

    public static func parsePhoton(_ data: Data) -> [Place] {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return [] }
        return answer.features.compactMap { feature in
            let p = feature.properties
            guard feature.geometry.coordinates.count >= 2 else { return nil }
            let street = [p.housenumber, p.street].compactMap { $0 }.joined(separator: " ")
            let city = p.city ?? p.town ?? p.locality ?? ""
            guard let name = [p.name ?? "", street, city].first(where: { !$0.isEmpty }) else { return nil }
            let address = [street, city, p.state ?? p.country ?? ""].filter { !$0.isEmpty && $0 != name }.joined(separator: ", ")
            return Place(name: name, address: address, lat: feature.geometry.coordinates[1], lng: feature.geometry.coordinates[0])
        }
    }

    private static let kinds: Set<String> = [
        "gas", "gas station", "fuel", "petrol", "ev charger", "charging station", "food", "restaurant", "fast food", "coffee", "coffee shop", "cafe",
        "pizza", "burger", "taco", "mexican food", "chinese food", "sushi", "bbq", "breakfast", "ice cream", "bakery", "donut", "bar",
        "grocery", "grocery store", "supermarket", "convenience store", "mall", "hardware store", "auto part", "mechanic", "tire shop", "car wash",
        "pharmacy", "hospital", "urgent care", "hotel", "motel", "parking", "restroom", "bathroom", "rest area", "atm", "bank", "gym", "park"
    ]

    /// Whether a search is for any place of a kind, like "gas station near me", and not for a name.
    public static func isForAnyPlace(_ query: String) -> Bool {
        var text = query.lowercased().trimmingCharacters(in: .whitespaces)
        for end in [" near me", " nearby", " close by", " around here"] where text.hasSuffix(end) { text = String(text.dropLast(end.count)) }
        for start in ["nearest ", "closest ", "find ", "a ", "the "] where text.hasPrefix(start) { text = String(text.dropFirst(start.count)) }
        return kinds.contains(text) || (text.hasSuffix("s") && kinds.contains(String(text.dropLast())))
    }

    public static func closestFirst(_ places: [Place], to spot: Stage.Spot) -> [Place] {
        places.map { ($0, spot.meters(to: $0.lat, $0.lng)) }.sorted { $0.1 < $1.1 }.map { $0.0 }
    }

    /// Keeps the first of every repeated place.
    public static func merge(_ lists: [Place]...) -> [Place] {
        lists.joined().reduce(into: []) { out, place in
            if !out.contains(where: { $0.isSameSpot(as: place) }) { out.append(place) }
        }
    }
}
