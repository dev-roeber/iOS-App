import Foundation

// Connection to the Webkonto in words (tested on Linux): where the sync stands, what the last ones did, and the steps of pairing.

/// One sentence about the sync for the account page and the first line of the tab "Konto".
struct SyncStanding: Equatable, Sendable {
    enum Tone: Equatable, Sendable { case good, busy, waiting, warning }
    let title: String
    let icon: String
    let tone: Tone

    struct Input {
        var pending = false, removed = false, running = false, paused = false
        var fraction: Double?
        var online = true, bulkAllowed = true
        var recording: RunningRecording?
    }

    static func make(_ state: SyncState, _ now: Input) -> SyncStanding {
        func standing(_ title: String, _ icon: String, _ tone: Tone) -> SyncStanding { .init(title: title, icon: icon, tone: tone) }
        if now.pending { return standing("Bestätigung im Browser fehlt", "hourglass", .waiting) }
        if now.removed { return standing("Gerät wurde getrennt", "link.badge.plus", .warning) }
        if now.running {
            if now.paused { return standing("Kurze Pause, geht gleich weiter", "pause.circle.fill", .waiting) }
            let share = now.fraction.map { " · \(Int((min(1, max(0, $0)) * 100).rounded())) %" } ?? ""
            return standing("Abgleich läuft" + share, "arrow.triangle.2.circlepath", .busy)
        }
        if !now.online { return standing("Kein Netz", "wifi.slash", .waiting) }
        if state.lastError == SyncError.notAllowed.errorDescription { return standing("Abgleich im Browser erlauben", "hand.raised.fill", .warning) }
        if state.lastError?.hasPrefix("Abgleich pausiert") == true { return standing("Kurze Pause, geht gleich weiter", "pause.circle.fill", .waiting) }
        if state.lastError != nil { return standing("Abgleich prüfen", "exclamationmark.triangle.fill", .warning) }
        let open = state.outbox.count
        let absent = state.missing(now.recording), missing = absent.tracks + absent.photos
        if !now.bulkAllowed, open + missing > 0, state.outbox.allSatisfy(\.bulk) { return standing("Wartet auf WLAN", "wifi.exclamationmark", .waiting) }
        if open > 0 { return standing(open == 1 ? "1 Änderung wartet" : "\(open) Änderungen warten", "tray.and.arrow.up.fill", .waiting) }
        if missing > 0 { return standing(what(absent) + " noch zu laden", "arrow.down.circle.fill", .waiting) }
        if state.lastSync == nil { return standing("Noch kein Abgleich", "circle.dashed", .waiting) }
        return standing("Alles auf dem neuesten Stand", "checkmark.circle.fill", .good)
    }
}

private func what(_ missing: (tracks: Int, photos: Int)) -> String {
    let tracks = missing.tracks == 1 ? "1 Strecke" : "\(missing.tracks) Strecken", photos = missing.photos == 1 ? "1 Foto" : "\(missing.photos) Fotos"
    return missing.photos == 0 ? tracks : missing.tracks == 0 ? photos : "\(tracks), \(photos)"
}

/// The last syncs of this phone. Runs without a change become one line.
struct SyncLog: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        var time: Date
        var tracks = 0, photos = 0, sentTracks = 0, sentPhotos = 0, sentOther = 0
        /// Names, zones, deletions and settings from other devices.
        var changes = 0
        var error: String?
        var runs = 1

        var quiet: Bool { error == nil && tracks + photos + sentTracks + sentPhotos + sentOther + changes == 0 }
        var failed: Bool { error != nil }

        var text: String {
            if let error { return error }
            if quiet { return runs == 1 ? "Nichts Neues" : "\(runs)-mal nichts Neues" }
            func part(_ count: Int, _ one: String, _ many: String, _ done: String) -> String? {
                count == 0 ? nil : "\(count == 1 ? "1 " + one : "\(count.formatted()) " + many) \(done)"
            }
            let parts = [part(tracks, "Strecke", "Strecken", "geladen"), part(photos, "Foto", "Fotos", "geladen"),
                         part(sentTracks, "Strecke", "Strecken", "gesendet"), part(sentPhotos, "Foto", "Fotos", "gesendet"),
                         part(sentOther, "Änderung", "Änderungen", "gesendet")].compactMap { $0 }
            return parts.isEmpty ? part(changes, "Änderung", "Änderungen", "übernommen")! : parts.joined(separator: ", ")
        }
    }

    static let limit = 20
    /// The newest first.
    private(set) var entries: [Entry] = []

    mutating func add(_ entry: Entry) {
        if let last = entries.first, (entry.quiet && last.quiet) || (entry.error != nil && entry.error == last.error) {
            entries[0].time = entry.time
            entries[0].runs += 1
            return
        }
        entries.insert(entry, at: 0)
        entries.removeLast(max(0, entries.count - Self.limit))
    }

    /// What one sync did, from the state before and after it.
    static func entry(from old: SyncState, to new: SyncState, pulled: Int, pushed: Int, error: String?, time: Date) -> Entry {
        var entry = Entry(time: time)
        entry.error = error
        entry.tracks = new.tracks.filter { $0.value.loaded && old.tracks[$0.key]?.loaded != true }.count
        entry.photos = new.photos.filter { $0.value.loaded && old.photos[$0.key]?.loaded != true }.count
        guard pushed > 0 else { entry.changes = pulled; return entry }
        func kinds(_ list: [SyncOutgoing]) -> (tracks: Set<UUID>, photos: Int, other: Int) {
            var tracks: Set<UUID> = [], photos = 0, other = 0
            for item in list {
                switch item {
                case .points(let client, _, _): tracks.insert(client)
                case .photo: photos += 1
                default: other += 1
                }
            }
            return (tracks, photos, other)
        }
        let before = kinds(old.outbox), after = kinds(new.outbox)
        entry.sentTracks = before.tracks.subtracting(after.tracks).count
        entry.sentPhotos = max(0, before.photos - after.photos)
        entry.sentOther = max(0, before.other - after.other)
        // The own uploads come back in the list of changes.
        if entry.quiet { entry.changes = max(pulled, pushed) }
        return entry
    }

    static func read(_ root: URL) -> SyncLog {
        (try? JSONDecoder().decode(SyncLog.self, from: Data(contentsOf: root.appendingPathComponent("sync-log.json")))) ?? SyncLog()
    }
    func write(_ root: URL) {
        try? JSONEncoder().encode(self).write(to: root.appendingPathComponent("sync-log.json"), options: .atomic)
    }
}
