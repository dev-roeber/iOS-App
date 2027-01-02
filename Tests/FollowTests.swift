import XCTest
@testable import TrackerCore

final class FollowTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    private func place(_ east: Double, _ north: Double) -> (lat: Double, lon: Double) {
        (53 + north / 111_195, 8 + east / (111_195 * cos(53 * Double.pi / 180)))
    }
    private func way(_ corners: [(Double, Double)], step: Double = 20) -> [(lat: Double, lon: Double)] {
        zip(corners, corners.dropFirst()).flatMap { a, b -> [(lat: Double, lon: Double)] in
            let count = max(1, Int(hypot(b.0 - a.0, b.1 - a.1) / step))
            return (0...count).map { place(a.0 + (b.0 - a.0) * Double($0) / Double(count), a.1 + (b.1 - a.1) * Double($0) / Double(count)) }
        }
    }

    func testFollowsALoopAndArrives() throws {
        let line = way([(0, 0), (1000, 0), (1000, 1000), (0, 1000), (0, 0)])
        var guide = RouteGuide(try XCTUnwrap(FollowRoute(name: "Runde", places: line)))
        XCTAssertEqual(guide.metres, 4000, accuracy: 15)
        // Start and end lie in the same place: at first everything is still ahead.
        XCTAssertNil(guide.add(lat: line[0].lat, lon: line[0].lon, accuracy: 10))
        XCTAssertEqual(guide.remaining, 4000, accuracy: 20)
        var events: [RouteGuide.Event] = []
        for spot in line { if let event = guide.add(lat: spot.lat, lon: spot.lon, accuracy: 10) { events.append(event) } }
        XCTAssertEqual(events, [.arrived])
        XCTAssertLessThan(guide.remaining, 30)
    }

    func testThereAndBackKeepsTheOrder() throws {
        let line = way([(0, 0), (2000, 0), (0, 0)])
        var guide = RouteGuide(try XCTUnwrap(FollowRoute(name: "", places: line)))
        for spot in way([(0, 0), (1000, 0)]) { _ = guide.add(lat: spot.lat, lon: spot.lon, accuracy: 10) }
        XCTAssertEqual(guide.progress, 1000, accuracy: 15)
        for spot in way([(1000, 0), (2000, 0), (1000, 0)]) { _ = guide.add(lat: spot.lat, lon: spot.lon, accuracy: 10) }
        XCTAssertEqual(guide.progress, 3000, accuracy: 30)
    }

    func testLeavesAndComesBack() throws {
        let route = try XCTUnwrap(FollowRoute(name: "", places: way([(0, 0), (3000, 0)])))
        var guide = RouteGuide(route)
        func at(_ x: Double, _ y: Double, _ accuracy: Double = 10) -> RouteGuide.Event? {
            let p = place(x, y)
            return guide.add(lat: p.lat, lon: p.lon, accuracy: accuracy)
        }
        // Not there yet: says how far, but does not warn.
        XCTAssertNil(at(0, 400)); XCTAssertNil(at(0, 300))
        XCTAssertEqual(try XCTUnwrap(guide.beside), 300, accuracy: 3)
        XCTAssertNil(at(100, 0))
        XCTAssertNil(guide.beside)
        XCTAssertNil(at(200, 80))
        XCTAssertNil(guide.beside)
        guard case .left(let metres)? = at(210, 80) else { return XCTFail("two positions beside the way") }
        XCTAssertEqual(metres, 80, accuracy: 2)
        XCTAssertNil(at(300, 40))
        XCTAssertEqual(try XCTUnwrap(guide.beside), 40, accuracy: 2)
        XCTAssertEqual(at(300, 20), .back)
        // Poor reception: 80 m are within twice the accuracy.
        XCTAssertNil(at(310, 80, 45)); XCTAssertNil(at(320, 80, 45))
        XCTAssertNil(guide.beside)
        // A jump close to the end is not "arrived".
        XCTAssertNil(at(2990, 0))
        XCTAssertLessThan(guide.remaining, 30)
        XCTAssertFalse(guide.arrived)
        let back = RouteGuide(route, reversed: true)
        XCTAssertEqual(back.metres, guide.metres, accuracy: 0.01)
    }

    func testSameWay() {
        func track(_ corners: [(Double, Double)], _ day: Double, north: Double = 0) -> MapWay {
            let places = way(corners.map { ($0.0, $0.1 + north) })
            let metres = RouteGuide.marks(places.flatMap { [$0.lat, $0.lon] }).last!
            return MapWay(track: UUID(), local: false, history: false,
                          way: Way(start: t0 + day * 86400, metres: metres, places: places.flatMap { [Float($0.lat), Float($0.lon)] }))!
        }
        let bend = [(0.0, 0.0), (1000, 0), (1000, 800)]
        let own = track(bend, 0), again = track(bend, 7, north: 25), other = track([(0, 0), (0, 1800)], 8), back = track(bend.reversed(), 9)
        let beside = track(bend, 10, north: 120)
        let book = MapBook([own, again, other, back, beside], calendar: .current)
        let found = SameWay.find(own.track, in: book) { $0.id == own.track ? 1300 : 1200 }
        XCTAssertEqual(found?.trips.map(\.id), [again.track, own.track])
        XCTAssertEqual(found?.best?.id, again.track)
        XCTAssertEqual(found?.mean, 1250)
        XCTAssertNil(SameWay.find(other.track, in: book) { _ in 1000 })
    }

    func testTrimKeepsGapsAndStartsAtZero() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SyncStore(root: root), id = UUID()
        func points(_ range: Range<Int>) -> [GPSPoint] {
            range.map { GPSPoint(id: UUID(), recordedAt: t0 + Double($0) * 10, latitude: 53 + Double($0) * 0.001, longitude: 8, horizontalAccuracy: 5, altitude: nil, speed: nil) }
        }
        try store.recordBatch(points(0..<5), recording: id, handoff: false)
        try store.breakSequence(of: id)
        try store.recordBatch(points(5..<10), recording: id, handoff: false)
        XCTAssertTrue(try store.trim(id, from: t0 + 20, to: t0 + 70))
        let left = try XCTUnwrap(store.localRecordings().first)
        XCTAssertEqual(left.points.map(\.seq), [0, 1, 2, 4, 5, 6])
        XCTAssertEqual(left.first, t0 + 20)
        XCTAssertEqual(store.state.nextSeq[id], 7)
        // One point is no way; a part on the server must stay.
        XCTAssertFalse(try store.trim(id, from: t0 + 20, to: t0 + 20))
        try store.update { $0.outbox.removeFirst() }
        XCTAssertFalse(store.canTrim(id))
    }

    func testYearAgainstTheYearBefore() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d))! }
        let days = [day(2025, 1, 2): DayBook.Sum(metres: 5000), day(2025, 7, 1): DayBook.Sum(metres: 9000),
                    day(2026, 1, 1): DayBook.Sum(metres: 3000), day(2026, 3, 30): DayBook.Sum(metres: 8000), day(2026, 3, 31): DayBook.Sum(metres: 1000)]
        let story = try XCTUnwrap(YearStory.make(days, year: 2026, today: day(2026, 4, 1) + 3600, calendar: calendar))
        XCTAssertEqual(story.line.count, 91)
        XCTAssertEqual(story.metres, 12000)
        XCTAssertEqual(story.activeDays, 3)
        XCTAssertEqual(story.longestDay, day(2026, 3, 30))
        XCTAssertEqual(story.bestMonth, 3)
        XCTAssertEqual(story.before.count, 365)
        XCTAssertEqual(story.beforeMetres, 5000)
        XCTAssertNil(YearStory.make(days, year: 2024, today: day(2026, 4, 1), calendar: calendar))
    }

    func testFilesWithoutTimesAreTours() throws {
        func parse(_ text: String, _ name: String) throws -> [ImportedTrack] { try TrackImporter.parse(data: Data(text.utf8), filename: name) }
        let tour = try parse("<gpx><wpt lat=\"1\" lon=\"1\"/><trk><name>Harz</name><trkseg><trkpt lat=\"51.8\" lon=\"10.6\"/><trkpt lat=\"51.81\" lon=\"10.6\"/></trkseg></trk></gpx>", "a.gpx")
        XCTAssertEqual(tour.map(\.planned), [true])
        XCTAssertEqual(tour.first?.name, "Harz")
        // Single points without a time in a dated file fall away instead of getting today's date.
        let mixed = try parse("<gpx><trk><trkseg><trkpt lat=\"51.8\" lon=\"10.6\"><time>2026-05-01T10:00:00Z</time></trkpt><trkpt lat=\"51.81\" lon=\"10.6\"/></trkseg></trk></gpx>", "b.gpx")
        XCTAssertEqual(mixed.map(\.planned), [false])
        XCTAssertEqual(mixed.first?.fixes.count, 1)
        let track = try parse("<kml xmlns:gx=\"x\"><Placemark><gx:Track><when>2026-05-01T10:00:00Z</when><when>2026-05-01T10:01:00Z</when><gx:coord>10.6 51.8 200</gx:coord><gx:coord>10.6 51.81 210</gx:coord></gx:Track></Placemark></kml>", "c.kml")
        XCTAssertEqual(track.first?.fixes.map(\.altitude), [200, 210])
        XCTAssertEqual(track.first?.planned, false)
        let lines = try parse("{\"type\":\"Feature\",\"properties\":{\"coordTimes\":[[\"2026-05-01T10:00:00Z\"],[\"2026-05-01T10:01:00Z\"]]},\"geometry\":{\"type\":\"MultiLineString\",\"coordinates\":[[[10.6,51.8]],[[10.6,51.81]]]}}", "d.geojson")
        XCTAssertEqual(lines.first?.fixes.count, 2)
        XCTAssertEqual(lines.first?.planned, false)
    }
}
