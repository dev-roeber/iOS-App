import Foundation
import XCTest
@testable import TrackerCore

final class FlightTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_700_000)
    private func point(_ seq: Int, _ north: Double, _ east: Double, _ altitude: Double?) -> TrackPoint {
        TrackPoint(segment: 0, seq: seq, time: t0 + Double(seq) * 10, lat: 53 + north / 111_194.93,
                   lon: 8 + east / (111_194.93 * cos(53 * .pi / 180)), altitude: altitude)
    }

    func testFlightIsEvenAndSkipsGaps() throws {
        // 1 km north, a gap of 5 km, 1 km east.
        let first = (0...10).map { point($0, Double($0) * 100, 0, Double($0)) }
        let second = (0...10).map { point(100 + $0, 6000, Double($0) * 100, nil) }
        let path = try XCTUnwrap(FlightPath([first, second], speeds: [.init(id: 0, metres: 500, speed: 2), .init(id: 1, metres: 1500, speed: 4)]))
        XCTAssertEqual(path.total, 2000, accuracy: 3)
        XCTAssertEqual(path.seconds, 24, accuracy: 0.1)
        XCTAssertEqual(path.cameraDistance, 500)
        let quarter = path.spot(0.25)
        XCTAssertEqual(quarter.metres, 500, accuracy: 1)
        XCTAssertEqual(quarter.altitude ?? 0, 5, accuracy: 0.05)
        XCTAssertEqual(quarter.share, 0.5, accuracy: 0.01)
        XCTAssertEqual(quarter.speed, 2)
        XCTAssertEqual(path.spot(0.75).part, 1)
        XCTAssertNil(path.spot(0.75).altitude)
        XCTAssertEqual(path.spot(0.75).speed, 4)
        XCTAssertEqual(path.spot(2).share, 1)
        XCTAssertEqual(path.spot(-1).metres, 0)
        XCTAssertEqual(path.heading(0), 0, accuracy: 0.5)
        XCTAssertEqual(path.heading(0.8), 90, accuracy: 0.5)
        XCTAssertEqual(path.heading(1), 90, accuracy: 0.5)
        XCTAssertNil(FlightPath([[first[0]]], speeds: []))
        XCTAssertNil(FlightPath([], speeds: []))
    }

    func testTurnsTheShorterWay() {
        XCTAssertEqual(FlightPath.turned(350, to: 10, seconds: 100), 10, accuracy: 0.01)
        XCTAssertGreaterThan(FlightPath.turned(350, to: 10, seconds: 0.1), 350)
        XCTAssertEqual(FlightPath.turned(90, to: 0, seconds: 0), 90, accuracy: 0.01)
    }

    func testRelief() throws {
        // 2 km north, 20 m up: 500 / 20 = 25 times.
        let points = (0...1000).map { point($0, Double($0) * 2, 0, $0 < 2 ? nil : Double($0) / 50) }
        let relief = try XCTUnwrap(TrackRelief(TrackInsights.pieces(points)))
        XCTAssertEqual(relief.nodes.count, 400)
        XCTAssertEqual(relief.factor, 25)
        XCTAssertEqual(relief.nodes.map(\.height).max() ?? 0, 0.25, accuracy: 0.001)
        XCTAssertEqual(relief.nodes.first?.z ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(relief.nodes.last?.z ?? 0, -0.5, accuracy: 0.001)
        XCTAssertEqual(relief.nodes.filter(\.starts).count, 1)
        // Steep ways are never pressed down, and a gap stays a gap.
        let steep = (0...20).map { point($0 < 10 ? $0 : $0 + 1, Double($0) * 10, 0, Double($0) * 10) }
        let wall = try XCTUnwrap(TrackRelief(TrackInsights.pieces(steep)))
        XCTAssertEqual(wall.factor, 1)
        XCTAssertEqual(wall.nodes.filter(\.starts).count, 2)
        XCTAssertNil(TrackRelief(TrackInsights.pieces((0...50).map { point($0, Double($0) * 10, 0, 5) })))
        XCTAssertNil(TrackRelief(TrackInsights.pieces((0...50).map { point($0, Double($0) * 10, 0, nil) })))
        XCTAssertNil(TrackRelief([]))
    }

    func testYear() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let day = calendar.date(from: DateComponents(year: 2024, month: 3, day: 31))!
        let other = calendar.date(from: DateComponents(year: 2024, month: 12, day: 31))!
        let days = [day: DayBook.Sum(metres: 40_000), other: DayBook.Sum(metres: 10_000)]
        let bars = YearRelief.make(days, year: 2024, calendar: calendar)
        XCTAssertEqual(bars.count, 366)
        XCTAssertEqual(bars.first { $0.day == day }?.height, 1)
        XCTAssertEqual(bars.last?.height, 0.5)
        XCTAssertEqual(bars.last?.month, 12)
        XCTAssertEqual(YearRelief.years(days, calendar: calendar), [2024])
        XCTAssertEqual(YearRelief.make([:], year: 2023, calendar: calendar).map(\.height).max(), 0)
    }
}
