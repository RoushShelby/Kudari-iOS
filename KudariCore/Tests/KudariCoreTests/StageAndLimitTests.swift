import XCTest
@testable import KudariCore

final class StageAndLimitTests: XCTestCase {
    // MARK: Stages

    private let stage = Stage(name: "Hill & Dale <Stage>", start: .init(lat: 30.5, lng: -97.8), finish: .init(lat: 30.52, lng: -97.8),
                              via: [.init(lat: 30.51, lng: -97.8)])

    /// Drives the stage north, one fix a second, and returns the events.
    private func run(_ timer: StageTimer, mph: Double, limit: ActiveLimit? = nil, from: Int64 = 0) -> [StageTimer.Event] {
        var lat = 30.499
        var t = from
        var events: [StageTimer.Event] = []
        while lat < 30.521 {
            t += 1000
            lat += mph * 0.44704 / 111_195
            if let e = timer.onFix(GeoPoint(lat: lat, lng: -97.8, speedMph: mph, bearing: 1, timestampMs: t), limit: limit) { events.append(e) }
        }
        return events
    }

    func testTimesARunAndComparesTheNext() throws {
        var stage = self.stage
        let first = run(StageTimer(stage), mph: 40)
        XCTAssertEqual(first.first, .started)
        guard case .finished(let slow)? = first.last else { return XCTFail("No finish") }
        XCTAssertEqual(Double(slow.timeMs) / 1000, 2224 / 17.88, accuracy: 5)
        XCTAssertFalse(slow.overLimit)
        XCTAssertTrue(stage.record(slow))

        let faster = StageTimer(stage)
        guard case .finished(let quick)? = run(faster, mph: 50).last else { return XCTFail("No finish") }
        XCTAssertLessThan(try XCTUnwrap(faster.deltaMs), -10_000)
        XCTAssertTrue(stage.record(quick))
        XCTAssertFalse(stage.record(slow))
        XCTAssertEqual(stage.runs, 3)
        XCTAssertEqual(stage.bestMs, quick.timeMs)
        XCTAssertEqual(stage.lastMs, slow.timeMs)
        XCTAssertEqual(try JSONDecoder().decode(Stage.self, from: JSONEncoder().encode(stage)), stage)
    }

    func testAShortBurstOverTheLimitIsForgivenButNotALongOne() {
        XCTAssertTrue(run(StageTimer(stage), mph: 50, limit: ActiveLimit(mph: 40, known: true)).contains(.overLimit))
        XCTAssertFalse(run(StageTimer(stage), mph: 50, limit: ActiveLimit(mph: 40, known: false)).contains(.overLimit))
        XCTAssertFalse(run(StageTimer(stage), mph: 42, limit: ActiveLimit(mph: 40, known: true)).contains(.overLimit))
    }

    func testReplayPositionsAndGap() {
        func trace(_ secondsPerPoint: Int64) -> [TracePoint] {
            (0..<50).map { TracePoint(lat: 30.5 + Double($0) * 0.00009, lng: -97.8, tMs: Int64($0) * secondsPerPoint * 1000) }
        }
        let best = trace(1)
        XCTAssertEqual(TracePoint.at(best, 1500)!.lat, (best[1].lat + best[2].lat) / 2, accuracy: 1e-9)
        XCTAssertEqual(TracePoint.at(best, -5), best.first)
        XCTAssertEqual(TracePoint.at(best, 999_999), best.last)
        XCTAssertEqual(TracePoint.gap(best: best, latest: trace(2), at: 20_000), 10_000)
        XCTAssertNil(TracePoint.gap(best: [], latest: best, at: 0))
    }

    // MARK: GPX

    func testGpxRoundTrips() throws {
        let parsed = try XCTUnwrap(GpxCodec.parse(Data(GpxCodec.gpx(for: stage).utf8)))
        XCTAssertEqual(parsed.points, [stage.start] + stage.via + [stage.finish])
        let back = GpxCodec.stage(from: parsed, fallbackName: "x")
        XCTAssertEqual(back.via, stage.via)

        var trip = Trip(title: "A & B", createdAtMs: 1_766_000_000_000)
        trip.durationSeconds = 10
        trip.routePoints = [RoutePoint(lat: 1, lng: 2, speed: 10), RoutePoint(lat: 1.1, lng: 2.1, speed: 20)]
        let xml = GpxCodec.gpx(for: trip)
        XCTAssertTrue(xml.contains("<time>2025-12-17T19:33:30Z</time>"))
        XCTAssertEqual(GpxCodec.parse(Data(xml.utf8))?.points.count, 2)
        XCTAssertEqual(GpxCodec.parse(Data(xml.utf8))?.name, "A & B")
    }

    func testGpxRejectsJunk() {
        XCTAssertEqual(GpxCodec.parse(Data("<gpx><rte><rtept lat=\"1.0\" lon=\"2.0\"/><rtept lat=\"1.1\" lon=\"2.1\"/></rte></gpx>".utf8))?.points.count, 2)
        XCTAssertNil(GpxCodec.parse(Data("<gpx><trk><trkseg><trkpt lat=\"99\" lon=\"2\"/></trkseg></trk></gpx>".utf8)))
        XCTAssertNil(GpxCodec.parse(Data("not xml".utf8)))
    }

    // MARK: Speed limits

    func testReadsMaxspeedTags() {
        XCTAssertEqual(RoadData.maxspeed("45 mph"), 45)
        XCTAssertEqual(RoadData.maxspeed("50"), 30)
        XCTAssertEqual(RoadData.maxspeed("35 mph;25 mph"), 35)
        for junk in ["signals", "none", "", "-5 mph", nil] { XCTAssertNil(RoadData.maxspeed(junk)) }
    }

    private let overpass = """
    {"elements":[
      {"type":"way","id":1,"nodes":[10,11,12],"geometry":[{"lat":30.500,"lon":-97.800},{"lat":30.505,"lon":-97.800},{"lat":30.510,"lon":-97.800}],
       "tags":{"highway":"primary","name":"Bell Blvd","maxspeed":"50 mph"}},
      {"type":"way","id":2,"nodes":[12,13],"geometry":[{"lat":30.510,"lon":-97.800},{"lat":30.515,"lon":-97.800}],
       "tags":{"highway":"primary","name":"Bell Boulevard"}},
      {"type":"way","id":3,"nodes":[20,21],"geometry":[{"lat":30.500,"lon":-97.790},{"lat":30.505,"lon":-97.790}],"tags":{"highway":"footway"}},
      {"type":"way","id":4,"nodes":[30,31],"geometry":[{"lat":30.500,"lon":-97.780},{"lat":30.505,"lon":-97.780}],
       "tags":{"highway":"residential","name":"Quiet Ln"}},
      {"type":"way","id":5,"nodes":[40,41],"geometry":[{"lat":30.500,"lon":-97.7998},{"lat":30.505,"lon":-97.7998}],
       "tags":{"highway":"tertiary","name":"Frontage Rd","maxspeed":"35 mph"}}
    ]}
    """

    private func tile() throws -> RoadTile { RoadTile(ways: try XCTUnwrap(RoadData.parse(Data(overpass.utf8)))) }

    private func drive(_ t: SpeedLimitTracker, _ lat: Double, _ lng: Double, fixes: Int = 4, from: Int64 = 0) throws -> SpeedLimitReading {
        let tile = try self.tile()
        return (0..<fixes).map { i in
            t.onFix(GeoPoint(lat: lat + Double(i) * 0.00005, lng: lng, speedMph: 40, bearing: 0.5), accuracyMeters: 5,
                    tiles: [tile], nowMs: from + 1000 * Int64(i))
        }.last!
    }

    func testPostedInferredAndEstimatedLimits() throws {
        XCTAssertEqual(try tile().ways.map { $0.id }, [1, 2, 4, 5])
        let posted = try drive(SpeedLimitTracker(), 30.502, -97.80001)
        XCTAssertEqual(posted, SpeedLimitReading(mph: 50, source: .posted, roadName: "Bell Blvd"))
        let inferred = try drive(SpeedLimitTracker(), 30.512, -97.80001)
        XCTAssertEqual(inferred, SpeedLimitReading(mph: 50, source: .inferred, roadName: "Bell Boulevard"))
        let estimate = try drive(SpeedLimitTracker(), 30.502, -97.78001)
        XCTAssertEqual(estimate.source, .estimate)
        XCTAssertEqual(estimate.active, ActiveLimit(mph: 30, known: false))
    }

    func testALimitPutRightCountsForTheWholeRoad() throws {
        let t = SpeedLimitTracker()
        XCTAssertFalse(t.fix(mph: 45, tiles: [try tile()]))
        _ = try drive(t, 30.502, -97.78001)
        XCTAssertTrue(t.fix(mph: 25, tiles: [try tile()]))
        XCTAssertEqual(try drive(t, 30.502, -97.78001).active, ActiveLimit(mph: 25, known: true))
        XCTAssertTrue(t.isFixed)
        XCTAssertTrue(t.fix(mph: nil, tiles: [try tile()]))
        XCTAssertEqual(try drive(t, 30.502, -97.78001).source, .estimate)

        // The untagged end of Bell Boulevard takes over what its start was changed to.
        let bell = SpeedLimitTracker()
        _ = try drive(bell, 30.502, -97.80001)
        XCTAssertTrue(bell.fix(mph: 40, tiles: [try tile()]))
        XCTAssertEqual(bell.fixes, [1: 40])
        XCTAssertEqual(try drive(bell, 30.512, -97.80001).mph, 40)
    }

    func testOneStrayFixDoesNotJumpToTheParallelRoad() throws {
        let t = SpeedLimitTracker()
        XCTAssertEqual(try drive(t, 30.502, -97.80001).mph, 50)
        XCTAssertEqual(try drive(t, 30.503, -97.7998, fixes: 1, from: 5000).mph, 50)
        XCTAssertEqual(try drive(t, 30.5031, -97.7998, fixes: 3, from: 6000).mph, 35)
    }

    func testErrorPagesAreNotEmptyTiles() {
        XCTAssertNil(RoadData.parse(Data("<html>busy</html>".utf8)))
        XCTAssertNil(RoadData.parse(Data("{\"elements\":[],\"remark\":\"runtime error: out of memory\"}".utf8)))
        XCTAssertEqual(RoadData.parse(Data("{\"elements\":[]}".utf8))?.count, 0)
    }

    func testTiles() {
        XCTAssertEqual(RoadData.tiles(around: 30.51, -97.81).count, 1)
        XCTAssertEqual(RoadData.tiles(around: 30.5001, -97.8001).count, 4)
        XCTAssertTrue(RoadData.TileKey(lat: 30.51, lng: -97.81).query.contains("(30.50000,-97.82000,30.52000,-97.80000)"))
    }
}
