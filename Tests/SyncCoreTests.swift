import Foundation
import XCTest
@testable import TrackerCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fake server: answers by method and path, records what the app sent.
final class FakeServer: SyncTransport, @unchecked Sendable {
    var replies: [String: [(Int, String)]] = [:]
    var sent: [String] = []

    func on(_ key: String, _ status: Int = 200, _ body: String) { replies[key] = [(status, body)] }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let path = request.url!.path.replacingOccurrences(of: "/api/v1/sync/", with: "")
        let key = request.httpMethod! + " " + path
        sent.append(key)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), SyncAPI.origin)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Web1"), "1")
        XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")!.hasPrefix("Bearer "))
        let reply = replies[key]?.first ?? (404, "{}")
        return (Data(reply.1.utf8), reply.0)
    }
}

final class SyncCoreTests: XCTestCase {
    let key = Data(String(repeating: "a", count: 43).utf8)
    let track = "12345678-0000-0000-0000-000000000001"
    let photo = "12345678-0000-0000-0000-000000000002"

    func store() throws -> SyncStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return try SyncStore(root: dir)
    }

    func point(_ i: Int) -> GPSPoint {
        GPSPoint(id: UUID(), recordedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(i * 10)),
                 latitude: 53.1, longitude: 8.2, horizontalAccuracy: 5, altitude: 10, speed: 1)
    }

    func testRejectsMalformedToken() {
        XCTAssertNil(SyncAPI(key: Data("short".utf8)))
        XCTAssertNotNil(SyncAPI(key: key))
    }

    func testRecordingIsSplitIntoResumableParts() throws {
        let s = try store()
        let rec = UUID()
        for i in 0..<2001 { try s.record(point(i), recording: rec) }
        XCTAssertEqual(s.state.outbox.count, 2)
        guard case .points(_, let start, let fixes) = s.state.outbox[1] else { return XCTFail() }
        XCTAssertEqual(start, 2000)
        XCTAssertEqual(fixes.count, 1)
        // State survives a restart.
        XCTAssertEqual(try SyncStore(root: s.root).state, s.state)
    }

    func testServerWinsAndDeletesArePulled() async throws {
        let s = try store()
        let server = FakeServer()
        server.on("GET changes", 200, """
        {"changes":[{"kind":"track","id":"\(track)","deleted":false,"points":2,"first":1000,"last":2000},
        {"kind":"photo","id":"\(photo)","deleted":false,"taken":"2026-05-01T10:00:00+00:00","lat":53.1,"lon":8.2},
        {"kind":"settings","id":"\(track)","deleted":false,"data":{"units":"km"}}],"more":false,"cursor":"5.zone.\(track)"}
        """)
        server.on("GET tracks/\(track)/points", 200, "[[0,0,1000,53.1,8.2,null],[0,1,2000,53.2,8.2,4]]")
        server.on("GET photos/\(photo)", 200, "JPEG")
        server.on("GET stats/2026", 200, #"{"metres":100}"#)
        server.on("GET stats/0000", 200, #"{"metres":900}"#)
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        let first = try await engine.run(allowBulk: true, year: 2026, timeZone: "Europe/Berlin")
        XCTAssertEqual(first.pulled, 3)
        XCTAssertEqual(s.points(UUID(uuidString: track)!).count, 2)
        XCTAssertEqual(s.state.settings["units"], .string("km"))
        XCTAssertEqual(s.state.cursor, "5.zone.\(track)")
        XCTAssertNotNil(s.state.photos[UUID(uuidString: photo)!]?.taken)
        XCTAssertEqual(try Data(contentsOf: s.statsFile(0)), Data(#"{"metres":900}"#.utf8))

        server.on("GET changes", 200, """
        {"changes":[{"kind":"track","id":"\(track)","deleted":true}],"more":false,"cursor":"6.track.\(track)"}
        """)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")
        XCTAssertNil(s.state.tracks[UUID(uuidString: track)!])
        XCTAssertTrue(s.points(UUID(uuidString: track)!).isEmpty)
    }

    func testBulkWaitsForWiFiButDeletesGoOut() async throws {
        let s = try store()
        try s.record(point(0), recording: UUID())
        try s.enqueue(.deleteZone(UUID(uuidString: track)!))
        let server = FakeServer()
        server.on("GET changes", 200, #"{"changes":[],"more":false,"cursor":""}"#)
        server.on("DELETE zones/\(track)", 200, #"{"deleted":true}"#)
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        let result = try await engine.run(allowBulk: false, year: 2026, timeZone: "UTC")
        XCTAssertEqual(result.waitingForWiFi, 1)
        XCTAssertEqual(result.pushed, 1)
        XCTAssertEqual(s.state.outbox.count, 1)
        XCTAssertFalse(server.sent.contains { $0.hasPrefix("PUT tracks/") })
    }

    func testRevokedDeviceStopsAndKeepsWork() async throws {
        let s = try store()
        try s.record(point(0), recording: UUID())
        let server = FakeServer()
        server.on("GET changes", 401, #"{"error":"http_error"}"#)
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        do {
            _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")
            XCTFail("expected error")
        } catch {
            XCTAssertEqual(error as? SyncError, .notAllowed)
        }
        XCTAssertEqual(s.state.outbox.count, 1)
        XCTAssertNotNil(s.state.lastError)
    }

    func testRateLimitPausesDownloadsWithoutFailing() async throws {
        let s = try store()
        let server = FakeServer()
        server.on("GET changes", 200, """
        {"changes":[{"kind":"track","id":"\(track)","deleted":false,"points":2}],"more":false,"cursor":"1.track.\(track)"}
        """)
        server.on("GET tracks/\(track)/points", 429, "{}")
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        let result = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")
        XCTAssertTrue(result.throttled)
        XCTAssertEqual(s.state.tracks[UUID(uuidString: track)!]?.loaded, false)
        XCTAssertEqual(s.state.cursor, "1.track.\(track)")
    }

    func testFirstSyncLoadsAllTracksInOneRequest() async throws {
        let s = try store()
        let server = FakeServer()
        let other = "33333333-3333-3333-3333-333333333333"
        let empty = "44444444-4444-4444-4444-444444444444"
        server.on("GET changes", 200, """
        {"changes":[{"kind":"track","id":"\(track)","deleted":false,"points":2},
        {"kind":"track","id":"\(other)","deleted":false,"points":1},
        {"kind":"track","id":"\(empty)","deleted":false,"points":0}],"more":false,"cursor":"3.track.\(empty)"}
        """)
        server.on("GET tracks/00000000-0000-0000-0000-000000000000/points", 200, """
        {"track":"\(track)","points":[[0,0,1000,53.1,8.2,null],[0,1,2000,53.2,8.2,4]]}
        {"track":"\(other)","points":[[0,0,3000,53.3,8.3,null]]}

        """)
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")
        XCTAssertEqual(s.points(UUID(uuidString: track)!).count, 2)
        XCTAssertEqual(s.points(UUID(uuidString: other)!).count, 1)
        XCTAssertTrue(s.state.tracks.values.allSatisfy(\.loaded))
    }
}
