import KudariCore
import MapKit

/// Looks places up with Apple's search, and with OpenStreetMap's for what Apple doesn't know.
final class PlaceSearchService {
    private var appleSearch: MKLocalSearch?
    private var osmSearch: URLSessionTask?
    private var generation = 0

    /// May answer twice, with the second list replacing the first. `finished` is true on the last.
    func search(_ text: String, near: Stage.Spot?, then show: @escaping (_ places: [Place], _ finished: Bool) -> Void) {
        cancel()
        let mine = generation
        var apple: [Place]?
        var osm: [Place]?
        func answer() {
            guard mine == generation else { return }
            let all = PlaceSearch.merge(apple ?? [], osm ?? [])
            let sorted = near.flatMap { PlaceSearch.isForAnyPlace(text) ? PlaceSearch.closestFirst(all, to: $0) : nil }
            show(sorted ?? all, apple != nil && osm != nil)
        }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        if let near = near {
            request.region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: near.lat, longitude: near.lng),
                latitudinalMeters: 60_000, longitudinalMeters: 60_000
            )
        }
        let search = MKLocalSearch(request: request)
        appleSearch = search
        search.start { response, _ in
            apple = (response?.mapItems ?? []).map(PlaceSearchService.place)
            answer()
        }

        guard let url = PlaceSearch.photonURL(text, near: near) else {
            osm = []
            return
        }
        osmSearch = Net.fetch(URLRequest(url: url)) { data in
            let found = data.map(PlaceSearch.parsePhoton) ?? []
            DispatchQueue.main.async {
                osm = found
                answer()
            }
        }
    }

    func cancel() {
        generation += 1
        appleSearch?.cancel()
        osmSearch?.cancel()
    }

    private static func place(_ item: MKMapItem) -> Place {
        let mark = item.placemark
        let street = [mark.subThoroughfare, mark.thoroughfare].compactMap { $0 }.joined(separator: " ")
        let name = item.name ?? (street.isEmpty ? "Place" : street)
        let address = [street, mark.locality ?? "", mark.administrativeArea ?? ""].filter { !$0.isEmpty && $0 != name }
        return Place(name: name, address: address.joined(separator: ", "), lat: mark.coordinate.latitude, lng: mark.coordinate.longitude)
    }
}
