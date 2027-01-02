import Foundation
import XCTest
@testable import TrackerCore

final class InsightTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_700_000)
    /// North at the given speeds, one point every 10 s.
    private func way(_ speeds: [Double], gap: Int? = nil) -> [TrackPoint] {
        var metres = 0.0
        var list = [TrackPoint(segment: 0, seq: 0, time: t0, lat: 53, lon: 8, altitude: 0)]
        for (i, v) in speeds.enumerated() {
            metres += v * 10
            list.append(TrackPoint(segment: 0, seq: i + 1 + (gap.map { i >= $0 ? 1 : 0 } ?? 0), time: t0 + Double(i + 1) * 10,
                                   lat: 53 + metres / 111_194.93, lon: 8, altitude: metres / 100))
        }
        return list
    }

    func testSplitsShareStepsAtTheLimit() {
        // 2.3 km: 1 km at 2 m/s, the rest at 4 m/s.
        let result = TrackInsights.make(way(Array(repeating: 2, count: 50) + Array(repeating: 4, count: 33)), unit: 1000)
        XCTAssertEqual(result.splits.map(\.id), [1, 2, 3])
        XCTAssertEqual(result.splits[0].seconds, 500, accuracy: 1)
        XCTAssertEqual(result.splits[1].seconds, 250, accuracy: 1)
        XCTAssertEqual(result.splits[2].metres, 320, accuracy: 1)
        XCTAssertEqual(result.splits.reduce(0) { $0 + $1.ascent }, 23, accuracy: 3.1)
        XCTAssertEqual(result.speeds.first?.speed ?? 0, 2, accuracy: 0.01)
        XCTAssertEqual(result.speeds.last?.speed ?? 0, 4, accuracy: 0.01)
        XCTAssertTrue(TrackInsights.make(way([5]), unit: 1000).splits.isEmpty)
        XCTAssertEqual(TrackInsights.make([], unit: 1000), .init())
    }

    func testOneLongStepCrossesSeveralLimits() {
        let result = TrackInsights.make(way([250]), unit: 1000)
        XCTAssertEqual(result.splits.map { $0.metres.rounded() }, [1000, 1000, 500])
        XCTAssertEqual(result.splits.map { $0.seconds.rounded() }, [4, 4, 2])
    }

    func testPiecesHaveFiveLevelsAndKeepGaps() {
        let speeds = (0..<100).map { Double($0 / 20 + 1) }
        let pieces = TrackInsights.pieces(way(speeds))
        XCTAssertEqual(pieces.first?.level, 0)
        XCTAssertEqual(pieces.last?.level, 4)
        XCTAssertEqual(Set(pieces.map(\.level)), [0, 1, 2, 3, 4])
        XCTAssertEqual(pieces.map(\.id), Array(pieces.indices))
        let broken = TrackInsights.pieces(way(Array(repeating: 2, count: 20), gap: 10))
        XCTAssertEqual(broken.count, 2)
        XCTAssertNotEqual(broken[0].points.last, broken[1].points.first)
    }

    func testSharedPictureHidesEndsAndZones() {
        let sections = [way(Array(repeating: 10, count: 20))] // 2 km
        let cut = TrackInsights.hidingEnds(sections, metres: 150)
        XCTAssertEqual(cut.count, 1)
        XCTAssertEqual(cut[0].count, 17)
        let middle = sections[0][10]
        XCTAssertEqual(TrackInsights.hidingZones(sections, zones: [(middle.lat, middle.lon, 150)]).count, 2)
        XCTAssertTrue(TrackInsights.hidingEnds([way([1, 1])]).isEmpty)
    }

    func testGoalsAndCalendar() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let day = { (t: String) in LocalStats.day(t, calendar: c)! }
        // 1 January 2027 is a Friday; its week began on 28 December.
        let week = Goals.weekInterval(day("2027-01-01"), calendar: c)
        XCTAssertEqual(week?.start, day("2026-12-28"))
        XCTAssertEqual(Goals.sum([day("2026-12-27"): .init(metres: 1), day("2026-12-28"): .init(metres: 2), day("2027-01-03"): .init(metres: 4)], in: week), 6)
        XCTAssertEqual(Goals.value(Goals.week, in: [Goals.week: .number(20000)]), 20000)
        XCTAssertNil(Goals.value(Goals.week, in: [Goals.week: .null]))
        XCTAssertEqual([0, 1, 5000, 15000, 40000].map(DayLevel.of), [0, 1, 2, 3, 4])
        let weeks = DayLevel.weeks(of: day("2027-01-15"), calendar: c)
        XCTAssertEqual(weeks.count, 5)
        XCTAssertEqual(weeks[0][4], day("2027-01-01"))
        XCTAssertNil(weeks[0][3])
        XCTAssertEqual(weeks[4][6], day("2027-01-31"))
    }

    func testPauseBreaksTheLineAndWithdrawKeepsUploads() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SyncStore(root: root)
        func points(_ from: Double) -> [GPSPoint] {
            (0..<3).map { GPSPoint(id: UUID(), recordedAt: t0 + from + Double($0) * 10, latitude: 53 + Double($0) * 0.001, longitude: 8,
                                   horizontalAccuracy: 5, altitude: nil, speed: 1) }
        }
        let id = UUID()
        try store.breakSequence(of: id)
        try store.recordBatch(points(0), recording: id, handoff: false)
        try store.breakSequence(of: id)
        try store.recordBatch(points(60), recording: id, handoff: false)
        let recording = try XCTUnwrap(store.localRecordings().first)
        XCTAssertEqual(recording.points.map(\.seq), [0, 1, 2, 4, 5, 6])
        XCTAssertEqual(TrackPoint.sections(recording.points).map(\.count), [3, 3])
        XCTAssertTrue(try store.withdraw(id))
        XCTAssertTrue(store.localRecordings().isEmpty)
        // The first part has been uploaded.
        try store.update { $0.nextSeq[id] = 3 }
        try store.recordBatch(points(60), recording: id, handoff: false)
        XCTAssertFalse(try store.withdraw(id))
        XCTAssertEqual(store.localRecordings().count, 1)

        let fixes = points(0).compactMap(SyncFix.init)
        let later = points(600).compactMap(SyncFix.init)
        let first = try store.importTracks([("Runde", fixes), (nil, later), ("leer", [])])
        XCTAssertEqual(first.points, 6)
        XCTAssertEqual(first.repeated, 0)
        // The same file again.
        let again = try store.importTracks([("Runde", fixes)])
        XCTAssertEqual(again.points, 0)
        XCTAssertEqual(again.repeated, 1)
        XCTAssertEqual(store.localRecordings().count, 3)
        XCTAssertEqual(store.state.names?.values.sorted(), ["Runde"])
    }

    func testMeterForgetsTheWayDuringAPause() {
        var meter = SessionMeter()
        func point(_ s: Double, _ north: Double) -> GPSPoint {
            GPSPoint(id: UUID(), recordedAt: t0 + s, latitude: 53 + north / 111_195, longitude: 8, horizontalAccuracy: 5, altitude: nil, speed: 2)
        }
        meter.add(point(0, 0)); meter.add(point(10, 20))
        meter.interrupt()
        meter.add(point(60, 500)); meter.add(point(70, 520))
        XCTAssertEqual(meter.distance, 40, accuracy: 0.5)
        XCTAssertEqual(meter.movingSeconds, 20)
    }

    func testNamesTravelWithTheNotices() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SyncStore(root: root)
        let track = UUID(), client = UUID(), unknown = UUID()
        func feed(_ name: String) throws {
            try store.apply(JSONDecoder().decode(SyncPage.self, from: Data("""
                {"changes":[{"kind":"track","id":"\(track)","client":"\(client)","deleted":false,"points":3,"name":\(name)}],"more":false,"cursor":"a"}
                """.utf8)))
        }
        try store.rename(client, to: " Ru\nnde\t")
        try store.rename(unknown, to: "Später")
        XCTAssertTrue(store.namesToSend().isEmpty)
        try feed("\"Alt\"")
        XCTAssertEqual(store.state.name(of: track), "Ru nde")
        XCTAssertEqual(store.namesToSend(), [client: "Ru nde"])

        let server = FakeServer()
        server.on("POST changes", 200, "{\"notices\":[],\"renamed\":[\"\(client.uuidString.lowercased())\"]}")
        let api = SyncAPI(key: Data(String(repeating: "a", count: 43).utf8))!
        let engine = SyncEngine(api: api, store: store, transport: server)
        let list = try await engine.exchangeNotices([], timeZone: "Europe/Berlin")
        XCTAssertEqual(list?.count, 0)
        XCTAssertTrue(store.namesToSend().isEmpty)
        // Renamed on another device, then the name is removed there.
        try feed("\"Neu\"")
        XCTAssertEqual(store.state.name(of: track), "Neu")
        try feed("null")
        XCTAssertNil(store.state.name(of: track))
        XCTAssertEqual(store.state.names, [unknown: "Später"])
    }

    func testRecordingsOfVersionOneAreTakenOverOnce() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SyncStore(root: root)
        let id = UUID()
        func point(_ time: String, _ lat: Double, _ more: String = "") -> String {
            "{\"latitude\":\(lat),\"longitude\":8.2,\"timestamp\":\"2026-05-01T10:00:\(time)Z\",\"horizontalAccuracyM\":8\(more)}"
        }
        let head = "\"dayKey\":\"2026-05-01\",\"distanceM\":9,\"captureMode\":\"backgroundAlways\",\"startedAt\":\"2026-05-01T10:00:00Z\",\"endedAt\":\"2026-05-01T10:01:00Z\""
        let points = [point("10", 53.11), point("00", 53.1, ",\"altitudeM\":12.5,\"verticalAccuracyM\":3"), point("10", 53.12), point("20", 99)]
        let data = Data("""
            {"schemaVersion":1,"tracks":[{"id":"\(id)",\(head),"points":[\(points.joined(separator: ","))]},{"id":"\(UUID())",\(head),"points":[]}]}
            """.utf8)
        let tracks = try LegacyTracks.read(data)
        XCTAssertEqual(tracks.map(\.id), [id])
        XCTAssertEqual(tracks[0].fixes.map(\.lat), [53.1, 53.11])
        XCTAssertEqual(tracks[0].fixes[0].altitude, 12.5)
        XCTAssertEqual(try store.adopt(tracks), 1)
        XCTAssertEqual(try store.adopt(tracks), 0)
        XCTAssertEqual(store.localRecordings().map(\.id), [id])
        XCTAssertThrowsError(try LegacyTracks.read(Data("{}".utf8)))
    }
}
