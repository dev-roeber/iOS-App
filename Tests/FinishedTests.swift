import Foundation
import XCTest
@testable import TrackerCore

final class FinishedTests: XCTestCase {
    private func recording(_ start: Date, count: Int = 1200) -> FinishedRecording {
        let points = (0..<count).map {
            GPSPoint(id: UUID(), recordedAt: start.addingTimeInterval(Double($0) * 5 + 0.123), latitude: 53 + Double($0) * 0.0001, longitude: 8,
                     horizontalAccuracy: 5, altitude: nil, speed: 2)
        }
        return FinishedRecording(id: UUID(), start: start, end: points.last!.recordedAt, metres: 1000, movingSeconds: 900, ascent: 3, live: true, points: points)
    }

    func testFindsTheLiveTrackOfARecordingAndNoOther() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SyncStore(root: root), start = Date(timeIntervalSince1970: 1_798_000_000)
        let done = recording(start), live = UUID(), other = UUID(), saved = UUID(), far = UUID()
        func put(_ id: UUID, _ points: ArraySlice<GPSPoint>, shift: Double = 0, client: UUID? = nil) throws {
            // The server keeps whole milliseconds.
            let rows = points.enumerated().map { [0, Double($0.offset), ($0.element.recordedAt.timeIntervalSince1970 * 1000).rounded(), $0.element.latitude + shift, $0.element.longitude] }
            try JSONEncoder().encode(rows).write(to: store.pointsFile(id))
            try store.update { $0.tracks[id] = SyncTrack(client: client, first: points.first!.recordedAt, last: points.last!.recordedAt, points: rows.count, loaded: true) }
        }
        try put(live, done.points[100..<400])
        // Another phone that was on the way at the same time.
        try put(other, done.points[100..<400], shift: 0.01)
        try put(saved, done.points[400..<500], client: done.id)
        try put(far, recording(start.addingTimeInterval(-90_000)).points[0..<50])
        var follow = FollowUp(done, deletes: true)
        XCTAssertLessThanOrEqual(follow.marks.count, 600)
        XCTAssertEqual(Set(follow.open(in: store)), [live, saved])
        follow.done = [live]
        XCTAssertEqual(follow.open(in: store), [saved])

        let list = FollowUps(store)
        list.put(follow); list.put(follow)
        XCTAssertEqual(list.load(now: done.end), [follow])
        XCTAssertEqual(list.load(now: done.end.addingTimeInterval(FollowUp.lifetime + 1)), [])
    }

    func testAsksOncePerStop() {
        var check = ForgottenCheck()
        let noon = Date(timeIntervalSince1970: 1_798_000_000), later = noon.addingTimeInterval(7200)
        XCTAssertFalse(check.due(since: nil, now: later))
        XCTAssertFalse(check.due(since: noon, now: noon.addingTimeInterval(3599)))
        XCTAssertTrue(check.due(since: noon, now: noon.addingTimeInterval(3600)))
        XCTAssertFalse(check.due(since: noon, now: later))
        XCTAssertTrue(check.due(since: later, now: later.addingTimeInterval(3600)))
    }

    func testHeadingOfTheLastMetres() throws {
        XCTAssertNil(Heading.last([]))
        XCTAssertNil(Heading.last([(53, 8), (53.0001, 8)]))
        // North for long, then 40 metres east.
        XCTAssertEqual(try XCTUnwrap(Heading.last([(52.9, 8), (53, 8), (53, 8.0003), (53, 8.0006)])), 90, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(Heading.last([(53, 8), (52.999, 8)])), 180, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(Heading.last([(53, 8), (53, 7.999)])), 270, accuracy: 0.1)
    }
}
