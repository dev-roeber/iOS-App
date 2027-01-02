import Foundation
import XCTest
@testable import TrackerCore

final class MapCoreTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    private func way(_ start: Date, _ places: [Float] = [53, 8, 53.01, 8], track: UUID = UUID(), history: Bool = false) -> MapWay {
        MapWay(track: track, local: false, history: history, way: Way(start: start, metres: 1112, places: places))!
    }

    func testPeriodsAndTheirNeighbours() {
        let book = MapBook([way(at(2022, 8, 14)), way(at(2014, 3, 5)), way(at(2022, 8, 14, 15)), way(at(2022, 9, 1, 0)), way(at(2026, 12, 31, 23))], calendar: calendar)
        XCTAssertEqual(book.order.count, 4)
        XCTAssertEqual(book.ways(in: .year(2022), calendar: calendar).count, 3)
        XCTAssertEqual(book.ways(in: .month(2022, 8), calendar: calendar).count, 2)
        XCTAssertEqual(book.ways(in: .day(2022, 9, 1), calendar: calendar).count, 1)
        XCTAssertEqual(book.ways(in: .all, calendar: calendar).count, 5)
        XCTAssertEqual(book.days[calendar.startOfDay(for: at(2022, 8, 14))], .init(metres: 2224, ways: 2))
        let next = { (s: MapSpan, f: Bool) in s.neighbour(f, days: book.order, calendar: self.calendar) }
        XCTAssertEqual(next(.year(2022), false), .year(2014))
        XCTAssertEqual(next(.year(2022), true), .year(2026))
        XCTAssertEqual(next(.month(2022, 8), true), .month(2022, 9))
        XCTAssertEqual(next(.day(2022, 8, 14), false), .day(2014, 3, 5))
        XCTAssertNil(next(.day(2026, 12, 31), true))
        XCTAssertNil(next(.all, true))
    }

    func testCalendarOfDays() {
        let day = { (y: Int, m: Int, d: Int) in self.at(y, m, d, 0) }
        let table = DayTable([day(2014, 3, 5): 1200, day(2014, 3, 31): 800, day(2014, 9, 1): 5000, day(2026, 12, 31): 20_000, day(2026, 12, 30): 0, day(2027, 1, 2): 40], calendar: calendar)
        XCTAssertEqual(table.months, [day(2014, 3, 1), day(2014, 9, 1), day(2026, 12, 1), day(2027, 1, 1)])
        XCTAssertEqual(table.years, [2027, 2026, 2014])
        XCTAssertEqual(table.byMonth[day(2014, 3, 1)], .init(metres: 2000, days: 2))
        XCTAssertEqual(table.byYear[2014], .init(metres: 7000, days: 3))
        XCTAssertNil(table.days[day(2026, 12, 30)])
        XCTAssertEqual(table.neighbour(of: day(2014, 9, 1), forward: true), day(2026, 12, 1))
        XCTAssertNil(table.neighbour(of: day(2014, 3, 1), forward: false))
        XCTAssertEqual(table.month(in: 2014, like: day(2026, 12, 1), calendar: calendar), day(2014, 9, 1))
        XCTAssertEqual(table.month(in: 2014, like: day(2027, 1, 1), calendar: calendar), day(2014, 3, 1))
        XCTAssertEqual(table.start(for: .newest, calendar: calendar), day(2027, 1, 1))
        XCTAssertEqual(table.start(for: .year(2014), calendar: calendar), day(2014, 9, 1))
        XCTAssertEqual(table.start(for: .day(2014, 3, 31), calendar: calendar), day(2014, 3, 1))
        XCTAssertNil(DayTable().start(for: .all, calendar: calendar))
        let german = Locale(identifier: "de_DE")
        XCTAssertEqual([20, 4_230, 9_960, 1_234_000].map { DayTable.short($0, miles: false, locale: german) }, ["•", "4,2", "10", "1234"])
    }

    func testAWayAcrossMidnightBelongsToBothDays() {
        let start = at(2026, 7, 1, 23).addingTimeInterval(1800)
        let points = (0..<61).map { TrackPoint(segment: 0, seq: $0, time: start + Double($0) * 60, lat: 53 + Double($0) * 0.001, lon: 8, altitude: nil) }
        let ways = Way.make(points, calendar: calendar)
        XCTAssertEqual(ways.map(\.start), [start, at(2026, 7, 2, 0)])
        XCTAssertEqual(ways.reduce(0) { $0 + $1.metres }, 60 * 111.2, accuracy: 10)
        // The line has no hole.
        XCTAssertEqual(Array(ways[0].places.suffix(2)), Array(ways[1].places.prefix(2)))
        XCTAssertEqual(Way.make(Array(points.prefix(30)), calendar: calendar).count, 1)
        XCTAssertEqual(Way.make(Array(points.prefix(31)), calendar: calendar).count, 1)
    }

    func testNewestLeavesOutHistories() {
        let old = (0..<100).map { way(at(2020, 1, 1).addingTimeInterval(Double($0) * 86400), history: true) }
        XCTAssertEqual(MapBook(old, calendar: calendar).ways(in: .newest, calendar: calendar).count, 60)
        let track = UUID()
        // One track in three pieces counts once.
        let own = (0..<70).map { way(at(2026, 1, 1).addingTimeInterval(Double($0) * 86400)) } + (0..<3).map { way(at(2026, 6, 1, 8 + $0), track: track) }
        let found = MapBook(old + own, calendar: calendar).ways(in: .newest, calendar: calendar)
        XCTAssertEqual(Set(found.map(\.track)).count, 60)
        XCTAssertEqual(found.count, 62)
        XCTAssertEqual(MapBook().ways(in: .newest, calendar: calendar).count, 0)
    }

    func testWhenWasIHere() {
        let east = way(at(2024, 5, 1), [53, 8.1, 53.01, 8.1])
        let book = MapBook([way(at(2022, 8, 14)), way(at(2022, 8, 14, 18)), way(at(2023, 1, 2)), east], calendar: calendar)
        // 100 metres east of the middle of the first line, between two points.
        let lon = 8 + 100 / (111_195 * cos(53.005 * .pi / 180))
        XCTAssertEqual(book.visits(lat: 53.005, lon: lon, within: 150), [calendar.startOfDay(for: at(2023, 1, 2)), calendar.startOfDay(for: at(2022, 8, 14))])
        XCTAssertEqual(book.visits(lat: 53.005, lon: lon, within: 90), [])
        XCTAssertEqual(try XCTUnwrap(book.ways[0].distance(lat: 53.005, lon: lon, within: 150)), 100, accuracy: 1)
        XCTAssertEqual(book.visits(lat: 53.005, lon: 8.05, within: 25_000).count, 3)
    }

    func testReplayRunsByDistance() throws {
        let replay = Replay([way(at(2022, 1, 1)), way(at(2022, 1, 2), [54, 9, 54.01, 9])])
        XCTAssertEqual(replay.metres, 2224)
        XCTAssertEqual(replay.seconds, 20.4, accuracy: 0.001)
        let quarter = try XCTUnwrap(replay.spot(0.25))
        XCTAssertEqual(quarter.index, 0)
        XCTAssertEqual(quarter.share, 0.5, accuracy: 0.001)
        XCTAssertEqual(quarter.lat, 53.005, accuracy: 0.0001)
        let end = try XCTUnwrap(replay.spot(1))
        XCTAssertEqual(end.index, 1)
        XCTAssertEqual(end.lat, 54.01, accuracy: 0.0001)
        XCTAssertEqual(replay.spot(0)?.index, 0)
        XCTAssertNil(Replay([]).spot(0.5))
    }

    func testRadarKeepsOnlyRain() {
        let times = Radar.times(now: Date(timeIntervalSince1970: 1_798_000_123))
        XCTAssertEqual(times.count, 12)
        XCTAssertTrue(times.allSatisfy { Int($0.timeIntervalSince1970) % 300 == 0 })
        XCTAssertTrue(Radar.url(times[0]).absoluteString.contains("Niederschlagsradar"))
        // Rain, grey range, pink border, nothing.
        var pixels: [UInt8] = [1, 153, 52, 255, 38, 38, 38, 77, 251, 0, 255, 249, 0, 0, 0, 0]
        Radar.recolor(&pixels)
        XCTAssertEqual(pixels[3], 165)
        XCTAssertEqual(Array(pixels[4...]), [UInt8](repeating: 0, count: 12))
    }

    func testPhotosWithPlaceWithoutDoublesAndPrivacyZones() {
        let day = at(2022, 8, 14), book = MapBook([way(day)], calendar: calendar)
        func photo(_ id: String, _ time: Date, _ lat: Double = 53.005, _ lon: Double = 8.001) -> PhotoCandidate { .init(id: id, taken: time, lat: lat, lon: lon) }
        let list = [photo("a", day), photo("far", day, 53.005, 8.2), photo("other day", at(2022, 8, 15)), photo("known", day.addingTimeInterval(60)),
                    photo("home", day, 53.0001, 8), photo("b", day.addingTimeInterval(300))]
        let known = [(taken: day.addingTimeInterval(61), lat: 53.005, lon: 8.001)], home = [SyncZone(lat: 53, lon: 8, radius: 100)]
        let found = PhotoChoice.make(list, range: MapSpan.year(2022).interval(calendar), onWays: true, book: book, existing: known, zones: home, calendar: calendar)
        XCTAssertEqual(found.photos.map(\.id), ["b", "a"])
        XCTAssertEqual(found.inZones, 1)
        XCTAssertEqual(found.known, 1)
        XCTAssertEqual(PhotoChoice.make(list, range: nil, onWays: false, book: book, existing: known, zones: home, calendar: calendar).photos.count, 4)
        XCTAssertEqual(PhotoChoice.make(list, range: MapSpan.year(2021).interval(calendar), onWays: false, book: book, existing: [], zones: [], calendar: calendar), .init())
    }
}
