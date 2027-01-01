import Foundation
import XCTest
@testable import TrackerCore

final class WidgetTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func testRouteShapeKeepsFormAndStaysInFrame() {
        // Twice as high as wide on the ground, north has to be on top.
        let shape = RouteShape.make([(60, 10), (60.01, 10.01)])
        XCTAssertEqual(shape, [0.25, 1, 0.75, 0])
        let zigzag: [(lat: Double, lon: Double)] = (0..<5000).map { step in
            let value = Double(step)
            return (lat: 50 + value / 10000, lon: 8 + sin(value))
        }
        let long = RouteShape.make(zigzag)
        XCTAssertEqual(long.count, 96)
        XCTAssertTrue(long.allSatisfy { (0...1).contains($0) })
        XCTAssertEqual(RouteShape.make([(50, 8), (50, 8)]), [])
        XCTAssertEqual(RouteShape.make([(.nan, 8), (50, 8)]), [])
    }

    func testLastDaysFillsGapsAndCountsRunningRecording() {
        let now = date("2026-12-31T10:00:00Z")
        var data = WidgetSnapshot(updated: now, days: [
            .init(start: date("2026-12-28T23:00:00Z"), metres: 500),
            .init(start: date("2026-12-30T23:00:00Z"), metres: 100)
        ])
        data.recording = .init(startedAt: date("2026-12-31T09:00:00Z"), distance: 40, points: 3, live: false, profile: "Sport")
        XCTAssertEqual(data.lastDays(3, until: now, calendar: calendar).map(\.metres), [500, 0, 140])
        // After midnight the widget shows a new, empty day without help from the app.
        XCTAssertEqual(data.lastDays(2, until: date("2026-12-31T23:30:00Z"), calendar: calendar).map(\.metres), [100, 0])
    }

    func testSnapshotSurvivesTheFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let data = WidgetSnapshot.example()
        try data.save(to: file)
        XCTAssertEqual(WidgetSnapshot.load(from: file)?.latest?.shape, data.latest?.shape)
        XCTAssertEqual(WidgetSnapshot.load(from: file)?.days.count, 84)
        try Data("{".utf8).write(to: file)
        XCTAssertNil(WidgetSnapshot.load(from: file))
    }

    func testFeedAddsUpDaysAndLeavesOutTheRunningRecording() async throws {
        let support = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: support) }
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let store = try SyncStore.current(in: support)
        let now = date("2026-12-31T10:00:00Z")
        func walk(from start: Date) -> [SyncFix] {
            (0..<11).map { SyncFix(lat: 50 + Double($0) * 0.001, lon: 8, time: start.addingTimeInterval(Double($0) * 60), altitude: nil) }
        }
        _ = try store.importTracks([(nil, walk(from: date("2026-09-01T08:00:00Z")))])
        // Crosses midnight in Berlin after five of ten steps.
        _ = try store.importTracks([(nil, walk(from: date("2026-12-29T22:55:00Z")))])
        let running = UUID()
        try store.enqueue(.points(client: running, start: 0, fixes: walk(from: date("2026-12-31T09:00:00Z"))))

        let feed = WidgetFeed()
        let first = await feed.collect(from: store, excluding: running, now: now, calendar: calendar)
        XCTAssertEqual(first.days.map(\.start), [date("2026-12-28T23:00:00Z"), date("2026-12-29T23:00:00Z")])
        XCTAssertEqual(first.latest?.metres ?? 0, 1112, accuracy: 2)
        XCTAssertEqual(first.latest?.start, date("2026-12-29T22:55:00Z"))
        let second = await feed.collect(from: store, excluding: nil, now: now, calendar: calendar)
        XCTAssertEqual(second.days.last?.metres ?? 0, 1112, accuracy: 2)
    }

    func testGoalsWeeksAndMemories() {
        let now = date("2026-12-31T10:00:00Z") // Thursday
        var data = WidgetSnapshot(updated: now, days: [
            .init(start: date("2026-12-26T23:00:00Z"), metres: 7000), // Sunday
            .init(start: date("2026-12-27T23:00:00Z"), metres: 3000),
            .init(start: date("2026-12-30T23:00:00Z"), metres: 1000)
        ])
        XCTAssertEqual(data.sum(ofWeek: true, until: now, calendar: calendar), 4000)
        XCTAssertEqual(data.sum(ofWeek: false, until: now, calendar: calendar), 11000)
        let weeks = data.weeks(2, until: now, calendar: calendar)
        XCTAssertEqual(weeks.map(\.count), [7, 7])
        XCTAssertEqual(weeks[0][6]?.metres, 7000)
        XCTAssertEqual(weeks[1][0]?.metres, 3000)
        XCTAssertEqual(weeks[1][3]?.metres, 1000)
        XCTAssertNil(weeks[1][4])
        data.memories = [.init(on: date("2026-12-30T23:00:00Z"), day: now, years: 1, metres: 5)]
        XCTAssertEqual(data.memory(on: now, calendar: calendar)?.title, "Heute vor einem Jahr")
        XCTAssertNil(data.memory(on: now.addingTimeInterval(86400), calendar: calendar))
    }

    func testYearFromServerAnswer() {
        let stats: [Int: [String: JSONValue]] = [
            0: ["metres": .number(9000)],
            2026: ["metres": .number(500), "months": .array([.number(200), .number(300)]), "active_days": .number(3), "current_streak": .number(2)]
        ]
        let result = WidgetSnapshot.year(2026, from: stats)
        XCTAssertEqual(result.0, .init(year: 2026, metres: 500, months: [200, 300], activeDays: 3, streak: 2))
        XCTAssertEqual(result.total, 9000)
        XCTAssertNil(WidgetSnapshot.year(2027, from: stats).0)
    }
}
