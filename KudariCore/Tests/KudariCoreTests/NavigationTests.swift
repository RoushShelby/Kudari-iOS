import XCTest
@testable import KudariCore

final class NavigationTests: XCTestCase {
    private func turn(_ type: String, _ modifier: String?, _ before: Int, _ after: Int, at: Double = 0, waypoint: Bool = false) -> RouteManeuver {
        RouteManeuver(type: type, modifier: modifier, bearingBefore: before, bearingAfter: after, roadName: "Test Rd",
                      distanceFromStartMeters: at, isWaypoint: waypoint)
    }

    // MARK: Pace notes

    func testGradesCornersLikePaceNotes() {
        XCTAssertEqual(PaceNoteGrader.grade(turn("turn", "slight left", 0, 335))?.grade, .six)
        XCTAssertEqual(PaceNoteGrader.grade(turn("turn", "right", 0, 90))?.grade, .square)
        XCTAssertEqual(PaceNoteGrader.grade(turn("turn", "sharp left", 0, 190))?.grade, .hairpin)
        XCTAssertEqual(PaceNoteGrader.grade(turn("turn", "left", 90, 0))?.callout, "Sq Left")
    }

    func testTheServersTurnTypeWinsOverBearings() {
        XCTAssertEqual(PaceNoteGrader.grade(turn("turn", "left", 0, 340))?.grade, .three)
        XCTAssertEqual(PaceNoteGrader.grade(turn("fork", "left", 0, 335))?.instruction, "Turn left")
        XCTAssertEqual(PaceNoteGrader.grade(turn("off ramp", "right", 0, 20))?.instruction, "Turn right")
        XCTAssertEqual(PaceNoteGrader.grade(turn("fork", "slight left", 0, 345))?.instruction, "Keep left")
        XCTAssertEqual(PaceNoteGrader.grade(turn("turn", "slight right", 0, 95))?.instruction, "Slight right")
        XCTAssertEqual(PaceNoteGrader.grade(turn("continue", "left", 0, 345))?.instruction, "Turn left")
    }

    func testExitsKeepTheirNumber() {
        var ramp = turn("off ramp", "slight right", 0, 12)
        ramp.exitNumber = "251"
        let note = PaceNoteGrader.grade(ramp)
        XCTAssertEqual(note?.instruction, "Take the exit on the right")
        XCTAssertEqual(note?.spokenInstruction, "Take exit 251 on the right")
    }

    func testSkipsDepartAndStraight() {
        XCTAssertNil(PaceNoteGrader.grade(turn("depart", nil, 0, 0)))
        XCTAssertNil(PaceNoteGrader.grade(turn("turn", "straight", 0, 2)))
        XCTAssertEqual(PaceNoteGrader.grade(turn("arrive", nil, 0, 0, waypoint: true))?.grade, .start)
        XCTAssertEqual(PaceNoteGrader.grade(turn("arrive", nil, 0, 0))?.grade, .finish)
    }

    func testTrackerFindsTheNextTurnAndTheOffset() throws {
        let points = (0...100).map { GeoPoint(lat: 37 + Double($0) * 0.0001, lng: -122) }
        let tracker = RouteProgressTracker(points: points, maneuvers: [turn("turn", "right", 0, 90, at: 555)])
        let match = try XCTUnwrap(tracker.match(lat: 37.002, lng: -122))
        XCTAssertLessThan(match.offsetMeters, 1)
        let guidance = try XCTUnwrap(tracker.guidance(at: match.alongMeters, offRoute: false))
        XCTAssertEqual(guidance.distanceToTurnMeters, 555 - match.alongMeters, accuracy: 0.5)
        XCTAssertGreaterThan(try XCTUnwrap(tracker.match(lat: 37.002, lng: -121.999)).offsetMeters, 80)
        XCTAssertEqual(try XCTUnwrap(tracker.point(at: 222.39)).lat, 37.002, accuracy: 1e-5)
    }

    func testDistancesAndTimes() {
        XCTAssertEqual(StageTimer.format(161_734), "2:41.7")
        XCTAssertEqual(StageTimer.spoken(161_734), "2 minutes 41.7 seconds")
        XCTAssertEqual(StageTimer.spoken(60_000), "1 minute 0 seconds")
        XCTAssertEqual(PaceNoteGrader.distance(87, metric: false), "280 ft")
        XCTAssertEqual(PaceNoteGrader.distance(152, metric: true), "150 m")
        XCTAssertEqual(TripInfo.timeLeft(5), "1 min")
        XCTAssertEqual(TripInfo.timeLeft(3900), "1 hr 5 min")
        XCTAssertEqual(TripInfo.distanceLeft(13.2 * 1609.344, metric: false), "13 mi")
        XCTAssertEqual(TripInfo.distanceLeft(152.4, metric: false), "500 ft")
        XCTAssertEqual(TripInfo.distanceLeft(3400, metric: true), "3.4 km")
        XCTAssertEqual(TripInfo.remainingSeconds(routeSeconds: 1200, routeMeters: 20_000, remainingMeters: 10_000), 600)
    }

    func testEverySignFitsItsSquare() {
        let grades: [PaceNoteGrade] = [.six, .five, .four, .three, .two, .one, .square, .hairpin, .keep, .exit, .roundabout, .straight]
        for grade in grades {
            for (side, angle) in [(PaceDirection.left, -90), (.right, 90)] {
                let sign = PaceSign(PaceNote(grade, side, angle))
                XCTAssertEqual(sign.head.count, 3)
                for p in sign.lines.joined() + sign.head {
                    XCTAssertTrue((0...1).contains(p.x) && (0...1).contains(p.y), "\(grade) \(side) \(p)")
                }
            }
        }
    }

    // MARK: Corners from the road's shape

    private func cornerRoute(radius: Double, right: Bool = true) -> [GeoPoint] {
        var points: [GeoPoint] = []
        let perLng = Geo.metersPerLng(at: 30.5)
        func add(_ x: Double, _ y: Double) { points.append(GeoPoint(lat: 30.5 + y / Geo.metersPerLat, lng: -97.8 + x / perLng)) }
        for y in stride(from: 0.0, to: 300, by: 10) { add(0, y) }
        let sign = right ? 1.0 : -1.0
        for i in 0...18 {
            let a = Double(i) * 5 * .pi / 180
            add(sign * (radius - radius * cos(a)), 300 + radius * sin(a))
        }
        for x in stride(from: 0.0, through: 300, by: 10) { add(sign * (radius + x), 300 + radius) }
        return points
    }

    func testFindsCorners() throws {
        let tight = StageCorners.find(cornerRoute(radius: 15))
        XCTAssertEqual(tight.count, 1)
        XCTAssertEqual(tight[0].note.direction, .right)
        XCTAssertTrue([.square, .one, .two].contains(tight[0].note.grade))
        XCTAssertTrue((230...330).contains(tight[0].atMeters))
        let fast = StageCorners.find(cornerRoute(radius: 140, right: false))
        XCTAssertEqual(fast.map { $0.note.direction }, [.left])
        XCTAssertTrue(StageCorners.find((0...60).map { GeoPoint(lat: 30.5 + Double($0) * 0.0001, lng: -97.8) }).isEmpty)
        XCTAssertEqual(StageCorners.grade(radius: 12, total: 170), .hairpin)
        XCTAssertEqual(StageCorners.grade(radius: 80, total: 45), .four)
        XCTAssertTrue(StageCorners.asManeuverNotes(cornerRoute(radius: 15), routerTurnsAt: [tight[0].atMeters + 10]).isEmpty)
    }

    // MARK: Voice

    private func guidance(
        _ grade: PaceNoteGrade, _ side: PaceDirection, _ distance: Double, into: PaceNote? = nil, cornerAt: Double = 5000, off: Bool = false
    ) -> Guidance {
        Guidance(note: PaceNote(grade, side, side == .left ? -90 : 90), distanceToTurnMeters: distance, roadName: "Main Street",
                 into: into, remainingMeters: 10_000 - cornerAt + distance, offRoute: off)
    }

    func testHighwayCalls() {
        let p = VoicePromptPlanner()
        func at(_ d: Double) -> String? { p.next(guidance(.square, .left, d), speedMph: 60, metric: false, rally: false, nowMs: 0) }
        XCTAssertNil(at(4000))
        XCTAssertEqual(at(3215), "In 2 miles, turn left onto Main Street.")
        XCTAssertNil(at(2000))
        XCTAssertEqual(at(800), "In half a mile, turn left onto Main Street.")
        XCTAssertNil(at(400))
        XCTAssertEqual(at(185), "Turn left onto Main Street.")
        XCTAssertNil(at(60))
    }

    func testStreetCallsAndWhatFollows() {
        let p = VoicePromptPlanner()
        let into = PaceNote(.square, .left, -90)
        func at(_ d: Double) -> String? { p.next(guidance(.square, .right, d, into: into), speedMph: 30, metric: false, rally: false, nowMs: 0) }
        XCTAssertNil(at(600))
        XCTAssertEqual(at(400), "In a quarter mile, turn right onto Main Street.")
        XCTAssertEqual(at(90), "Turn right onto Main Street, then turn left.")
    }

    // MARK: Following a route

    /// Out and back on one road: the car's direction and the last match tell which half it is on.
    func testOutAndBackOnTheSameRoad() throws {
        let out = (0...20).map { GeoPoint(lat: 30.5 + Double($0) * 0.001, lng: -97.8) }
        let tracker = RouteProgressTracker(points: out + out.dropLast().reversed(), maneuvers: [])
        func along(_ lat: Double, _ bearing: Double) throws -> Double {
            try XCTUnwrap(tracker.match(GeoPoint(lat: lat, lng: -97.8, speedMph: 30, bearing: bearing))).alongMeters
        }
        XCTAssertEqual(try along(30.505, 1), 556, accuracy: 5)
        XCTAssertEqual(try along(30.515, 1), 1668, accuracy: 5)
        XCTAssertEqual(try along(30.515, 180), 2780, accuracy: 5)
    }

    func testNoticesTurningAroundAndTurningOff() throws {
        let tracker = RouteProgressTracker(points: (0...20).map { GeoPoint(lat: 30.5 + Double($0) * 0.001, lng: -97.8) }, maneuvers: [])
        func left(_ lng: Double, _ mph: Double, _ bearing: Double) throws -> Bool {
            let fix = GeoPoint(lat: 30.505, lng: lng, speedMph: mph, bearing: bearing)
            return tracker.hasLeft(try XCTUnwrap(tracker.match(fix)), fix, accuracyMeters: 5)
        }
        XCTAssertFalse(try left(-97.8, 30, 1))
        XCTAssertTrue(try left(-97.8, 30, 180))
        XCTAssertFalse(try left(-97.8, 3, 180))
        XCTAssertTrue(try left(-97.7998, 20, 90))
        XCTAssertFalse(try left(-97.7998, 20, 5))
    }

    // MARK: Lights and stop signs

    /// North for about 550 m, a right turn at a light, then 500 m east with a stop sign on the way.
    func testTurnsAreMadeAtTheLight() throws {
        let route = (0...5).map { GeoPoint(lat: 30.5 + Double($0) * 0.001, lng: -97.8) } + (1...5).map { GeoPoint(lat: 30.505, lng: -97.8 + Double($0) * 0.001) }
        let answer = """
        {"elements":[
          {"type":"node","id":1,"lat":30.5049,"lon":-97.8,"tags":{"highway":"traffic_signals"}},
          {"type":"node","id":2,"lat":30.5025,"lon":-97.8,"tags":{"highway":"traffic_signals","traffic_signals":"ramp_meter"}},
          {"type":"node","id":3,"lat":30.505,"lon":-97.798,"tags":{"highway":"stop","direction":"forward"}},
          {"type":"node","id":4,"lat":30.505,"lon":-97.797,"tags":{"highway":"stop","direction":"backward"}},
          {"type":"node","id":5,"lat":30.503,"lon":-97.7995,"tags":{"highway":"stop"}},
          {"type":"way","id":9,"nodes":[7,3,4,8],"geometry":[{"lat":30.505,"lon":-97.8},{"lat":30.505,"lon":-97.798},{"lat":30.505,"lon":-97.797},{"lat":30.505,"lon":-97.795}],"tags":{"highway":"residential"}}
        ]}
        """
        let controls = try XCTUnwrap(RouteControls.parse(Data(answer.utf8), along: route))
        XCTAssertEqual(controls.map { $0.type }, [.trafficLight, .stopSign])
        XCTAssertNil(RouteControls.parse(Data("<html>".utf8), along: route))
        XCTAssertEqual(try XCTUnwrap(RouteControls.query(route)).components(separatedBy: "30.50").count, 4)

        let turn = RouteManeuver(lat: 30.505, lng: -97.8, type: "turn", modifier: "right", bearingBefore: 0, bearingAfter: 90, distanceFromStartMeters: 556)
        let tracker = RouteProgressTracker(points: route, maneuvers: [turn])
        XCTAssertNil(tracker.guidance(at: 400, offRoute: false)?.control)
        tracker.controls = controls
        let guidance = try XCTUnwrap(tracker.guidance(at: 400, offRoute: false))
        XCTAssertEqual(guidance.control, .trafficLight)
        XCTAssertTrue(guidance.isControlNext)
        XCTAssertEqual(VoicePromptPlanner.standardCall(guidance, nil, metric: false), "At the light, turn right.")
        XCTAssertEqual(VoicePromptPlanner.standardCall(guidance, 402, metric: false), "In a quarter mile, at the light, turn right.")
        XCTAssertEqual(VoicePromptPlanner.rallyCall(guidance, 30, metric: false), "Square right at the light.")

        // With another light on the way, "at the light" is only said while there is still time.
        tracker.controls = [RouteControl(type: .trafficLight, lat: 30.5042, lng: -97.8, alongMeters: 440)] + controls
        let early = try XCTUnwrap(tracker.guidance(at: 400, offRoute: false))
        XCTAssertFalse(early.isControlNext)
        XCTAssertEqual(VoicePromptPlanner.standardCall(early, nil, metric: false), "Turn right.")
    }

    func testRallyCalls() {
        let p = VoicePromptPlanner()
        let into = PaceNote(.square, .right, 90)
        func at(_ d: Double) -> String? { p.next(guidance(.four, .left, d, into: into), speedMph: 40, metric: true, rally: true, nowMs: 0) }
        XCTAssertEqual(at(790), "800 meters, 4 left.")
        XCTAssertNil(at(500))
        XCTAssertEqual(at(149), "150, 4 left into square right.")
        XCTAssertEqual(p.next(guidance(.hairpin, .right, 20, cornerAt: 6000), speedMph: 10, metric: true, rally: true, nowMs: 0), "Hairpin right.")
    }

    func testOffRouteIsSaidOnce() {
        let p = VoicePromptPlanner()
        let off = guidance(.three, .left, 500, off: true)
        XCTAssertEqual(p.next(off, speedMph: 30, metric: false, rally: false, nowMs: 0), "Rerouting.")
        XCTAssertNil(p.next(off, speedMph: 30, metric: false, rally: false, nowMs: 0))
    }

    func testPhrases() {
        let round = Guidance(note: PaceNote(.roundabout, .right, 30, roundaboutExit: 2), distanceToTurnMeters: 50)
        XCTAssertEqual(VoicePromptPlanner.standardCall(round, nil, metric: false), "At the roundabout, take the 2nd exit.")
        XCTAssertEqual(VoicePromptPlanner.rallyCall(round, 20, metric: true), "Roundabout, exit 2.")
        XCTAssertEqual(VoicePromptPlanner.standardCall(guidance(.finish, .straight, 800), 800, metric: false),
                       "In half a mile, you will arrive at your destination.")
        for (meters, metric, text) in [
            (152.4, false, "500 feet"), (2414, false, "1.5 miles"), (203, true, "200 meters"), (2500, true, "2.5 kilometers"),
            (3190, false, "2 miles"), (300, false, "1,000 feet"), (19_500, false, "12 miles")
        ] {
            XCTAssertEqual(VoicePromptPlanner.spokenDistance(meters, metric: metric), text)
        }
        XCTAssertEqual([1, 2, 3, 4, 11, 12, 21, 22].map(VoicePromptPlanner.ordinal), ["1st", "2nd", "3rd", "4th", "11th", "12th", "21st", "22nd"])
    }

    // MARK: Routes

    private let answer = """
    {"code":"Ok","routes":[{"distance":1000,"duration":90,"geometry":{"type":"LineString","coordinates":[[-97.8,30.5],[-97.8,30.505],[-97.795,30.505]]},
     "legs":[{"steps":[
       {"distance":556,"name":"Main Street","maneuver":{"location":[-97.8,30.5],"type":"depart","bearing_before":0,"bearing_after":0}},
       {"distance":444,"name":"","ref":"US 183","exits":"251;252","destinations":"North;South","intersections":[{"classes":["toll"]}],
        "maneuver":{"location":[-97.8,30.505],"type":"turn","modifier":"right","bearing_before":0,"bearing_after":90}},
       {"distance":0,"maneuver":{"location":[-97.795,30.505],"type":"arrive","bearing_before":90,"bearing_after":0}}]}]}]}
    """

    func testReadsARouteAnswer() throws {
        let route = try XCTUnwrap(Routing.parse(Data(answer.utf8))?.first)
        XCTAssertEqual(route.points.count, 3)
        XCTAssertTrue(route.usesTolls)
        XCTAssertEqual(route.maneuvers.map { $0.type }, ["depart", "turn", "arrive"])
        XCTAssertEqual(route.maneuvers[1].distanceFromStartMeters, 556)
        XCTAssertEqual(route.maneuvers[1].roadName, "US 183")
        XCTAssertEqual(route.maneuvers[1].exitNumber, "251")
        XCTAssertEqual(route.maneuvers[1].destinations, "North, South")
        XCTAssertEqual(route.mainRoad, "Main Street")
        XCTAssertNil(Routing.parse(Data("{\"code\":\"NoRoute\"}".utf8)))
        XCTAssertNil(Routing.parse(Data("<html>".utf8)))
    }

    func testRequests() {
        let stops = [Stage.Spot(lat: 30.5, lng: -97.8), Stage.Spot(lat: 30.6, lng: -97.7)]
        XCTAssertTrue(Routing.osrmURL(stops).absoluteString.contains("driving/-97.800000,30.500000;-97.700000,30.600000?"))
        let body = String(decoding: Routing.valhallaBody(stops, avoidTolls: true), as: UTF8.self)
        XCTAssertTrue(body.contains("use_tolls"))
        XCTAssertEqual(PlaceSearch.photonURL("h+m & co", near: nil)?.query, "q=h%2Bm%20%26%20co&limit=10&lang=en")
    }

    func testPolyline6() {
        // Two points, one step east and north, as Valhalla writes them.
        XCTAssertEqual(Routing.decodePolyline6("_ibE_ibE").first.map { [$0.lat, $0.lng] }, [0.1, 0.1])
        XCTAssertTrue(Routing.decodePolyline6("_ib").isEmpty)
    }

    func testLeavingTheRouteAsksForANewOneThenArrives() throws {
        let route = try XCTUnwrap(Routing.parse(Data(answer.utf8))?.first)
        let f = RouteFollower(route: route)
        func fix(_ lat: Double, _ lng: Double, _ s: Int64) -> Bool {
            f.onFix(GeoPoint(lat: lat, lng: lng, speedMph: 30, bearing: 1, timestampMs: s * 1000), accuracyMeters: 5)
        }
        XCTAssertFalse(fix(30.502, -97.8, 100))
        XCTAssertEqual(f.guidance?.note.instruction, "Turn right")
        XCTAssertFalse(fix(30.502, -97.81, 101))
        XCTAssertFalse(fix(30.502, -97.81, 102))
        XCTAssertTrue(fix(30.502, -97.81, 103))
        XCTAssertFalse(fix(30.502, -97.81, 104))
        XCTAssertTrue(f.isOffRoute)
        XCTAssertFalse(fix(30.505, -97.7951, 110))
        XCTAssertTrue(f.hasArrived)
    }

    func testReadsPlaces() {
        let json = """
        {"features":[
          {"geometry":{"coordinates":[-97.8,30.5]},"properties":{"name":"Taco Place","housenumber":"12","street":"Main St","city":"Springfield","state":"Illinois"}},
          {"geometry":{"coordinates":[-97.8001,30.5]},"properties":{"name":"taco place"}},
          {"geometry":{"coordinates":[-97.9,30.5]},"properties":{"housenumber":"9","street":"Oak Dr","town":"Springfield"}},
          {"geometry":{"coordinates":[]},"properties":{}}]}
        """
        let places = PlaceSearch.parsePhoton(Data(json.utf8))
        XCTAssertEqual(places.map { $0.name }, ["Taco Place", "taco place", "9 Oak Dr"])
        XCTAssertEqual(places[0].address, "12 Main St, Springfield, Illinois")
        XCTAssertEqual(PlaceSearch.merge(places, places).count, 2)
    }

    func testAnyPlaceOfAKindComesClosestFirst() {
        for text in ["coffee", "Gas stations near me", "nearest pharmacy"] { XCTAssertTrue(PlaceSearch.isForAnyPlace(text), text) }
        for text in ["Starbucks", "Park Avenue", "123 Main St"] { XCTAssertFalse(PlaceSearch.isForAnyPlace(text), text) }
        let far = Place(name: "Far", lat: 30.3, lng: -97.7), near = Place(name: "Near", lat: 30.21, lng: -97.7)
        XCTAssertEqual(PlaceSearch.closestFirst([far, near], to: Stage.Spot(lat: 30.2, lng: -97.7)), [near, far])
    }
}
