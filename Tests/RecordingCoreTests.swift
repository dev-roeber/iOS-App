import Foundation
import XCTest
@testable import TrackerCore

final class RecordingCoreTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// `north` in metres from the start.
    func fix(_ seconds: Double, north: Double = 0, accuracy: Double = 5, altitude: Double? = nil, speed: Double? = nil) -> GPSPoint {
        GPSPoint(id: UUID(), recordedAt: start.addingTimeInterval(seconds), latitude: 53 + north / 111_195,
                 longitude: 8, horizontalAccuracy: accuracy, altitude: altitude, speed: speed)
    }
    func keeps(_ p: GPSPoint, _ last: GPSPoint?, interval: Double = 10, distance: Double = 10) -> Bool {
        RecordingGate.keeps(p, after: last, now: p.recordedAt, interval: interval, minimumDistance: distance)
    }

    func testGateKeepsMovementAndHeartbeatButNoJitterOrJump() {
        XCTAssertTrue(keeps(fix(0), nil))
        XCTAssertFalse(keeps(fix(10, north: 4), fix(0)))
        XCTAssertTrue(keeps(fix(10, north: 12), fix(0)))
        XCTAssertFalse(keeps(fix(119), fix(0)))
        XCTAssertTrue(keeps(fix(120), fix(0)))
        XCTAssertFalse(keeps(fix(10, north: 50_000), fix(0)))
        XCTAssertTrue(keeps(fix(0.98, north: 1), fix(0), interval: 1, distance: 0))
        XCTAssertFalse(keeps(fix(0.5, north: 1), fix(0), interval: 1, distance: 0))
    }

    func testMeterIgnoresStandingStillAndCountsWalking() {
        var standing = SessionMeter()
        for i in 0..<600 { standing.add(fix(Double(i), north: Double(i % 3), accuracy: 8, altitude: 10 + Double(i % 2), speed: 0)) }
        XCTAssertEqual(standing.distance, 0)
        XCTAssertEqual(standing.movingSeconds, 0)
        XCTAssertEqual(standing.climb.ascent, 0)

        var walk = SessionMeter()
        for i in 0...100 { walk.add(fix(Double(i), north: Double(i) * 1.5, altitude: Double(i) * 0.5, speed: 1.5)) }
        XCTAssertEqual(walk.distance, 150, accuracy: 3)
        XCTAssertEqual(walk.movingSeconds, 100)
        XCTAssertEqual(walk.climb.ascent, 50, accuracy: 3)
        walk.add(fix(1000, north: 5000))   // gap: no straight line across it
        XCTAssertEqual(walk.distance, 150, accuracy: 3)
    }

    func testTimeOfTheLastKilometreAndMile() {
        var run = SessionMeter()
        for i in 0...170 { run.add(fix(Double(i) * 4, north: Double(i) * 10, speed: 2.5)) }
        XCTAssertEqual(run.lastSplit(miles: false) ?? 0, 400, accuracy: 8)
        XCTAssertEqual(run.lastSplit(miles: true) ?? 0, 644, accuracy: 8)
        for i in 171...210 { run.add(fix(680 + Double(i - 170) * 2, north: Double(i) * 10, speed: 5)) }
        XCTAssertEqual(run.lastSplit(miles: false) ?? 0, 340, accuracy: 8)
    }

    func testJournalSurvivesCutOffLineAndReplacement() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let points = (0..<5).map { fix(Double($0) + 0.123) }
        let journal = PointJournal(url: url)
        for p in points.prefix(3) { try journal.append(p) }
        let raw = try FileHandle(forWritingTo: url)
        try raw.seekToEnd(); try raw.write(contentsOf: Data("\n{\"id\":\"12".utf8)); try raw.close()

        let reopened = PointJournal(url: url)
        XCTAssertEqual(try reopened.load(), Array(points.prefix(3)))
        try reopened.append(points[3])
        XCTAssertEqual(try reopened.load(), Array(points.prefix(4)))
        try reopened.replace(with: Array(points[2...3]))
        try reopened.append(points[4])
        XCTAssertEqual(try PointJournal(url: url).load(), Array(points[2...4]))
        try reopened.replace(with: [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try reopened.load(), [])
    }

    func testSessionResumesOnlyAfterShortGap() throws {
        var session = RecordingSession(id: UUID(), startedAt: start, lastActive: start, profile: "live", interval: 5)
        session.meter.add(fix(0))
        XCTAssertEqual(try JSONDecoder().decode(RecordingSession.self, from: JSONEncoder().encode(session)), session)
        XCTAssertTrue(session.canResume(at: start.addingTimeInterval(3600)))
        XCTAssertFalse(session.canResume(at: start.addingTimeInterval(13 * 3600)))
    }

    func testTimesKeepMilliseconds() throws {
        XCTAssertEqual(TrackerPolicy.stamp(Date(timeIntervalSince1970: 1_700_000_000.9996)), "2023-11-14T22:13:21.000Z")
        XCTAssertEqual(TrackerPolicy.stamp(Date(timeIntervalSince1970: 1_700_000_000.042)), "2023-11-14T22:13:20.042Z")
        let batch = try XCTUnwrap(LiveBatch(points: [fix(1.25)], consentSince: start))
        let body = try XCTUnwrap(batch.request(key: Data(repeating: 65, count: 43)).httpBody)
        XCTAssertTrue(String(decoding: body, as: UTF8.self).contains(":01.250Z"))
    }
}

extension SyncCoreTests {
    private func engine(_ s: SyncStore, _ server: FakeServer) -> SyncEngine {
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        return SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
    }

    func testRefusedRecordingBlocksNothingAndIsNeverLost() async throws {
        let s = try store()
        let conflict = UUID(), missing = UUID(), invalid = UUID(), good = UUID()
        for rec in [conflict, missing, invalid, good] { try s.record(point(0), recording: rec) }
        let server = FakeServer()
        server.on("GET changes", 200, #"{"changes":[],"more":false,"cursor":""}"#)
        server.on("PUT tracks/\(conflict.uuidString.lowercased())", 409, "{}")
        server.on("PUT tracks/\(missing.uuidString.lowercased())", 404, "{}")
        server.on("PUT tracks/\(invalid.uuidString.lowercased())", 422, "{}")
        server.on("PUT tracks/\(good.uuidString.lowercased())", 200, "{}")
        let result = try await engine(s, server).run(allowBulk: true, year: 2026, timeZone: "UTC")
        XCTAssertEqual(result.pushed, 1)
        XCTAssertEqual(result.held, 2)
        XCTAssertEqual(result.rejected, 1)
        XCTAssertNotNil(s.state.lastError)
        let local = s.localRecordings()
        XCTAssertEqual(Set(local.map(\.id)), [conflict, missing, invalid])
        XCTAssertEqual(local.filter(\.rejected).map(\.id), [invalid])
        for recording in local { try s.discard(recording) }
        XCTAssertTrue(s.localRecordings().isEmpty)
    }

    func testRecordingIsSentBeforeThrottledDownloads() async throws {
        let s = try store()
        let rec = UUID()
        try s.record(point(0), recording: rec)
        let server = FakeServer()
        server.on("GET changes", 200, """
        {"changes":[{"kind":"track","id":"\(track)","deleted":false,"points":2},{"kind":"route","id":"x"}],"more":false,"cursor":"1.track.\(track)"}
        """)
        server.on("GET tracks/\(track)/points", 429, "{}")
        server.on("PUT tracks/\(rec.uuidString.lowercased())", 200, "{}")
        let result = try await engine(s, server).run(allowBulk: true, year: 2026, timeZone: "UTC")
        XCTAssertTrue(result.throttled)
        XCTAssertEqual(result.pushed, 1)
        XCTAssertTrue(s.state.outbox.isEmpty)
    }

    func testManyTracksLoadAndRunningRecordingIsSkipped() async throws {
        let s = try store()
        let running = UUID()
        let ids = (0..<60).map { _ in UUID() }
        let server = FakeServer()
        let changes = ids.enumerated().map { i, id in
            "{\"kind\":\"track\",\"id\":\"\(id)\",\"deleted\":false,\"points\":3000" + (i == 0 ? ",\"client\":\"\(running)\"}" : "}")
        }
        server.on("GET changes", 200, "{\"changes\":[\(changes.joined(separator: ","))],\"more\":false,\"cursor\":\"1.track.\(track)\"}")
        for id in ids { server.on("GET tracks/\(id.uuidString.lowercased())/points", 200, "[[0,0,1000,53.1,8.2,null]]") }
        server.queue("GET tracks/\(ids[7].uuidString.lowercased())/points", [(413, "{}"), (200, "[[0,0,1000,53.1,8.2,null]]")])
        _ = try await engine(s, server).run(allowBulk: true, year: 2026, timeZone: "UTC", activeRecording: running)
        XCTAssertEqual(s.state.tracks.filter { !$0.value.loaded }.map(\.key), [ids[0]])
        XCTAssertFalse(server.sent.contains("GET tracks/\(ids[0].uuidString.lowercased())/points"))
    }
}
