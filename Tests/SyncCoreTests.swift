import Foundation
import XCTest
@testable import TrackerCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fake server: answers by method and path (or path?query), supports queued responses.
final class FakeServer: SyncTransport, @unchecked Sendable {
    private let lock = NSLock()
    var replies: [String: [(Int, String)]] = [:]
    var sent: [String] = []
    var sentURLs: [String] = []

    func on(_ key: String, _ status: Int = 200, _ body: String) { replies[key] = [(status, body)] }
    func queue(_ key: String, _ responses: [(Int, String)]) { replies[key] = responses }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        respond(request)
    }

    private func respond(_ request: URLRequest) -> (Data, Int) {
        lock.lock(); defer { lock.unlock() }
        let path = request.url!.path.replacingOccurrences(of: "/api/v1/sync/", with: "")
        let key = request.httpMethod! + " " + path
        let fullKey = request.url!.query.map { key + "?" + $0 } ?? key
        sent.append(key)
        sentURLs.append(fullKey)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), SyncAPI.origin)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Web1"), "1")
        XCTAssertTrue(request.value(forHTTPHeaderField: "Authorization")!.hasPrefix("Bearer "))
        let lookupKey = replies[fullKey] != nil ? fullKey : key
        var list = replies[lookupKey] ?? [(404, "{}")]
        let reply = list.count > 1 ? list.removeFirst() : list[0]
        if replies[lookupKey] != nil { replies[lookupKey] = list }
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

    func testDisconnectSeparatesCacheAndOutboxAcrossRestart() throws {
        let support = try store().root
        let old = try SyncStore.current(in: support)
        try old.enqueue(.settings(["units": .string("mi")]))
        let fresh = try old.separateWorkspace()
        let reopened = try SyncStore.current(in: support)
        XCTAssertEqual(reopened.root.path, fresh.root.path)
        XCTAssertTrue(reopened.state.outbox.isEmpty)
        XCTAssertEqual(try SyncStore(root: old.root).state.outbox.count, 1)
    }

    func testResetAndStalledFeedCannotReportSuccess() throws {
        let s = try store()
        XCTAssertEqual(s.state.statusLabel, "Noch kein Abgleich")
        try s.update { $0.lastSync = Date(); $0.lastError = "Offline"; $0.settings["units"] = .string("mi") }
        XCTAssertEqual(s.state.statusLabel, "Abgleich prüfen")
        XCTAssertThrowsError(try s.apply(SyncPage(changes: [], more: true, cursor: "")))
        try s.resetForFullSync()
        XCTAssertTrue(s.state.settings.isEmpty)
        XCTAssertNil(s.state.lastSync)
    }

    func testDurableHandoffSurvivesReplayAndSplits() throws {
        let s = try store()
        let input = (0..<2001).map(point)
        let rec = UUID()
        try s.recordBatch(input, recording: rec, handoff: true)
        let restored = try SyncStore(root: s.root)
        try restored.recordBatch(input, recording: UUID(), handoff: true)
        XCTAssertEqual(restored.state.outbox.count, 2)
        XCTAssertEqual(restored.state.nextSeq[rec], 2001)
    }

    func testUnconfirmedZoneBlocksCachedPoints() throws {
        let s = try store()
        let id = UUID()
        try s.update { $0.tracks[id] = SyncTrack(client: nil, first: nil, last: nil, points: 1, loaded: true) }
        try Data("[[0,0,1,1,1,null]]".utf8).write(to: s.pointsFile(id))
        XCTAssertEqual(s.trackPoints(id).count, 1)
        try s.enqueue(.zone(lat: 1, lon: 1, radius: 25))
        XCTAssertTrue(s.trackPoints(id).isEmpty)
    }

    func testFailedStorageDoesNotAdvanceReceiptOrSequence() throws {
        let s = try store()
        let path = s.root.appendingPathComponent("state.json")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
        XCTAssertThrowsError(try s.recordBatch([point(1)], recording: UUID(), handoff: true))
        XCTAssertEqual(s.state, SyncState())
    }

    func testInvalidatedFilesStayHiddenAndIncrementalSyncIsSelective() async throws {
        let s = try store()
        let ids = (0..<3).map { _ in UUID() }
        try s.update { state in
            for id in ids {
                state.tracks[id] = SyncTrack(client: nil, first: nil, last: nil, points: 1, loaded: true)
            }
        }
        let server = FakeServer()
        let changes = ids.prefix(2).map { id in
            "{\"kind\":\"track\",\"id\":\"\(id)\",\"deleted\":false,\"points\":1}"
        }.joined(separator: ",")
        for id in ids.prefix(2) {
            try Data("[[0,0,1,1,1,null]]".utf8).write(to: s.pointsFile(id))
            server.on("GET tracks/\(id.uuidString.lowercased())/points", 200, "[]")
        }
        let feed = "{\"changes\":[\(changes)],\"more\":false,\"cursor\":\"next\"}"
        try s.apply(JSONDecoder().decode(SyncPage.self, from: Data(feed.utf8)))
        XCTAssertTrue(s.trackPoints(ids[0]).isEmpty)
        server.on("GET changes", 200, feed)
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")
        XCTAssertFalse(server.sent.contains { $0.contains("00000000-0000-0000-0000-000000000000") })
        XCTAssertEqual(server.sent.filter { $0.hasSuffix("/points") }.count, 2)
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
        XCTAssertEqual(s.trackPoints(UUID(uuidString: track)!).count, 2)
        XCTAssertEqual(s.state.settings["units"], .string("km"))
        XCTAssertEqual(s.state.cursor, "5.zone.\(track)")
        XCTAssertNotNil(s.state.photos[UUID(uuidString: photo)!]?.taken)
        XCTAssertEqual(try Data(contentsOf: s.statsFile(0)), Data(#"{"metres":900}"#.utf8))

        server.on("GET changes", 200, """
        {"changes":[{"kind":"track","id":"\(track)","deleted":true}],"more":false,"cursor":"6.track.\(track)"}
        """)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")
        XCTAssertNil(s.state.tracks[UUID(uuidString: track)!])
        XCTAssertTrue(s.trackPoints(UUID(uuidString: track)!).isEmpty)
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
        XCTAssertEqual(s.trackPoints(UUID(uuidString: track)!).count, 2)
        XCTAssertEqual(s.trackPoints(UUID(uuidString: other)!).count, 1)
        XCTAssertTrue(s.state.tracks.values.allSatisfy(\.loaded))
    }

    func testActiveRecordingPreservesNextSeqAcrossSync() async throws {
        let s = try store()
        let rec = UUID()
        for i in 0..<3 { try s.record(point(i), recording: rec) }
        XCTAssertEqual(s.state.nextSeq[rec], 3)

        let server = FakeServer()
        server.on("GET changes", 200, #"{"changes":[],"more":false,"cursor":""}"#)
        server.on("PUT tracks/\(rec.uuidString.lowercased())", 200, #"{"track":"\#(track)","added":3}"#)
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC", activeRecording: rec)

        XCTAssertEqual(s.state.nextSeq[rec], 3)
        try s.record(point(3), recording: rec)
        guard case .points(_, let start, let fixes) = s.state.outbox.last else { return XCTFail() }
        XCTAssertEqual(start, 3)
        XCTAssertEqual(fixes.count, 1)
    }

    func testPhoto422ReportsRejectionAndRemovesOrphanFile() async throws {
        let s = try store()
        let client = try s.addPhoto(Data("FAKEJPEG".utf8), taken: Date(timeIntervalSince1970: 1_700_000_000),
                                    lat: 53.1, lon: 8.2, name: "Test")
        let outFile = s.existingOutgoingFile(client)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outFile.path))

        let server = FakeServer()
        server.on("GET changes", 200, #"{"changes":[],"more":false,"cursor":""}"#)
        server.on("POST photos/\(client.uuidString.lowercased())", 422, #"{"detail":"too big"}"#)
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        let res = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")

        XCTAssertEqual(res.pushed, 0)
        XCTAssertEqual(res.rejected, 1)
        XCTAssertNotNil(res.rejectedReason)
        XCTAssertTrue(s.state.outbox.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outFile.path))
    }

    func testPaginatedTrackFallbackOn413() async throws {
        let s = try store()
        let server = FakeServer()
        server.on("GET changes", 200, """
        {"changes":[{"kind":"track","id":"\(track)","deleted":false,"points":2}],"more":false,"cursor":"1.track.\(track)"}
        """)
        server.queue("GET tracks/\(track)/points", [
            (413, #"{"error":"too_large"}"#),
            (200, "[[0,0,1000,53.1,8.2,10],[0,1,2000,53.2,8.2,15]]")
        ])
        server.on("GET stats/2026", 200, "{}")
        server.on("GET stats/0000", 200, "{}")
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC")

        XCTAssertEqual(s.trackPoints(UUID(uuidString: track)!).count, 2)
        XCTAssertEqual(s.state.tracks[UUID(uuidString: track)!]?.loaded, true)
        XCTAssertTrue(server.sentURLs.contains { $0.contains("limit=50000") })
    }

    func testLiveBatchReceiptAcceptsNullTrackOnDuplicate() throws {
        let raw = Data(#"{"track":null,"duplicate":true}"#.utf8)
        let receipt = try JSONDecoder().decode(LiveBatch.Receipt.self, from: raw)
        XCTAssertNil(receipt.track)
        XCTAssertTrue(receipt.duplicate)
    }

    func testTrackImporterSupportsAllFormats() throws {
        // 1. GPX
        let gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1"><trk><name>Tour</name><trkseg>
        <trkpt lat="53.1" lon="8.2"><ele>12</ele><time>2026-05-01T10:00:00Z</time></trkpt>
        <trkpt lat="53.11" lon="8.21"><ele>18</ele><time>2026-05-01T10:02:00Z</time></trkpt>
        </trkseg></trk></gpx>
        """
        let gpxRes = try TrackImporter.parse(data: Data(gpx.utf8), filename: "tour.gpx")
        XCTAssertEqual(gpxRes.count, 1)
        XCTAssertEqual(gpxRes[0].fixes.count, 2)
        XCTAssertEqual(gpxRes[0].fixes[0].altitude, 12)

        // 2. KML
        let kml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <kml><Document><Placemark><name>KML</name><LineString>
        <coordinates>8.2,53.1,10 8.21,53.11,15</coordinates>
        </LineString></Placemark></Document></kml>
        """
        let kmlRes = try TrackImporter.parse(data: Data(kml.utf8), filename: "route.kml")
        XCTAssertEqual(kmlRes.count, 1)
        XCTAssertEqual(kmlRes[0].fixes.count, 2)

        // 3. GeoJSON
        let geo = """
        {"type":"FeatureCollection","features":[{"type":"Feature","properties":{"name":"GJ","times":["2026-05-01T10:00:00Z","2026-05-01T10:01:00Z"]},
        "geometry":{"type":"LineString","coordinates":[[8.2,53.1,10],[8.21,53.11,14]]}}]}
        """
        let geoRes = try TrackImporter.parse(data: Data(geo.utf8), filename: "gj.geojson")
        XCTAssertEqual(geoRes.count, 1)
        XCTAssertEqual(geoRes[0].fixes.count, 2)

        // 4. Google Takeout E7 locations
        let takeoutE7 = """
        {"locations":[
          {"latitudeE7":531000000,"longitudeE7":82000000,"timestamp":"2026-05-01T10:00:00Z","altitude":10},
          {"latitudeE7":531100000,"longitudeE7":82100000,"timestamp":"2026-05-01T10:05:00Z","altitude":20}
        ]}
        """
        let e7Res = try TrackImporter.parse(data: Data(takeoutE7.utf8), filename: "Records.json")
        XCTAssertEqual(e7Res.first?.fixes.count, 2)

        // 5. Google Takeout semanticSegments timelinePath
        let takeoutSem = """
        {"semanticSegments":[{"timelinePath":[
          {"point":"53.1°, 8.2°","time":"2026-05-01T10:00:00+02:00"},
          {"point":"53.11°, 8.21°","time":"2026-05-01T10:05:00+02:00"}
        ]}]}
        """
        let semRes = try TrackImporter.parse(data: Data(takeoutSem.utf8), filename: "Timeline.json")
        XCTAssertEqual(semRes.first?.fixes.count, 2)
    }

    func testShortPrivacyGapIsNotAConnectingLine() throws {
        let rows: [[Double?]] = [[0, 0, 1000, 53, 8, 10], [0, 2, 11000, 53.001, 8, 25]]
        let points = rows.compactMap(TrackPoint.init)
        XCTAssertEqual(TrackPoint.sections(points).count, 2)
        XCTAssertEqual(TrackAnalytics.summarize(rows: rows).distanceMetres, 0)
        let tracks = [ExportableTrack(id: UUID(), name: "Gap", points: points)]
        let gpx = String(decoding: TrackExporter.export(tracks, format: .gpx), as: UTF8.self)
        XCTAssertEqual(gpx.components(separatedBy: "<trkseg>").count, 3)
        for format in [ExportFormat.kml, .geojson] {
            let output = String(decoding: TrackExporter.export(tracks, format: format), as: UTF8.self)
            XCTAssertFalse(output.contains("LineString"))
        }
    }

    func testTrackExporterAndAnalytics() throws {
        let rows: [[Double?]] = [
            [0, 0, 1_700_000_000_000, 53.100, 8.200, 10],
            [0, 1, 1_700_000_060_000, 53.101, 8.200, 25], // ~111 m in 60s, +15m
            [0, 2, 1_700_000_120_000, 53.102, 8.200, 20], // ~111 m in 60s, -5m
            // 10 min gap (> 300s) should not add distance
            [0, 3, 1_700_000_720_000, 53.200, 8.300, 30]
        ]
        let m = TrackAnalytics.summarize(rows: rows)
        XCTAssertEqual(m.pointCount, 4)
        XCTAssertEqual(m.distanceMetres, 222.4, accuracy: 5.0)
        XCTAssertEqual(m.ascentMetres, 15.0, accuracy: 0.1)
        XCTAssertEqual(m.descentMetres, 5.0, accuracy: 0.1)
        XCTAssertEqual(m.elevationProfile.count, 3)

        let pts = rows.compactMap(TrackPoint.init)
        let exp = [ExportableTrack(id: UUID(), name: "Test & <Tour>", points: pts)]
        for fmt in ExportFormat.allCases {
            let out = String(decoding: TrackExporter.export(exp, format: fmt), as: UTF8.self)
            XCTAssertFalse(out.isEmpty, "Empty output for \(fmt)")
            if fmt == .gpx { XCTAssertTrue(out.contains("<trkpt lat=\"53.1\"")) }
            if fmt == .geojson { XCTAssertTrue(out.contains("FeatureCollection")) }
            if fmt == .kml { XCTAssertTrue(out.contains("<LineString>")) }
            if fmt == .csv { XCTAssertTrue(out.contains("segment,seq,time")) }
        }
    }

    func testSyncEmitsDetailedProgressAcrossAllPhases() async throws {
        let s = try store()
        try s.enqueue(.settings(["units": .string("km")]))
        let server = FakeServer()
        server.queue("GET changes", [
            (200, """
            {"changes":[{"kind":"track","id":"\(track)","deleted":false,"points":2},
            {"kind":"photo","id":"\(photo)","deleted":false,"taken":"2026-05-01T10:00:00+00:00","lat":53.1,"lon":8.2}],
            "more":false,"cursor":"2.photo.\(photo)"}
            """),
            (200, #"{"changes":[],"more":false,"cursor":"2.photo.\#(photo)"}"#)
        ])
        server.on("GET tracks/\(track)/points", 200, "[[0,0,1000,53.1,8.2,10],[0,1,2000,53.2,8.2,12]]")
        server.on("GET photos/\(photo)", 200, "JPEGDATA")
        server.on("PUT settings", 200, #"{"ok":true}"#)
        server.on("GET stats/2026", 200, #"{"metres":100}"#)
        server.on("GET stats/0000", 200, #"{"metres":200}"#)

        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var items: [SyncProgress] = []
            func append(_ p: SyncProgress) { lock.lock(); items.append(p); lock.unlock() }
        }
        let collector = Collector()
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "Europe/Berlin") { p in
            collector.append(p)
        }
        let phases = Set(collector.items.map(\.phase))
        XCTAssertEqual(phases, Set(SyncPhase.allCases))
        XCTAssertTrue(collector.items.allSatisfy { p in
            if let f = p.overallFraction { return (0.0...1.0).contains(f) }
            return true
        })
        XCTAssertGreaterThan(collector.items.last?.bytesTransferred ?? 0, 0)
    }

    func testInPlacePointsAppendDuringUploadDoesNotLosePoints() async throws {
        let s = try store()
        let rec = UUID()
        try s.record(point(0), recording: rec)
        try s.record(point(1), recording: rec)

        final class MutatingServer: SyncTransport, @unchecked Sendable {
            struct Pt: Decodable {}
            struct Payload: Decodable { let start: Int; let points: [Pt] }
            let store: SyncStore
            let rec: UUID
            let extra: GPSPoint
            let track: String
            var injected = false
            var uploads: [(start: Int, count: Int)] = []
            init(store: SyncStore, rec: UUID, extra: GPSPoint, track: String) {
                self.store = store; self.rec = rec; self.extra = extra; self.track = track
            }
            func send(_ request: URLRequest) async throws -> (Data, Int) {
                let path = request.url!.path.replacingOccurrences(of: "/api/v1/sync/", with: "")
                if request.httpMethod == "PUT", path == "tracks/\(rec.uuidString.lowercased())" {
                    let body = try JSONDecoder().decode(Payload.self, from: request.httpBody ?? Data())
                    uploads.append((body.start, body.points.count))
                    if !injected {
                        injected = true
                        // Simulate GPS fix arriving mid-upload!
                        try store.record(extra, recording: rec)
                    }
                    return (Data(#"{"track":"\#(track)","added":\#(body.points.count)}"#.utf8), 200)
                }
                if path == "changes" { return (Data(#"{"changes":[],"more":false,"cursor":""}"#.utf8), 200) }
                return (Data("{}".utf8), 200)
            }
        }
        let server = MutatingServer(store: s, rec: rec, extra: point(2), track: track)
        let engine = SyncEngine(api: SyncAPI(key: key)!, store: s, transport: server)
        _ = try await engine.run(allowBulk: true, year: 2026, timeZone: "UTC", activeRecording: rec)

        // The 3rd point appended mid-upload must NOT have been deleted — it must be uploaded in a follow-up PUT at start=2!
        XCTAssertEqual(server.uploads.count, 2)
        XCTAssertEqual(server.uploads[0].start, 0)
        XCTAssertEqual(server.uploads[0].count, 2)
        XCTAssertEqual(server.uploads[1].start, 2)
        XCTAssertEqual(server.uploads[1].count, 1)
        XCTAssertTrue(s.state.outbox.isEmpty)
    }
}
