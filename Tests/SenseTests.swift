import Foundation
import XCTest
@testable import TrackerCore

final class SenseTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_700_000)
    private func fix(_ s: Double, north: Double = 0, accuracy: Double = 5, speed: Double? = 0) -> GPSPoint {
        GPSPoint(id: UUID(), recordedAt: t0 + s, latitude: 53 + north / 111_195, longitude: 8,
                 horizontalAccuracy: accuracy, altitude: 10, speed: speed)
    }

    /// Runs fixes through the same steps as the recorder and returns the distance.
    private func record(_ fixes: [GPSPoint], minimum: Double, speedError: Double = 0.2) -> Double {
        var meter = SessionMeter()
        points(fixes, minimum: minimum, speedError: speedError).forEach { meter.add($0) }
        return meter.distance
    }

    private func saved(_ fixes: [GPSPoint], minimum: Double) -> Double {
        let list = points(fixes, minimum: minimum, speedError: 0.2)
        return zip(list, list.dropFirst()).reduce(0) { $0 + $1.1.distance(to: $1.0) }
    }

    private func points(_ fixes: [GPSPoint], minimum: Double, speedError: Double) -> [GPSPoint] {
        var rest = RestDetector(), result: [GPSPoint] = [], last: GPSPoint?
        for fix in fixes {
            rest.add(fix, speedError: speedError)
            for (point, step) in [(rest.leaving.map { rest.kept($0, after: last) }, 0), (rest.settled(fix, after: last), rest.step(for: fix, minimum: minimum))] {
                guard let point, RecordingGate.keeps(point, after: last, now: point.recordedAt, interval: 1, minimumDistance: step)
                else { continue }
                result.append(point)
                last = point
            }
        }
        return result
    }

    func testStillnessHoldsForEveryAccuracyAndInterval() {
        for seed in 1...5 {
            for accuracy in [8.0, 15, 30] {
                for interval in [1, 3, 10] {
                    // Errors stay similar for about half a minute, like those of real receivers.
                    var wave = Double(seed), drift = 0.0
                    let keep = exp(-Double(interval) / 30)
                    let fixes = stride(from: 0, through: 660, by: interval).map { s -> GPSPoint in
                        wave = (wave * 16807).truncatingRemainder(dividingBy: 2147483647)
                        drift = keep * drift + (1 - keep * keep).squareRoot() * accuracy * (wave / 2147483647 * 2 - 1) * 1.7 * 0.7
                        return fix(Double(s), north: drift, accuracy: accuracy, speed: wave.truncatingRemainder(dividingBy: 20) / 10)
                    }
                    XCTAssertLessThan(record(fixes, minimum: 0, speedError: 1.5), 1, "±\(accuracy) m, \(interval) s, seed \(seed)")
                }
            }
        }
    }

    func testAStopAddsNoOffset() {
        // 306 m at 1.5 m/s, ten minutes at a red light where the position wanders 8 m, then 300 m on.
        let walk = (0...204).map { fix(Double($0), north: Double($0) * 1.5, speed: 1.5) }
        let stop = (205...810).map { fix(Double($0), north: $0 < 240 ? 306 : 314, speed: 0) }
        let on = (811...1010).map { fix(Double($0), north: 306 + Double($0 - 810) * 1.5, speed: 1.5) }
        // The saved points: statistics and the Webkonto add them up without the filter of the meter.
        XCTAssertEqual(saved(walk + stop, minimum: 10), 306, accuracy: 1)
        XCTAssertEqual(saved(walk + stop + on, minimum: 10), 606, accuracy: 12)
    }

    func testStandingBeforeTheWalkIsNoMovement() {
        var rest = RestDetector()
        for s in 0...100 { rest.add(fix(Double(s))) }
        for s in 101...130 {
            rest.add(fix(Double(s), north: Double(s - 100) * 1.5, speed: 1.5))
            if let left = rest.leaving {
                XCTAssertEqual(left.recordedAt.timeIntervalSince(t0), 103, accuracy: 1)
                XCTAssertEqual(left.latitude, 53)
                return
            }
        }
        XCTFail("The walk was not noticed")
    }

    func testWanderingPositionsAddNoDistanceButSlowWalksCount() {
        struct Noise: RandomNumberGenerator {
            var state: UInt64
            mutating func next() -> UInt64 {
                state &+= 0x9E37_79B9_7F4A_7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                return z ^ (z >> 31)
            }
        }
        for seed in 1...20 {
            var noise = Noise(state: UInt64(seed))
            // Positions drift slowly by about 7 metres around the truth, as they do indoors.
            func track(seconds: Int, speed: Double) -> [GPSPoint] {
                var drift = 0.0
                return (0...seconds).map { s in
                    drift = 0.97 * drift + Double.random(in: -3...3, using: &noise)
                    return fix(Double(s), north: Double(s) * speed + drift, accuracy: 10,
                               speed: max(0, speed + Double.random(in: -0.2...0.2, using: &noise)))
                }
            }
            XCTAssertLessThan(record(track(seconds: 900, speed: 0), minimum: 0), 1, "lying, seed \(seed)")
            // Indoors: invented speeds of up to 7 km/h, but with a large error.
            let indoors = track(seconds: 900, speed: 0).map {
                GPSPoint(id: $0.id, recordedAt: $0.recordedAt, latitude: $0.latitude, longitude: $0.longitude,
                         horizontalAccuracy: 10, altitude: nil, speed: Double.random(in: 0...2, using: &noise))
            }
            XCTAssertLessThan(record(indoors, minimum: 0, speedError: 1.9), 1, "indoors, seed \(seed)")
            // 2 km/h for ten minutes.
            XCTAssertGreaterThan(record(track(seconds: 600, speed: 0.55), minimum: 10), 300, "slow, seed \(seed)")
            XCTAssertEqual(record(track(seconds: 120, speed: 15), minimum: 5), 1800, accuracy: 60)
        }
    }

    func testRestStartsAfterThreeMinutesAndEndsWithMovement() {
        var rest = RestDetector()
        for s in stride(from: 0.0, through: 170, by: 10) { rest.add(fix(s, north: s.truncatingRemainder(dividingBy: 20))) }
        XCTAssertFalse(rest.resting)
        rest.add(fix(180))
        XCTAssertTrue(rest.resting)
        // A coarse position 60 m away is still the same place and is recorded there.
        let coarse = fix(300, north: 60, accuracy: 65, speed: nil)
        rest.add(coarse)
        XCTAssertTrue(rest.resting)
        XCTAssertEqual(rest.settled(coarse).latitude, 53, accuracy: 0.0002)
        XCTAssertEqual(rest.settled(coarse).recordedAt, coarse.recordedAt)
        rest.add(fix(330, north: 200, accuracy: 65, speed: nil))
        XCTAssertFalse(rest.resting)
        // The sensors end the rest at once.
        for s in [340.0, 700] { rest.add(fix(s, north: 200)) }
        XCTAssertTrue(rest.resting)
        rest.wake(at: t0 + 710)
        XCTAssertEqual(rest.restSeconds(at: t0 + 710), 380)
        XCTAssertFalse(rest.resting)
        rest.add(fix(720, north: 200))
        XCTAssertFalse(rest.resting)
    }

    func testSlowWalkIsNoRest() {
        var rest = RestDetector()
        for s in stride(from: 0.0, through: 1200, by: 10) { rest.add(fix(s, north: s * 0.4, speed: 0.4)); XCTAssertFalse(rest.resting) }
    }

    func testModesAreSplitAndCorrected() throws {
        var modes = ModeMeter()
        func sample(_ s: Double, _ mode: TravelMode?, sure: Bool = true) -> MotionSample {
            MotionSample(time: t0 + s, mode: mode, still: mode == nil, confident: sure)
        }
        modes.note(sample(0, .walking))
        modes.add(metres: 140, seconds: 100, at: t0 + 100)
        modes.note(sample(101, .cycling, sure: false))
        XCTAssertEqual(modes.current, .walking)
        modes.note(sample(110, .cycling))
        modes.add(metres: 5, seconds: 5, at: t0 + 115)
        XCTAssertEqual(modes.current, .walking)
        modes.add(metres: 500, seconds: 100, at: t0 + 215)
        XCTAssertEqual(modes.current, .cycling)
        // 90 km/h is no bicycle, whatever the sensors say.
        modes.add(metres: 2500, seconds: 100, at: t0 + 315)
        XCTAssertEqual(modes.sums.map(\.mode), [.vehicle, .cycling, .walking])
        XCTAssertEqual(modes.sums.map(\.sum.metres), [2500, 500, 145])
        XCTAssertEqual(try JSONDecoder().decode(ModeMeter.self, from: JSONEncoder().encode(modes)), modes)
    }

    func testAutoStart() {
        func sample(_ ago: Double, _ mode: TravelMode?, still: Bool = false) -> MotionSample {
            MotionSample(time: t0 - ago, mode: mode, still: still, confident: true)
        }
        XCTAssertEqual(AutoStart.departure([sample(400, nil, still: true), sample(100, .walking)], speed: nil, now: t0), .walking)
        XCTAssertNil(AutoStart.departure([sample(400, nil, still: true), sample(40, .walking)], speed: nil, now: t0))
        XCTAssertEqual(AutoStart.departure([sample(150, .walking), sample(50, .vehicle)], speed: nil, now: t0), .vehicle)
        XCTAssertNil(AutoStart.departure([sample(500, .walking), sample(90, nil, still: true)], speed: 0, now: t0))
        XCTAssertNil(AutoStart.departure([], speed: 1.2, now: t0))
        XCTAssertEqual(AutoStart.departure([], speed: 14, now: t0), .vehicle)
        XCTAssertFalse(AutoStart.allowed(now: t0, stopped: t0 - 60, asked: nil))
        XCTAssertFalse(AutoStart.allowed(now: t0, stopped: nil, asked: t0 - 1800))
        XCTAssertTrue(AutoStart.allowed(now: t0, stopped: t0 - 1000, asked: t0 - 4000))
    }

    func testLogNamesCausesAndSurvivesTheFile() throws {
        var log = RecordingLog(id: UUID(), startedAt: t0, profile: "Sport")
        log.add(.started, at: t0)
        log.add(.signalLost, at: t0 + 10)
        log.add(.signalLost, at: t0 + 20)
        XCTAssertEqual(log.events.count, 2)
        XCTAssertEqual(log.absence(since: t0 + 100, booted: t0 - 5000), .endedBySystem)
        XCTAssertEqual(log.absence(since: t0 + 100, booted: t0 + 200), .restarted)
        log.closing = t0 + 101
        XCTAssertEqual(log.absence(since: t0 + 100, booted: nil), .closedApp)
        log.gap(from: t0 + 100, to: t0 + 200, cause: .noSignal)
        XCTAssertTrue(log.gaps.isEmpty)
        log.gap(from: t0 + 100, to: t0 + 600, cause: .closedApp)
        log.endedAt = t0 + 1000
        XCTAssertEqual(log.coverage(until: t0), 0.5, accuracy: 0.001)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = RecordingLogStore(folder: folder)
        try store.save(log)
        XCTAssertEqual(store.load(log.id), log)
        XCTAssertEqual(store.all().map(\.id), [log.id])
    }

    // MARK: Days

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    private func day(_ text: String) -> Date { LocalStats.day(text, calendar: calendar)! }

    func testDayBookSplitsAtMidnightAndCountsUploadedOnce() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try SyncStore(root: root)
        let id = UUID(), server = UUID()
        let start = date("2026-12-30T22:58:00Z") // 23:58 in Berlin
        let points = (0..<5).map { i in
            GPSPoint(id: UUID(), recordedAt: start + Double(i) * 60, latitude: 53 + Double(i) * 0.001, longitude: 8,
                     horizontalAccuracy: 5, altitude: 10, speed: 2)
        }
        try store.recordBatch(points, recording: id, handoff: false)
        try store.update { $0.tracks[server] = SyncTrack(client: id, first: start, last: start + 240, points: 5, loaded: true) }
        let book = await DayBook().days(from: store, calendar: calendar)
        XCTAssertEqual(book.tracks, 1)
        XCTAssertEqual(Set(book.days.keys), [day("2026-12-30"), day("2026-12-31")])
        XCTAssertEqual(book.days[day("2026-12-31")]?.metres ?? 0, 222, accuracy: 2)
        let only = await DayBook().days(from: store, in: [DateInterval(start: day("2026-12-31"), duration: 86400)], calendar: calendar)
        XCTAssertEqual(Array(only.days.keys), [day("2026-12-31")])
        let lines = await DayBook().lines(of: DateInterval(start: day("2026-12-31"), duration: 86400), from: store)
        XCTAssertEqual(lines.map(\.count), [3])
    }

    func testLocalStatsMatchServerFields() {
        let book = DayBook.Result(days: [
            day("2025-06-01"): .init(metres: 1000, seconds: 100, climb: 5, points: 10),
            day("2026-12-29"): .init(metres: 2000, seconds: 200, climb: 50, points: 20),
            day("2026-12-30"): .init(metres: 4000, seconds: 400, climb: 1, points: 30)
        ], tracks: 3)
        let now = date("2026-12-31T10:00:00Z")
        let year = LocalStats.make(book, year: 2026, today: now, calendar: calendar)
        XCTAssertEqual(year["metres"], .number(6000))
        XCTAssertEqual(year["current_streak"], .number(2))
        XCTAssertEqual(year["best_month"], .number(12))
        XCTAssertEqual(year["longest_day"], .object(["day": .string("2026-12-30"), "metres": .number(4000)]))
        XCTAssertEqual(year["steepest_day"], .object(["day": .string("2026-12-29"), "climb": .number(50)]))
        guard case .array(let weekdays)? = year["weekdays"] else { return XCTFail() }
        XCTAssertEqual(weekdays[1], .number(2000)) // Tuesday
        let all = LocalStats.make(book, year: 0, today: now, calendar: calendar)
        XCTAssertEqual(all["years"], .object(["2025": .number(1000), "2026": .number(6000)]))
        XCTAssertEqual(LocalStats.make(book, year: 2024, today: now, calendar: calendar), [:])
    }

    func testLookBackPlansOneNoticePerDayWithFixedKeys() {
        let days: [Date: DayBook.Sum] = [
            day("2025-12-31"): .init(metres: 12_000, seconds: 3600),
            day("2024-12-31"): .init(metres: 9000, seconds: 3600),
            day("2026-01-01"): .init(metres: 299, seconds: 60),   // too short
            day("2023-01-01"): .init(metres: 3000, seconds: 600),
            day("2026-12-05"): .init(metres: 7000, seconds: 600)
        ]
        func plan(_ now: String) -> [LookBack.Notice] {
            LookBack.plan(now: date(now), first: day("2020-01-01"), days: days, memories: true, months: true, calendar: calendar,
                          distance: { "\(Int($0)) m" }, duration: { "\(Int($0)) s" })
        }
        let early = plan("2026-12-31T07:00:00Z")
        XCTAssertEqual(early.map(\.key), ["memory:2026-12-31", "memory:2027-01-01", "month:2026-12"])
        XCTAssertEqual(early.map(\.link), ["day=2025-12-31", "day=2023-01-01", "month=2026-12"])
        XCTAssertEqual(early[0].title, "Heute vor einem Jahr")
        XCTAssertEqual(early[1].title, "Heute vor 4 Jahren")
        XCTAssertEqual(early[2].body, "7000 m an 1 Tag.")
        XCTAssertEqual(early[0].due, date("2026-12-31T08:00:00Z"))
        XCTAssertEqual(plan("2026-12-31T09:00:00Z").map(\.key), ["memory:2027-01-01", "month:2026-12"])
        XCTAssertEqual(LookBack.memories(on: day("2024-02-29"), first: day("2019-01-01"), in: [day("2023-02-28"): .init(metres: 5000)],
                                         calendar: calendar), [])
        let ranges = LookBack.ranges(now: date("2026-12-31T07:00:00Z"), first: day("2020-01-01"), calendar: calendar)
        XCTAssertTrue(days.keys.allSatisfy { d in ranges.contains { d >= $0.start && d < $0.end } })
    }

    // MARK: Notices

    private func notice(_ key: String, due: Double, read: Bool = false, dismissed: Bool = false) -> SyncNotice {
        SyncNotice(key: key, title: "Titel", body: "Text", due: t0 + due, read: read, dismissed: dismissed)
    }

    func testNoticesStayInStepWithTheServer() throws {
        var book = NoticeBook()
        book.add(notice("recording:a", due: -10))
        book.add(notice("recording:a", due: 0))
        XCTAssertEqual(book.visible(at: t0).map(\.key), ["recording:a"])
        let first = book.package()
        XCTAssertEqual(first.map(\.key), ["recording:a"])
        // Read while the request is under way: the change must not get lost.
        book.mark("recording:a", read: true)
        book.merge([notice("recording:a", due: -10), notice("memory:x", due: 3600), notice("import:1:done", due: -60)], sent: first, at: t0)
        XCTAssertEqual(book.items["recording:a"]?.read, true)
        XCTAssertEqual(book.package().map(\.key), ["recording:a"])
        XCTAssertEqual(book.visible(at: t0).map(\.key), ["recording:a", "import:1:done"])
        XCTAssertEqual(book.unread(at: t0), 1)
        book.merge([notice("recording:a", due: -10, read: true)], sent: book.package(), at: t0)
        XCTAssertTrue(book.package().isEmpty)
        // No longer on the server: gone here as well.
        XCTAssertNil(book.items["import:1:done"])
        book.mark("recording:a", dismissed: true)
        XCTAssertTrue(book.visible(at: t0).isEmpty)
        XCTAssertEqual(try JSONDecoder().decode(NoticeBook.self, from: JSONEncoder().encode(book)), book)
    }

    func testEachNoticeSignalsOnce() {
        var book = NoticeBook()
        book.merge([notice("memory:x", due: 3600), notice("import:1:done", due: -60), notice("import:2:done", due: -90000),
                    notice("import:3:done", due: -5, read: true), notice("recording:z", due: -5)], sent: [], at: t0)
        let plan = book.signals(at: t0)
        XCTAssertEqual(plan.now.map(\.key), ["import:1:done"])
        XCTAssertEqual(plan.later.map(\.key), ["memory:x"])
        XCTAssertTrue(book.signals(at: t0).now.isEmpty)
        // iOS has shown the planned one meanwhile.
        XCTAssertTrue(book.signals(at: t0 + 3700).now.isEmpty)
        XCTAssertEqual(book.visible(at: t0 + 3700).first?.key, "memory:x")
    }

    func testOwnLookBacksOnlyFillWhatTheServerDoesNotKnow() {
        var book = NoticeBook()
        let own = [LookBack.Notice(key: "memory:near", title: "A", body: "", due: t0 + 3600, link: "day=2025-12-31"),
                   LookBack.Notice(key: "memory:far", title: "B", body: "", due: t0 + 9 * 86400, link: "day=2026-01-09"),
                   LookBack.Notice(key: "month:2026-12", title: "C", body: "", due: t0 + 3600, link: "month=2026-12")]
        book.plan(own, at: t0)
        XCTAssertEqual(book.items.count, 3)
        XCTAssertTrue(book.package().isEmpty) // nothing to send before it was shown
        book.merge([], sent: [], at: t0)
        book.plan(own, at: t0)
        // The server looks seven days ahead for memories; it has none for tomorrow.
        XCTAssertEqual(Set(book.items.keys), ["memory:far", "month:2026-12"])
        book.plan([], at: t0)
        XCTAssertTrue(book.items.isEmpty)
        book.plan(own, at: t0)
        XCTAssertEqual(book.package(at: t0 + 4000).map(\.key), ["month:2026-12"])
    }

    func testNoticeJSON() throws {
        let json = #"{"notices":[{"key":"memory:2026-12-31","kind":"memory","title":"T","body":null,"link":"day=2025-12-31","created":"2026-12-25T00:00:00+00:00","due":"2026-12-31T08:00:00.000Z","read":false,"dismissed":false,"neu":1},{"kaputt":true}]}"#
        let list = try SyncNotice.list(Data(json.utf8))
        XCTAssertEqual(list, [SyncNotice(key: "memory:2026-12-31", title: "T", body: "", link: "day=2025-12-31", due: date("2026-12-31T08:00:00Z"))])
        XCTAssertThrowsError(try SyncNotice.list(Data("{}".utf8)))
    }
}
