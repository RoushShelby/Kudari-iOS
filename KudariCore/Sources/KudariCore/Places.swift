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

    /// Keeps the first of every repeated place.
    public static func merge(_ lists: [Place]...) -> [Place] {
        lists.joined().reduce(into: []) { out, place in
            if !out.contains(where: { $0.isSameSpot(as: place) }) { out.append(place) }
        }
    }
}
