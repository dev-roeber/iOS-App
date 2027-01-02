import Foundation
import XCTest
@testable import TrackerCore

final class WayBookTests: XCTestCase {
    func testQuickReaderGivesTheSamePoints() throws {
        let text = "[[0,0,1700000000123.5,53.1,8.2,12.5],[0,1,1.7e12,-53.25,-8.5,null], [1, 2, 1700000000000, 53, 8]\n,[0,3,1,99,8,1]]"
        let rows = try JSONDecoder().decode([[Double?]].self, from: Data(text.utf8))
        XCTAssertEqual(TrackPoint.parse(Data(text.utf8)), rows.compactMap(TrackPoint.init))
        XCTAssertEqual(TrackPoint.parse(Data("[]".utf8)), [])
        for broken in ["", "[", "[[1,2", "{}", "[[1,x]]", "[[0,0,1,2,3]"] { XCTAssertNil(TrackPoint.parse(Data(broken.utf8)), broken) }
    }

    func testAnImportOfManyYearsIsCutIntoWaysAndRemembered() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SyncStore(root: root), id = UUID()
        // One way of 2500 points in March of every year from 2014 to 2022.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        var rows: [[Double?]] = []
        for year in 2014...2022 {
            let start = calendar.date(from: DateComponents(year: year, month: 3, day: 5, hour: 9))!.timeIntervalSince1970
            for i in 0..<2500 { rows.append([0, Double(rows.count), (start + Double(i)) * 1000, 53 + Double(i) * 0.00001, 8, nil]) }
        }
        try JSONEncoder().encode(rows).write(to: store.pointsFile(id))
        let track = SyncTrack(client: nil, first: Date(timeIntervalSince1970: rows[0][2]! / 1000), last: Date(timeIntervalSince1970: rows.last![2]! / 1000),
                              points: rows.count, loaded: true)
        try store.update { $0.tracks[id] = track }
        XCTAssertTrue(track.isHistory)
        XCTAssertEqual(track.years(calendar), 2014...2022)

        let ways = store.ways(id)
        XCTAssertEqual(ways.map { calendar.component(.year, from: $0.start) }, Array(2014...2022))
        XCTAssertEqual(ways[0].metres, 2778, accuracy: 5)
        XCTAssertLessThan(ways[0].places.count, 400)
        XCTAssertEqual(ways[0].places.last, 8)
        let digests = root.appendingPathComponent("digests").path
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: digests).count, 1)
        XCTAssertEqual(store.ways(id), ways)

        let done = expectation(description: "days")
        Task {
            let fresh = await DayBook().days(from: store, calendar: calendar)
            let remembered = await DayBook().days(from: store, calendar: calendar)
            XCTAssertEqual(fresh.days.count, 9)
            XCTAssertEqual(fresh, remembered)
            done.fulfill()
        }
        wait(for: [done], timeout: 20)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: digests).count, 2)
        // A new privacy zone hides everything until the account has answered.
        try store.update { $0.outbox.append(.zone(lat: 53, lon: 8, radius: 200)) }
        XCTAssertEqual(store.ways(id), [])
    }
}
