import XCTest
@testable import KudariCore

final class MapLinkTests: XCTestCase {
    private func spot(_ lat: Double, _ lng: Double, _ name: String? = nil) -> MapLink { .spot(lat: lat, lng: lng, name: name) }

    func testGeoLinks() {
        XCTAssertEqual(MapLink.parse("geo:30.39,-97.72"), spot(30.39, -97.72))
        XCTAssertEqual(MapLink.parse("geo:30.39,-97.72;u=35"), spot(30.39, -97.72))
        XCTAssertEqual(MapLink.parse("geo:0,0?q=30.39,-97.72(Ebisu)"), spot(30.39, -97.72, "Ebisu"))
        XCTAssertEqual(MapLink.parse("geo:0,0?q=8557+Research+Blvd%0AAustin"), .search("8557 Research Blvd, Austin", near: nil))
        XCTAssertEqual(MapLink.parse("GEO:30.39,-97.72?q=Coffee"), .search("Coffee", near: .init(lat: 30.39, lng: -97.72)))
        XCTAssertNil(MapLink.parse("geo:0,0"))
        XCTAssertNil(MapLink.parse("geo:91,0"))
    }

    func testNavigationLinks() {
        XCTAssertEqual(MapLink.parse("google.navigation:q=30.39,-97.72&mode=d"), spot(30.39, -97.72))
        XCTAssertEqual(MapLink.parse("google.navigation:ll=30.39,-97.72"), spot(30.39, -97.72))
    }

    func testAppleMapsLinks() {
        XCTAssertEqual(MapLink.parse("https://maps.apple.com/?address=1%20Main%20St&ll=30.39,-97.72&q=Ebisu"), spot(30.39, -97.72, "Ebisu"))
        XCTAssertEqual(MapLink.parse("https://maps.apple.com/place?coordinate=30.39,-97.72&name=Ebisu"), spot(30.39, -97.72, "Ebisu"))
        XCTAssertEqual(MapLink.parse("https://maps.apple.com/?daddr=1+Main+St"), .search("1 Main St", near: nil))
    }

    func testGoogleMapsLinks() {
        XCTAssertEqual(
            MapLink.parse("https://www.google.com/maps/place/Caf%C3%A9+Ebisu/@30.1,-97.1,17z/data=!3m1!4b1!3d30.39!4d-97.72?hl=en"),
            spot(30.39, -97.72, "Café Ebisu")
        )
        XCTAssertEqual(
            MapLink.parse("https://www.google.com/maps/place/Ebisu/@30.1,-97.1,17z"), .search("Ebisu", near: .init(lat: 30.1, lng: -97.1))
        )
        XCTAssertEqual(MapLink.parse("https://www.google.com/maps/search/?api=1&query=30.39%2C-97.72"), spot(30.39, -97.72))
        XCTAssertEqual(MapLink.parse("https://maps.google.com/?q=Ebisu+Austin"), .search("Ebisu Austin", near: nil))
    }

    func testANameBeforeTheLinkIsSkipped() {
        XCTAssertEqual(MapLink.parse("Ebisu\nhttps://maps.apple.com/?ll=30.39,-97.72&q=Ebisu"), spot(30.39, -97.72, "Ebisu"))
    }

    func testASpotWithoutANameIsNamedAfterItsCoordinates() {
        XCTAssertEqual(Place(link: nil, lat: 30.3912, lng: -97.7201).name, "30.39120, -97.72010")
        XCTAssertEqual(Place(link: "Ebisu", lat: 0, lng: 0).name, "Ebisu")
    }

    func testOtherTextIsNoLink() {
        for text in ["", "coffee", "8557 Research Blvd", "https://example.com/?q=30.39,-97.72", "https://notgoogle.com/maps/@1,2", "https://google.com/search?q=maps", "mailto:a", "geo:"] {
            XCTAssertNil(MapLink.parse(text), text)
        }
    }
}
