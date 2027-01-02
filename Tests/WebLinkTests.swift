import Foundation
import XCTest
@testable import TrackerCore

final class WebLinkTests: XCTestCase {
    private func track(loaded: Bool) -> SyncTrack { SyncTrack(client: nil, first: nil, last: nil, points: 2, loaded: loaded) }

    func testStandingNamesWhatMattersMost() {
        var state = SyncState()
        func title(_ input: SyncStanding.Input = .init()) -> String { SyncStanding.make(state, input).title }
        XCTAssertEqual(title(), "Noch kein Abgleich")
        state.lastSync = Date()
        XCTAssertEqual(SyncStanding.make(state, .init()).tone, .good)
        XCTAssertEqual(title(.init(running: true, fraction: 0.634)), "Abgleich läuft · 63 %")
        XCTAssertEqual(title(.init(online: false)), "Kein Netz")
        XCTAssertEqual(title(.init(pending: true, running: true)), "Bestätigung im Browser fehlt")
        state.tracks[UUID()] = track(loaded: false)
        XCTAssertEqual(title(), "1 Strecke noch zu laden")
        XCTAssertEqual(title(.init(bulkAllowed: false)), "Wartet auf WLAN")
        state.outbox = [.deleteTrack(UUID())]
        XCTAssertEqual(title(.init(bulkAllowed: false)), "1 Änderung wartet")
        state.lastError = SyncError.notAllowed.errorDescription
        XCTAssertEqual(title(), "Abgleich im Browser erlauben")
    }

    func testRunningRecordingIsNotMissing() {
        let start = Date(), id = UUID()
        var state = SyncState()
        state.lastSync = start
        // Sent in parts, and live without the id of the recording.
        state.tracks[UUID()] = SyncTrack(client: id, first: start, last: start, points: 2, loaded: false)
        state.tracks[UUID()] = SyncTrack(client: nil, first: start, last: start.addingTimeInterval(60), points: 9, loaded: false)
        let running = RunningRecording(id: id, since: start)
        XCTAssertEqual(SyncStanding.make(state, .init(recording: running)).tone, .good)
        XCTAssertEqual(SyncStanding.make(state, .init(bulkAllowed: false, recording: running)).tone, .good)
        XCTAssertEqual(SyncStanding.make(state, .init()).title, "2 Strecken noch zu laden")
        state.tracks[UUID()] = SyncTrack(client: nil, first: nil, last: start.addingTimeInterval(-60), points: 9, loaded: false)
        XCTAssertEqual(SyncStanding.make(state, .init(recording: running)).title, "1 Strecke noch zu laden")
    }

    func testLogSaysWhatHappenedAndJoinsQuietRuns() throws {
        let client = UUID(), known = UUID(), now = Date()
        var old = SyncState(), new = SyncState()
        old.tracks = [known: track(loaded: true)]
        old.outbox = [.points(client: client, start: 0, fixes: []), .points(client: client, start: 1, fixes: []),
                      .photo(client: UUID(), taken: now, lat: nil, lon: nil)]
        new.tracks = [known: track(loaded: true), UUID(): track(loaded: true), UUID(): track(loaded: true), UUID(): track(loaded: false)]
        let busy = SyncLog.entry(from: old, to: new, pulled: 3, pushed: 3, error: nil, time: now)
        XCTAssertEqual(busy.text, "2 Strecken geladen, 1 Strecke gesendet, 1 Foto gesendet")
        XCTAssertEqual(SyncLog.entry(from: new, to: new, pulled: 1, pushed: 0, error: nil, time: now).text, "1 Änderung übernommen")

        var log = SyncLog()
        let quiet = SyncLog.entry(from: new, to: new, pulled: 0, pushed: 0, error: nil, time: now)
        for _ in 0..<3 { log.add(quiet) }
        XCTAssertEqual(log.entries.map(\.text), ["3-mal nichts Neues"])
        for _ in 0..<2 { log.add(SyncLog.entry(from: new, to: new, pulled: 0, pushed: 0, error: "Kein Netz", time: now)) }
        XCTAssertEqual(log.entries.count, 2)
        for _ in 0..<30 { log.add(busy) }
        XCTAssertEqual(log.entries.count, SyncLog.limit)

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        XCTAssertEqual(SyncLog.read(root), SyncLog())
        log.write(root)
        XCTAssertEqual(SyncLog.read(root), log)
    }
}
