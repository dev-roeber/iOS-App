import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Two-way sync with the LH2GPX Webkonto (contract: LH2GPX_Webseite docs/SYNC-API.md).
// The server is the source of truth: pull the change feed first, then push the outbox.
// This file has no UIKit dependency so it is tested on Linux (`swift test`).

/// Any JSON value, used for account settings that the website and the app share.
enum JSONValue: Codable, Equatable, Sendable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

struct SyncChange: Decodable, Equatable, Sendable {
    enum Kind: String, Decodable, Sendable { case track, photo, zone, settings }
    let kind: Kind
    let id: UUID
    let deleted: Bool
    var client: UUID?
    var first: Double?, last: Double?
    var points: Int?
    var taken: String?, day: String?, name: String?, track: String?
    var lat: Double?, lon: Double?
    var radius: Int?
    var data: [String: JSONValue]?
}

struct SyncPage: Decodable, Sendable {
    let changes: [SyncChange]
    let more: Bool
    let cursor: String
}

extension SyncPage {
    private enum Key: String, CodingKey { case changes, more, cursor }
    /// Kinds this version does not know yet are skipped instead of stopping every sync.
    private struct Entry: Decodable {
        enum Key: String, CodingKey { case kind }
        let change: SyncChange?
        init(from decoder: Decoder) throws {
            let kind = try decoder.container(keyedBy: Key.self).decode(String.self, forKey: .kind)
            change = SyncChange.Kind(rawValue: kind) == nil ? nil : try SyncChange(from: decoder)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        changes = try c.decode([Entry].self, forKey: .changes).compactMap(\.change)
        more = try c.decode(Bool.self, forKey: .more)
        cursor = try c.decode(String.self, forKey: .cursor)
    }
}

struct RemoteImport: Decodable, Identifiable, Sendable {
    let id: UUID
    let name: String?
    let state: String
    let points: Int?
    let size: Int64
    let received: Int64
    let progress: Double?
    let phase: String?
    let error: String?
}
struct ImportFeed: Decodable, Sendable { let imports: [RemoteImport]? }

struct SyncFix: Codable, Equatable, Sendable {
    let lat, lon: Double
    let time: Date
    let altitude: Double?
    let accuracy_m: Double?

    init(lat: Double, lon: Double, time: Date, altitude: Double?, accuracy_m: Double? = nil) {
        self.lat = lat
        self.lon = lon
        self.time = time
        self.altitude = altitude
        self.accuracy_m = accuracy_m
    }

    init?(_ point: GPSPoint) {
        guard point.isValid else { return nil }
        lat = point.latitude
        lon = point.longitude
        time = point.recordedAt
        altitude = point.altitude.flatMap { (-12000...100000).contains($0) ? $0 : nil }
        accuracy_m = (0...100000).contains(point.horizontalAccuracy) ? point.horizontalAccuracy : nil
    }
}

// MARK: Local copy

struct SyncTrack: Codable, Equatable, Sendable {
    var client: UUID?
    var first: Date?, last: Date?
    var points: Int
    var loaded: Bool   // points file matches the server version
}

extension SyncState {
    func name(of track: UUID) -> String? { names?[tracks[track]?.client ?? track] }
}

struct SyncPhoto: Codable, Equatable, Sendable {
    var client: UUID?
    var taken: Date?
    var day: String?
    var track: String?
    var name: String?
    var lat: Double?, lon: Double?
    var loaded: Bool
}

struct SyncZone: Codable, Equatable, Sendable {
    var lat, lon: Double
    var radius: Int
}

/// Work waiting for the server. Bulk items (points, photos) wait for Wi-Fi unless the
/// user allowed cellular; everything else goes out on every sync.
enum SyncOutgoing: Codable, Equatable, Sendable {
    case points(client: UUID, start: Int, fixes: [SyncFix])
    case photo(client: UUID, taken: Date, lat: Double?, lon: Double?, name: String? = nil)
    case deleteTrack(UUID)
    case deletePhoto(UUID)
    case zone(lat: Double, lon: Double, radius: Int)
    case deleteZone(UUID)
    case settings([String: JSONValue])

    var bulk: Bool {
        switch self {
        case .points, .photo: return true
        default: return false
        }
    }

    var label: String {
        switch self {
        case .points(_, _, let fixes): return "Strecke (\(fixes.count) Punkte)"
        case .photo(_, _, let lat, _, let name):
            let title = (name?.isEmpty == false) ? name! : "Foto"
            return lat != nil ? "\(title) (mit Ort)" : title
        case .deleteTrack: return "Strecke löschen"
        case .deletePhoto: return "Foto löschen"
        case .zone(_, _, let r): return "Privatzone (\(r) m)"
        case .deleteZone: return "Privatzone löschen"
        case .settings: return "Einstellungen"
        }
    }
}

/// The recording on this phone that is not finished yet. Its track in the Webkonto grows with every point,
/// so it is loaded once at the end and not counted as missing before.
struct RunningRecording: Equatable, Sendable {
    let id: UUID
    var since: Date?

    func covers(_ track: SyncTrack) -> Bool {
        if let client = track.client { return client == id }
        // Live points arrive without the id of the recording.
        guard let since, let last = track.last else { return false }
        return last >= since
    }
}

struct SyncState: Codable, Equatable, Sendable {
    var cursor = ""
    var tracks: [UUID: SyncTrack] = [:]
    var photos: [UUID: SyncPhoto] = [:]
    var zones: [UUID: SyncZone] = [:]
    var settings: [String: JSONValue] = [:]
    var outbox: [SyncOutgoing] = []
    /// Next point index per recording that is still being uploaded.
    var nextSeq: [UUID: Int] = [:]
    // A replay of the same durable live queue after a crash must not enqueue it twice.
    var lastHandoff: UUID?
    var pendingPrivacyChange: Bool {
        outbox.contains { if case .zone = $0 { return true }; return false }
    }
    /// What the Webkonto has and this phone does not. The running recording does not count: it is here already.
    func missing(_ running: RunningRecording?) -> (tracks: Int, photos: Int) {
        (tracks.values.lazy.filter { !$0.loaded && running?.covers($0) != true }.count, photos.values.lazy.filter { !$0.loaded }.count)
    }
    var statusLabel: String {
        if lastError != nil { return "Abgleich prüfen" }
        if !outbox.isEmpty { return "\(outbox.count) noch zu senden" }
        // Usually waiting for Wi-Fi; the recording does not need it.
        let missing = tracks.values.filter { !$0.loaded }.count + photos.values.filter { !$0.loaded }.count
        if missing > 0 { return "\(missing) noch zu laden" }
        return lastSync == nil ? "Noch kein Abgleich" : "Abgeglichen"
    }
    var lastSync: Date?
    var lastError: String?
    /// Names given on this phone; the server has none.
    var names: [UUID: String]?
    /// Names the server does not have yet; empty removes one. nil: all of `names`, from before the server kept them.
    var openNames: [UUID: String]?
    /// State of the account (cursor) for which the statistics of a year were loaded.
    var statsCursor: [Int: String]?
}

enum SyncError: LocalizedError, Equatable {
    case notAllowed, rateLimited(Int?), server(Int), storageFull, conflict

    var errorDescription: String? {
        switch self {
        case .notAllowed: return "Abgleich nicht erlaubt. Erlaube auf der Website beim Gerät „App-Abgleich“."
        case .rateLimited: return "Zu viele Anfragen. Der Abgleich läuft gleich weiter."
        case .server(let code): return "Der Server antwortet mit Fehler \(code). Der Abgleich wird wiederholt."
        case .storageFull: return "Der Speicher im Webkonto ist voll."
        case .conflict: return "GPS-Sequenzkonflikt. Lokaler Auftrag bleibt erhalten; bitte prüfen."
        }
    }
}

/// A recording or import whose points have not reached the Webkonto yet.
struct LocalRecording: Identifiable, Equatable, Sendable {
    let id: UUID
    let points: [TrackPoint]
    /// The server refused these points; they are kept only on this device.
    let rejected: Bool
    var first: Date? { points.first?.time }
    var last: Date? { points.last?.time }
}

/// File-backed local copy: one state file plus one file per track and photo.
final class SyncStore: @unchecked Sendable {
    let root: URL
    private var _state: SyncState
    private let lock = NSLock()

    var state: SyncState {
        lock.lock(); defer { lock.unlock() }
        return _state
    }

    static func current(in support: URL) throws -> SyncStore {
        let marker = support.appendingPathComponent("SyncWorkspace")
        guard FileManager.default.fileExists(atPath: marker.path) else {
            return try SyncStore(root: support.appendingPathComponent("WebkontoSyncV1"))
        }
        let name = try String(contentsOf: marker, encoding: .utf8)
        guard let id = UUID(uuidString: name) else { throw CocoaError(.fileReadCorruptFile) }
        return try SyncStore(root: support.appendingPathComponent(id.uuidString))
    }

    /// Moves an unreadable state file aside and starts with an empty copy in the same folder.
    static func replacingDamaged(in support: URL) throws -> SyncStore {
        let marker = support.appendingPathComponent("SyncWorkspace")
        let name = (try? String(contentsOf: marker, encoding: .utf8)) ?? "WebkontoSyncV1"
        let file = support.appendingPathComponent(name).appendingPathComponent("state.json")
        try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent()
            .appendingPathComponent("state-defekt-\(Int(Date().timeIntervalSince1970)).json"))
        return try current(in: support)
    }

    // Prepare the new directory before committing the pointer. The old copy is
    // retained for recovery, never opened through a different pairing.
    func separateWorkspace() throws -> SyncStore {
        let support = root.deletingLastPathComponent()
        let id = UUID().uuidString
        let fresh = try SyncStore(root: support.appendingPathComponent(id))
        try Data(id.utf8).write(to: support.appendingPathComponent("SyncWorkspace"), options: .atomic)
        return fresh
    }

    init(root: URL) throws {
        self.root = root
        let fm = FileManager.default
        for dir in ["points", "photos", "outgoing", "stats"] {
            try fm.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        #if os(iOS)
        var target = root
        var vals = URLResourceValues()
        vals.isExcludedFromBackup = true
        try? target.setResourceValues(vals)
        #endif
        let file = root.appendingPathComponent("state.json")
        if fm.fileExists(atPath: file.path) {
            let data = try Data(contentsOf: file)
            _state = try JSONDecoder().decode(SyncState.self, from: data)
        } else {
            _state = SyncState()
        }
    }

    func update(_ change: (inout SyncState) -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        var next = _state
        change(&next)
        let data = try JSONEncoder().encode(next)
        try data.write(to: root.appendingPathComponent("state.json"), options: .atomic)
        _state = next
    }

    func pointsFile(_ track: UUID) -> URL { root.appendingPathComponent("points/\(track.uuidString.lowercased()).json") }
    func photoFile(_ photo: UUID) -> URL { root.appendingPathComponent("photos/\(photo.uuidString.lowercased()).jpg") }
    func outgoingFile(_ client: UUID) -> URL { root.appendingPathComponent("outgoing/\(client.uuidString.lowercased()).jpg") }
    func statsFile(_ year: Int) -> URL { root.appendingPathComponent("stats/\(year).json") }

    /// Points of a track, stored as [segment, seq, ms, lat, lon, altitude?].
    /// Checks lowercase filename first and falls back to uppercase for upgrades from older builds.
    func trackPoints(_ track: UUID) -> [TrackPoint] {
        let snapshot = state
        guard !snapshot.pendingPrivacyChange, snapshot.tracks[track]?.loaded == true else { return [] }
        let lower = pointsFile(track)
        let legacy = root.appendingPathComponent("points/\(track.uuidString).json")
        let data = (try? Data(contentsOf: lower)) ?? (try? Data(contentsOf: legacy))
        guard let data else { return [] }
        let points = TrackPoint.parse(data) ?? []
        let current = state
        guard !current.pendingPrivacyChange, current.cursor == snapshot.cursor, current.tracks[track]?.loaded == true else { return [] }
        return points
    }

    func existingPhotoFile(_ photo: UUID) -> URL {
        let lower = photoFile(photo)
        if FileManager.default.fileExists(atPath: lower.path) { return lower }
        let legacy = root.appendingPathComponent("photos/\(photo.uuidString).jpg")
        return FileManager.default.fileExists(atPath: legacy.path) ? legacy : lower
    }

    func existingOutgoingFile(_ client: UUID) -> URL {
        let lower = outgoingFile(client)
        if FileManager.default.fileExists(atPath: lower.path) { return lower }
        let legacy = root.appendingPathComponent("outgoing/\(client.uuidString).jpg")
        return FileManager.default.fileExists(atPath: legacy.path) ? legacy : lower
    }

    // MARK: Things the app records or imports

    /// Adds a recorded point to the upload of `recording`; parts hold at most 2000 points.
    func record(_ point: GPSPoint, recording: UUID) throws {
        try recordBatch([point], recording: recording, handoff: false)
    }

    /// The caller retains the source until this complete transaction succeeds.
    func recordBatch(_ points: [GPSPoint], recording: UUID, handoff: Bool) throws {
        guard let receipt = points.last?.id else { return }
        let input = points.compactMap(SyncFix.init)
        guard input.count == points.count else { throw TrackerError.invalidPoint }
        try update { s in
            if handoff && s.lastHandoff == receipt { return }
            var seq = s.nextSeq[recording, default: 0]
            var offset = 0
            if case .points(let client, let start, var fixes)? = s.outbox.last,
               client == recording, fixes.count < 2000, start + fixes.count == seq {
                offset = min(2000 - fixes.count, input.count)
                fixes.append(contentsOf: input.prefix(offset))
                s.outbox[s.outbox.count - 1] = .points(client: client, start: start, fixes: fixes)
                seq += offset
            }
            while offset < input.count {
                let end = min(input.count, offset + 2000)
                s.outbox.append(.points(client: recording, start: seq, fixes: Array(input[offset..<end])))
                seq += end - offset
                offset = end
            }
            s.nextSeq[recording] = seq
            if handoff { s.lastHandoff = receipt }
        }
    }

    /// The next point does not follow the last one: after a pause neither app nor server draws a line.
    func breakSequence(of recording: UUID) throws {
        guard let next = state.nextSeq[recording], next > 0 else { return }
        try update { $0.nextSeq[recording] = next + 1 }
    }

    /// Everything of one file in a single write; the state file covers the whole account.
    /// A track with the same first and last time as a known one is the same file again and left out.
    func importTracks(_ tracks: [(name: String?, fixes: [SyncFix])]) throws -> (points: Int, repeated: Int) {
        var total = 0, repeated = 0
        try update { s in
            var names = s.names ?? [:]
            var waiting: [UUID: (Date, Date)] = [:]
            for case .points(let client, _, let fixes) in s.outbox {
                guard let first = fixes.first?.time, let last = fixes.last?.time else { continue }
                let old = waiting[client] ?? (first, last)
                waiting[client] = (min(old.0, first), max(old.1, last))
            }
            var known = Array(waiting.values) + s.tracks.values.compactMap { track in track.first.flatMap { first in track.last.map { (first, $0) } } }
            for track in tracks {
                guard let first = track.fixes.first?.time, let last = track.fixes.last?.time else { continue }
                if known.contains(where: { abs($0.0.timeIntervalSince(first)) < 1 && abs($0.1.timeIntervalSince(last)) < 1 }) { repeated += 1; continue }
                known.append((first, last))
                let id = UUID()
                for start in stride(from: 0, to: track.fixes.count, by: 2000) {
                    let part = Array(track.fixes[start..<min(start + 2000, track.fixes.count)])
                    s.outbox.append(.points(client: id, start: start, fixes: part))
                }
                s.nextSeq[id] = track.fixes.count
                let name = Self.cleanName(track.name ?? "")
                if !name.isEmpty { names[id] = name }
                total += track.fixes.count
            }
            let unsent = s.openNames ?? s.names ?? [:]
            s.openNames = unsent.merging(names.filter { s.names?[$0.key] == nil }) { old, _ in old }
            s.names = names.isEmpty ? nil : names
        }
        return (total, repeated)
    }

    /// Only a recording of which the server has nothing yet can still be changed.
    func canTrim(_ recording: UUID) -> Bool {
        let s = state
        guard !s.tracks.values.contains(where: { $0.client == recording }) else { return false }
        return s.outbox.contains { if case .points(recording, 0, _) = $0 { return true }; return false }
    }

    /// Keeps the points from `first` to `last`, gaps in the numbers included. false: nothing was changed.
    func trim(_ recording: UUID, from first: Date, to last: Date) throws -> Bool {
        guard canTrim(recording) else { return false }
        var done = false
        try update { s in
            var kept: [(seq: Int, fix: SyncFix)] = []
            for case .points(recording, let start, let fixes) in s.outbox {
                kept += fixes.enumerated().compactMap { $0.element.time >= first && $0.element.time <= last ? (start + $0.offset, $0.element) : nil }
            }
            kept.sort { $0.seq < $1.seq }
            guard kept.count > 1, let base = kept.first?.seq, let at = s.outbox.firstIndex(where: { if case .points(recording, _, _) = $0 { return true }; return false })
            else { return }
            var parts: [(start: Int, fixes: [SyncFix])] = []
            for item in kept {
                if let part = parts.last, part.start + part.fixes.count == item.seq - base, part.fixes.count < 2000 { parts[parts.count - 1].fixes.append(item.fix) }
                else { parts.append((item.seq - base, [item.fix])) }
            }
            s.outbox.removeAll { if case .points(recording, _, _) = $0 { return true }; return false }
            s.outbox.insert(contentsOf: parts.map { .points(client: recording, start: $0.start, fixes: $0.fixes) }, at: min(at, s.outbox.count))
            s.nextSeq[recording] = kept.last!.seq - base + 1
            done = true
        }
        return done
    }

    /// Takes back a recording of which nothing was uploaded. false: the server already has a part.
    func withdraw(_ recording: UUID) throws -> Bool {
        let parts = state.outbox.compactMap { item -> Int? in
            if case .points(let client, let start, _) = item, client == recording { return start }
            return nil
        }
        guard !state.tracks.values.contains(where: { $0.client == recording }) else { return false }
        if (state.nextSeq[recording] ?? 0) > 0, !parts.contains(0) { return false }
        try update { s in
            s.outbox.removeAll { if case .points(let client, _, _) = $0 { return client == recording }; return false }
            s.nextSeq[recording] = nil
        }
        return true
    }

    func addPhoto(_ jpeg: Data, taken: Date, lat: Double?, lon: Double?, name: String? = nil) throws -> UUID {
        let client = UUID()
        try jpeg.write(to: outgoingFile(client), options: .atomic)
        try update { $0.outbox.append(.photo(client: client, taken: taken, lat: lat, lon: lon, name: name)) }
        return client
    }

    func enqueue(_ item: SyncOutgoing) throws {
        try update { s in
            switch item {
            case .deleteTrack(let id): s.tracks[id] = nil
            case .deletePhoto(let id): s.photos[id] = nil
            case .deleteZone(let id): s.zones[id] = nil
            case .settings(let patch):
                for (k, v) in patch {
                    if v == .null { s.settings.removeValue(forKey: k) } else { s.settings[k] = v }
                }
            default: break
            }
            s.outbox.append(item)
        }
        if case .deleteTrack(let id) = item { try? FileManager.default.removeItem(at: pointsFile(id)); dropDigests(of: id) }
        if case .deletePhoto(let id) = item { try? FileManager.default.removeItem(at: photoFile(id)) }
    }

    /// Safely removes a specific outbox item (by equality) under the store lock; avoids index races during sync.
    @discardableResult
    func removeOutboxItem(_ target: SyncOutgoing) throws -> Bool {
        var removedPhotoClient: UUID?
        var removed = false
        try update { s in
            if let idx = s.outbox.firstIndex(of: target) {
                let item = s.outbox.remove(at: idx)
                removed = true
                if case .photo(let client, _, _, _, _) = item { removedPhotoClient = client }
            }
        }
        if let client = removedPhotoClient {
            try? FileManager.default.removeItem(at: existingOutgoingFile(client))
        }
        return removed
    }

    /// `recording` is the client id, so the name stays after the upload.
    /// The server takes at most 80 characters (code points) and no control characters.
    private static func cleanName(_ name: String) -> String {
        let plain = name.components(separatedBy: .controlCharacters).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        var short = String.UnicodeScalarView()
        short.append(contentsOf: plain.unicodeScalars.prefix(80))
        return String(short)
    }

    /// `recording` is the recording of this or another device, for other tracks the ID of the track itself.
    func rename(_ recording: UUID, to name: String) throws {
        let clean = Self.cleanName(name)
        try update { s in
            var names = s.names ?? [:]
            names[recording] = clean.isEmpty ? nil : clean
            s.openNames = (s.openNames ?? s.names ?? [:]).merging([recording: clean]) { $1 }
            s.names = names.isEmpty ? nil : names
        }
    }

    /// Names of tracks that the server already knows.
    func namesToSend() -> [UUID: String] {
        let s = state
        let known = Set(s.tracks.map { $0.value.client ?? $0.key })
        return Dictionary(uniqueKeysWithValues: (s.openNames ?? s.names ?? [:]).filter { known.contains($0.key) }.prefix(50).map { ($0.key, $0.value) })
    }

    func namesSent(_ sent: [UUID: String], confirmed: [UUID]) throws {
        guard !confirmed.isEmpty else { return }
        try update { s in
            var open = s.openNames ?? s.names ?? [:]
            // Renamed again in the meantime: that name still has to be sent.
            for id in confirmed where open[id] == sent[id] { open[id] = nil }
            s.openNames = open
        }
    }

    private struct RejectedPart: Codable { let client: UUID; let start: Int; let fixes: [SyncFix] }
    private var rejectedFolder: URL { root.appendingPathComponent("rejected") }

    /// Recorded points are never thrown away, even if the server refuses them.
    func keepRejected(client: UUID, start: Int, fixes: [SyncFix]) throws {
        try FileManager.default.createDirectory(at: rejectedFolder, withIntermediateDirectories: true)
        try JSONEncoder().encode(RejectedPart(client: client, start: start, fixes: fixes))
            .write(to: rejectedFolder.appendingPathComponent("\(client.uuidString.lowercased())-\(start).json"), options: .atomic)
    }

    private func rejectedFiles() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: rejectedFolder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
    }

    func localRecordings() -> [LocalRecording] {
        func collect(_ parts: [RejectedPart], rejected: Bool) -> [LocalRecording] {
            Dictionary(grouping: parts, by: \.client).map { client, parts in
                let points = parts.sorted { $0.start < $1.start }.flatMap { part in
                    part.fixes.enumerated().map { offset, fix in
                        TrackPoint(segment: 0, seq: part.start + offset, time: fix.time,
                                   lat: fix.lat, lon: fix.lon, altitude: fix.altitude)
                    }
                }
                return LocalRecording(id: client, points: points, rejected: rejected)
            }
        }
        let waiting = state.outbox.compactMap { item -> RejectedPart? in
            guard case .points(let client, let start, let fixes) = item else { return nil }
            return RejectedPart(client: client, start: start, fixes: fixes)
        }
        let refused = rejectedFiles().compactMap {
            try? JSONDecoder().decode(RejectedPart.self, from: Data(contentsOf: $0))
        }
        return (collect(waiting, rejected: false) + collect(refused, rejected: true))
            .sorted { ($0.last ?? .distantPast) > ($1.last ?? .distantPast) }
    }

    func discard(_ recording: LocalRecording) throws {
        guard !recording.rejected else {
            let prefix = recording.id.uuidString.lowercased()
            for file in rejectedFiles() where file.lastPathComponent.hasPrefix(prefix) {
                try FileManager.default.removeItem(at: file)
            }
            return
        }
        try update { s in
            s.outbox.removeAll { if case .points(let client, _, _) = $0 { return client == recording.id }; return false }
        }
    }

    /// Forces a clean reload from the server (source of truth) while preserving pending outbox work.
    func resetForFullSync() throws {
        try update { s in
            s.cursor = ""
            s.tracks = [:]
            s.photos = [:]
            s.zones = [:]
            s.settings = [:]
            s.lastSync = nil
            s.lastError = nil
        }
    }

    // MARK: Applying the server feed (server wins)

    func apply(_ page: SyncPage, activeRecording: UUID? = nil) throws {
        guard !page.more || page.cursor != state.cursor else { throw URLError(.cannotParseResponse) }
        var removed: [URL] = []
        try update { s in
            for c in page.changes {
                switch (c.kind, c.deleted) {
                case (.track, true):
                    let key = s.tracks[c.id]?.client ?? c.id
                    s.names?[key] = nil
                    s.openNames?[key] = nil
                    s.tracks[c.id] = nil
                    removed.append(pointsFile(c.id))
                case (.track, false):
                    let key = c.client ?? c.id
                    if (s.openNames ?? s.names ?? [:])[key] == nil {
                        var names = s.names ?? [:]
                        names[key] = c.name
                        s.names = names.isEmpty ? nil : names
                    }
                    s.tracks[c.id] = SyncTrack(client: c.client, first: c.first.map { Date(timeIntervalSince1970: $0 / 1000) },
                                               last: c.last.map { Date(timeIntervalSince1970: $0 / 1000) },
                                               points: c.points ?? 0, loaded: false)
                    // Never clear nextSeq for a recording that is still actively capturing points!
                    if let client = c.client, client != activeRecording, !s.outbox.contains(where: {
                        if case .points(let other, _, _) = $0 { return other == client } else { return false }
                    }) { s.nextSeq[client] = nil }
                case (.photo, true):
                    s.photos[c.id] = nil
                    removed.append(photoFile(c.id))
                case (.photo, false):
                    let known = s.photos[c.id]?.loaded ?? false
                    s.photos[c.id] = SyncPhoto(client: c.client, taken: c.taken.flatMap(SyncAPI.date),
                                               day: c.day, track: c.track, name: c.name,
                                               lat: c.lat, lon: c.lon, loaded: known)
                case (.zone, true):
                    s.zones[c.id] = nil
                case (.zone, false):
                    if let lat = c.lat, let lon = c.lon, let radius = c.radius {
                        s.zones[c.id] = SyncZone(lat: lat, lon: lon, radius: radius)
                    }
                case (.settings, true):
                    s.settings = [:]
                case (.settings, false):
                    s.settings = c.data ?? [:]
                }
            }
            s.cursor = page.cursor
        }
        for url in removed { try? FileManager.default.removeItem(at: url) }
        for change in page.changes where change.kind == .track { dropDigests(of: change.id) }
    }
}

// MARK: Requests

struct SyncAPI: Sendable {
    static let origin = "https://lh2gpx.devroeber.de"
    let token: String

    init?(key: Data) {
        guard let token = String(data: key, encoding: .ascii),
              token.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil else { return nil }
        self.token = token
    }

    private static let dateLock = NSLock()
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func date(_ text: String) -> Date? {
        dateLock.lock()
        defer { dateLock.unlock() }
        if let d = isoFrac.date(from: text) { return d }
        if let d = isoPlain.date(from: text) { return d }
        let normalized = text.replacingOccurrences(of: " ", with: "T")
        if let d = isoPlain.date(from: normalized) { return d }
        return isoPlain.date(from: normalized + "Z")
    }

    func request(_ method: String, _ path: String, query: [URLQueryItem] = [], json: Encodable? = nil,
                 body: Data? = nil, timeout: TimeInterval = 45) throws -> URLRequest {
        var parts = URLComponents(string: Self.origin + "/api/v1/sync/" + path)!
        if !query.isEmpty { parts.queryItems = query }
        var req = URLRequest(url: parts.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue(Self.origin, forHTTPHeaderField: "Origin")
        req.setValue("1", forHTTPHeaderField: "X-Web1")
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let json {
            req.httpBody = try TrackerPolicy.preciseEncoder().encode(json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let body {
            req.httpBody = body
            req.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        }
        return req
    }

    func changes(after cursor: String) throws -> URLRequest {
        try request("GET", "changes", query: [URLQueryItem(name: "after", value: cursor), URLQueryItem(name: "limit", value: "500")])
    }

    func outgoing(_ item: SyncOutgoing, photo: Data?) throws -> URLRequest {
        struct Part: Encodable { let start: Int; let points: [SyncFix] }
        struct Circle: Encodable { let lat, lon: Double; let radius: Int }
        switch item {
        case .points(let client, let start, let fixes):
            return try request("PUT", "tracks/\(client.uuidString.lowercased())", query: [URLQueryItem(name: "strict", value: "true")], json: Part(start: start, points: fixes))
        case .photo(let client, let taken, let lat, let lon, let name):
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            var q = [URLQueryItem(name: "taken", value: iso.string(from: taken))]
            if let lat, let lon {
                q += [URLQueryItem(name: "lat", value: String(lat)), URLQueryItem(name: "lon", value: String(lon))]
            }
            if let name, !name.isEmpty {
                q.append(URLQueryItem(name: "name", value: String(name.prefix(200))))
            }
            return try request("POST", "photos/\(client.uuidString.lowercased())", query: q, body: photo ?? Data())
        case .deleteTrack(let id): return try request("DELETE", "tracks/\(id.uuidString.lowercased())")
        case .deletePhoto(let id): return try request("DELETE", "photos/\(id.uuidString.lowercased())")
        case .zone(let lat, let lon, let radius): return try request("POST", "zones", json: Circle(lat: lat, lon: lon, radius: radius))
        case .deleteZone(let id): return try request("DELETE", "zones/\(id.uuidString.lowercased())")
        case .settings(let data): return try request("PUT", "settings", json: data)
        }
    }
}

protocol SyncTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

extension URLSession: SyncTransport {
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 429 {
            let delay = http.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
            throw SyncError.rateLimited(delay.map { max(1, min(86400, $0)) })
        }
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

struct SyncSummary: Equatable, Sendable {
    var pulled = 0, pushed = 0, waitingForWiFi = 0, rejected = 0
    /// Kept in the outbox because the server did not take them this time.
    var held = 0
    /// Downloads paused by the server's rate limit; the next run continues where this one stopped.
    var throttled = false
    var retryAfterSeconds: Int?
    var rejectedReason: String?
}

/// Ordered phases of one server sync run, exposed for animated progress UIs.
enum SyncPhase: String, CaseIterable, Equatable, Sendable {
    case pullFeed
    case pushOutbox
    case downloadTracks
    case downloadPhotos
    case loadStats

    var index: Int {
        switch self {
        case .pullFeed: return 0
        case .pushOutbox: return 1
        case .downloadTracks: return 2
        case .downloadPhotos: return 3
        case .loadStats: return 4
        }
    }

    var shortTitle: String {
        switch self {
        case .pullFeed: return "Abgleich"
        case .downloadTracks: return "Strecken"
        case .downloadPhotos: return "Fotos"
        case .pushOutbox: return "Senden"
        case .loadStats: return "Statistik"
        }
    }

    var headline: String {
        switch self {
        case .pullFeed: return "Änderungen vom Server prüfen"
        case .downloadTracks: return "Strecken vom Server laden"
        case .downloadPhotos: return "Fotos vom Server laden"
        case .pushOutbox: return "Lokale Daten an Server senden"
        case .loadStats: return "Statistiken aktualisieren"
        }
    }
}

/// Live snapshot of the current sync phase and progress metrics.
struct SyncProgress: Equatable, Sendable {
    let phase: SyncPhase
    /// Overall fraction in 0...1, or nil when indeterminate.
    let overallFraction: Double?
    /// Phase-local fraction in 0...1, or nil when indeterminate.
    let phaseFraction: Double?
    let detail: String
    let completedUnits: Int
    let totalUnits: Int
    let unitLabel: String
    let bytesTransferred: Int64
    let pointsLoaded: Int
    let remainingUnits: Int
    let pausedSeconds: Int?
}

/// One sync run: pull every page, load missing points/photos, push the outbox, refresh stats.
struct SyncEngine: Sendable {
    let api: SyncAPI
    let store: SyncStore
    let transport: SyncTransport

    private func emit(
        _ onProgress: (@Sendable (SyncProgress) -> Void)?,
        phase: SyncPhase,
        phaseFraction: Double?,
        detail: String,
        completed: Int = 0,
        total: Int = 0,
        unit: String = "",
        bytes: Int64 = 0,
        points: Int = 0,
        pausedSeconds: Int? = nil
    ) {
        guard let onProgress else { return }
        let base = Double(phase.index) / Double(SyncPhase.allCases.count)
        let span = 1.0 / Double(SyncPhase.allCases.count)
        let overall = phaseFraction.map { min(1.0, max(0.0, base + $0 * span)) }
        onProgress(SyncProgress(
            phase: phase,
            overallFraction: overall,
            phaseFraction: phaseFraction,
            detail: detail,
            completedUnits: completed,
            totalUnits: total,
            unitLabel: unit,
            bytesTransferred: bytes,
            pointsLoaded: points,
            remainingUnits: max(0, total - completed),
            pausedSeconds: pausedSeconds
        ))
    }

    /// First sync: every track's points in one request (NDJSON, one track per line).
    private func loadAllPoints(bytes: inout Int64, onProgress: (@Sendable (SyncProgress) -> Void)?) async throws {
        struct Line: Decodable { let track: UUID; let points: [[Double?]] }
        let all = "00000000-0000-0000-0000-000000000000"
        let pendingMap = store.state.tracks.filter { !$0.value.loaded }
        let pendingCount = pendingMap.count
        emit(onProgress, phase: .downloadTracks, phaseFraction: 0.1,
             detail: "Lade \(pendingCount) Strecken gebündelt vom Server …",
             completed: 0, total: pendingCount, unit: "Strecken", bytes: bytes)
        let data: Data
        do { data = try await call(try api.request("GET", "tracks/\(all)/points", timeout: 120)) }
        catch SyncError.server { return }   // older server: load track by track
        catch is URLError { return }        // timeout/transient drop: fall back to track-by-track
        bytes += Int64(data.count)
        guard data.first != UInt8(ascii: "[") else { return }   // older server
        let pending = Set(pendingMap.keys)
        var delivered = Set<UUID>()
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        for part in data.split(separator: UInt8(ascii: "\n")) where !part.isEmpty {
            guard let line = try? decoder.decode(Line.self, from: Data(part)) else { continue }
            guard pending.contains(line.track) else { continue }
            try encoder.encode(line.points).write(to: store.pointsFile(line.track), options: .atomic)
            delivered.insert(line.track)
        }
        // Only mark missing tracks empty when server confirmed 0 points; non-empty missing tracks fall back to per-track fetch.
        var emptyConfirmed = Set<UUID>()
        for id in pending.subtracting(delivered) where (pendingMap[id]?.points ?? 0) == 0 {
            try Data("[]".utf8).write(to: store.pointsFile(id), options: .atomic)
            emptyConfirmed.insert(id)
        }
        let finished = delivered.union(emptyConfirmed)
        if !finished.isEmpty {
            try store.update { s in for id in finished { s.tracks[id]?.loaded = true } }
        }
        emit(onProgress, phase: .downloadTracks, phaseFraction: Double(finished.count) / Double(max(1, pendingCount)),
             detail: "\(finished.count) von \(pendingCount) Strecken gebündelt geladen.",
             completed: finished.count, total: pendingCount, unit: "Strecken", bytes: bytes)
    }

    private enum TrackDownload {
        case done(UUID, Int), paged(UUID), limited(Int?), failed(Error)
    }

    /// Loads small tracks four at a time.
    private func loadTrackGroup(_ ids: [UUID]) async -> [TrackDownload] {
        @Sendable func load(_ id: UUID) async -> TrackDownload {
            do {
                let data = try await call(try api.request("GET", "tracks/\(id.uuidString.lowercased())/points"))
                try data.write(to: store.pointsFile(id), options: .atomic)
                return .done(id, data.count)
            } catch SyncError.storageFull { return .paged(id)   // 413: only page by page
            } catch SyncError.rateLimited(let retry) { return .limited(retry)
            } catch { return .failed(error) }
        }
        return await withTaskGroup(of: TrackDownload.self) { group in
            var waiting = ids.makeIterator()
            for _ in 0..<4 { if let id = waiting.next() { group.addTask { await load(id) } } }
            var results: [TrackDownload] = []
            var open = true
            for await result in group {
                results.append(result)
                switch result {
                case .limited, .failed: open = false
                default: break
                }
                if open, let id = waiting.next() { group.addTask { await load(id) } }
            }
            return results
        }
    }

    /// Loads one large track's points page by page.
    private func loadTrackPoints(
        _ id: UUID,
        trackIndex: Int,
        trackTotal: Int,
        bytes: inout Int64,
        onProgress: (@Sendable (SyncProgress) -> Void)?
    ) async throws {
        let path = "tracks/\(id.uuidString.lowercased())/points"
        let pageSize = 50_000
        // Keep only one decoded page in memory. Publish only after the final page.
        let target = store.pointsFile(id)
        let temporary = target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".part")
        try Data("[".utf8).write(to: temporary, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let output = try FileHandle(forWritingTo: temporary)
        defer { try? output.close() }
        try output.seekToEnd()
        var received = 0
        var afterSeg: Int?
        var afterSeq: Int?
        var page = 1
        while true {
            var q = [URLQueryItem(name: "limit", value: String(pageSize))]
            if let s = afterSeg, let n = afterSeq {
                q.append(URLQueryItem(name: "after_segment", value: String(s)))
                q.append(URLQueryItem(name: "after_seq", value: String(n)))
            }
            emit(onProgress, phase: .downloadTracks,
                 phaseFraction: Double(trackIndex) / Double(max(1, trackTotal)),
                 detail: "Strecke \(trackIndex + 1)/\(trackTotal) · Block \(page) (\(received) Punkte geladen) …",
                 completed: trackIndex, total: trackTotal, unit: "Strecken", bytes: bytes)
            let data = try await call(try api.request("GET", path, query: q))
            bytes += Int64(data.count)
            let rows = try decode([[Double?]].self, data)
            if !rows.isEmpty {
                if received > 0 { try output.write(contentsOf: Data(",".utf8)) }
                let encoded = try JSONEncoder().encode(rows)
                try output.write(contentsOf: encoded.dropFirst().dropLast())
                received += rows.count
            }
            if rows.count < pageSize { break }
            guard let last = rows.last, last.count >= 2, let seg = last[0], let seq = last[1],
                  let segment = Int(exactly: seg), let number = Int(exactly: seq),
                  (segment, number) > (afterSeg ?? -1, afterSeq ?? -1) else {
                throw TrackerError.invalidResponse
            }
            afterSeg = segment
            afterSeq = number
            page += 1
        }
        try output.write(contentsOf: Data("]".utf8))
        try output.synchronize()
        try output.close()
        guard rename(temporary.path, target.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        try store.update { $0.tracks[id]?.loaded = true }
    }

    private func loadMissingMedia(
        activeRecording: UUID?,
        activeSince: Date?,
        bytes: inout Int64,
        onProgress: (@Sendable (SyncProgress) -> Void)?
    ) async throws {
        let running = activeRecording.map { RunningRecording(id: $0, since: activeSince) }
        let missingTracks = store.state.tracks.filter { !$0.value.loaded && running?.covers($0.value) != true }
        // Reserve the all-account endpoint for small, completely empty caches.
        if missingTracks.count > 1, missingTracks.count == store.state.tracks.count,
           missingTracks.values.reduce(0, { $0 + $1.points }) <= 100_000 {
            try await loadAllPoints(bytes: &bytes, onProgress: onProgress)
        }
        // The running recording is loaded once it is complete, not again at every sync.
        var open = store.state.tracks.filter { !$0.value.loaded && running?.covers($0.value) != true }
            .sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
            .map { (id: $0.key, points: $0.value.points) }
        if !open.isEmpty {
            let total = open.count
            var loadedPoints = 0
            var autoRetries = 0
            while !open.isEmpty {
                let done = total - open.count
                emit(onProgress, phase: .downloadTracks, phaseFraction: Double(done) / Double(total),
                     detail: "Lade Strecke \(done + 1) von \(total) …",
                     completed: done, total: total, unit: "Strecken", bytes: bytes, points: loadedPoints)
                var limited = false
                var retryAfter: Int?
                do {
                    let paged: [UUID]
                    if open[0].points > 50_000 {
                        paged = [open[0].id]
                    } else {
                        let ids = open.prefix(24).filter { $0.points <= 50_000 }.map(\.id)
                        let results = await loadTrackGroup(ids)
                        var finished = Set<UUID>()
                        var large: [UUID] = []
                        var failure: Error?
                        for result in results {
                            switch result {
                            case .done(let id, let count): finished.insert(id); bytes += Int64(count)
                            case .paged(let id): large.append(id)
                            case .limited(let retry): limited = true; retryAfter = retry ?? retryAfter
                            case .failed(let error): failure = error
                            }
                        }
                        // One write per group: the state file covers the whole account.
                        if !finished.isEmpty {
                            try store.update { s in for id in finished { s.tracks[id]?.loaded = true } }
                            loadedPoints += open.filter { finished.contains($0.id) }.reduce(0) { $0 + $1.points }
                            open.removeAll { finished.contains($0.id) }
                        }
                        if let failure { throw failure }
                        paged = large
                    }
                    for id in paged where !limited {
                        try await loadTrackPoints(id, trackIndex: total - open.count, trackTotal: total,
                                                  bytes: &bytes, onProgress: onProgress)
                        loadedPoints += open.first { $0.id == id }?.points ?? 0
                        open.removeAll { $0.id == id }
                    }
                } catch SyncError.rateLimited(let retry) {
                    limited = true
                    retryAfter = retry
                }
                guard limited else { continue }
                guard let wait = retryAfter, wait > 0, wait <= 90, autoRetries < 3 else {
                    throw SyncError.rateLimited(retryAfter)
                }
                autoRetries += 1
                let ready = total - open.count
                for rem in stride(from: wait, through: 1, by: -1) {
                    emit(onProgress, phase: .downloadTracks, phaseFraction: Double(ready) / Double(total),
                         detail: "Server-Limit · automatische Fortsetzung in \(rem) s (noch \(open.count) Strecken offen)",
                         completed: ready, total: total, unit: "Strecken",
                         bytes: bytes, points: loadedPoints, pausedSeconds: rem)
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
            emit(onProgress, phase: .downloadTracks, phaseFraction: 1.0,
                 detail: "\(total) Strecken (\(loadedPoints.formatted()) Punkte) geladen.",
                 completed: total, total: total, unit: "Strecken", bytes: bytes, points: loadedPoints)
        }
        let missingPhotos = Array(store.state.photos.filter { !$0.value.loaded })
        if !missingPhotos.isEmpty {
            // Bound concurrent JPEG buffers and persist a checkpoint after each group.
            for offset in stride(from: 0, to: missingPhotos.count, by: 3) {
                let batch = missingPhotos[offset..<min(offset + 3, missingPhotos.count)]
                emit(onProgress, phase: .downloadPhotos,
                     phaseFraction: Double(offset) / Double(missingPhotos.count),
                     detail: "Lade Fotos …", completed: offset, total: missingPhotos.count,
                     unit: "Fotos", bytes: bytes)
                let downloads = try await withThrowingTaskGroup(of: (UUID, Int, URL?).self) { group in
                    for (id, photo) in batch {
                        group.addTask {
                            let outgoing = photo.client.map { store.existingOutgoingFile($0) }
                            if let url = outgoing, let local = try? Data(contentsOf: url) {
                                try local.write(to: store.photoFile(id), options: .atomic)
                                return (id, 0, url)
                            }
                            let data = try await call(try api.request("GET", "photos/\(id.uuidString.lowercased())"))
                            try data.write(to: store.photoFile(id), options: .atomic)
                            return (id, data.count, nil)
                        }
                    }
                    var result: [(UUID, Int, URL?)] = []
                    for try await download in group { result.append(download) }
                    return result
                }
                try store.update { state in
                    for (id, _, _) in downloads { state.photos[id]?.loaded = true }
                }
                for (_, count, file) in downloads {
                    bytes += Int64(count)
                    if let file { try? FileManager.default.removeItem(at: file) }
                }
            }
            emit(onProgress, phase: .downloadPhotos, phaseFraction: 1.0,
                 detail: "\(missingPhotos.count) Fotos lokal bereit.",
                 completed: missingPhotos.count, total: missingPhotos.count, unit: "Fotos", bytes: bytes)
        }
    }

    /// Sends new and changed notices and returns the whole list. nil: this server does not have them yet.
    /// Names of tracks travel in the same call.
    func exchangeNotices(_ notices: [SyncNotice], timeZone: String) async throws -> [SyncNotice]? {
        struct Name: Encodable { let track: String, name: String }
        struct Body: Encodable { let notices: [SyncNotice]; var names: [Name]? }
        struct Answer: Decodable { let renamed: [String]? }
        func send(_ body: Body) async throws -> Data {
            try await call(try api.request("POST", "changes", query: [URLQueryItem(name: "tz", value: timeZone)], json: body))
        }
        let names = store.namesToSend()
        do {
            guard !names.isEmpty else { return try SyncNotice.list(try await send(Body(notices: notices))) }
            let data: Data
            do {
                data = try await send(Body(notices: notices, names: names.map { Name(track: $0.key.uuidString.lowercased(), name: $0.value) }))
            } catch SyncError.server(let code) where code == 400 || code == 422 {
                // A refused name must not hold up the notices.
                return try SyncNotice.list(try await send(Body(notices: notices)))
            }
            try store.namesSent(names, confirmed: (try JSONDecoder().decode(Answer.self, from: data).renamed ?? []).compactMap(UUID.init))
            return try SyncNotice.list(data)
        } catch SyncError.server(let code) where code == 404 || code == 405 { return nil }
    }

    func fetchStats(year: Int, timeZone: String) async throws -> Data {
        let path = "stats/" + String(format: "%04d", year)
        let data = try await call(try api.request("GET", path, query: [URLQueryItem(name: "tz", value: timeZone)]))
        try data.write(to: store.statsFile(year), options: .atomic)
        try? store.update { $0.statsCursor = ($0.statsCursor ?? [:]).merging([year: $0.cursor]) { $1 } }
        return data
    }

    func run(
        allowBulk: Bool,
        year: Int,
        timeZone: String,
        activeRecording: UUID? = nil,
        activeSince: Date? = nil,
        onProgress: (@Sendable (SyncProgress) -> Void)? = nil
    ) async throws -> SyncSummary {
        var summary = SyncSummary()
        var bytes: Int64 = 0
        do {
            // 1. Pull (server wins). The cursor is saved with each page.
            var feedPage = 0
            emit(onProgress, phase: .pullFeed, phaseFraction: nil,
                 detail: "Frage neue Änderungen vom Server ab …", bytes: bytes)
            while true {
                feedPage += 1
                let raw = try await call(api.changes(after: store.state.cursor))
                bytes += Int64(raw.count)
                let page = try decode(SyncPage.self, raw)
                try store.apply(page, activeRecording: activeRecording)
                summary.pulled += page.changes.count
                emit(onProgress, phase: .pullFeed, phaseFraction: page.more ? nil : 1.0,
                     detail: page.more
                        ? "Seite \(feedPage) · \(summary.pulled) Änderungen erkannt …"
                        : (summary.pulled > 0 ? "\(summary.pulled) Änderungen vom Server übernommen." : "Server-Stand ist aktuell."),
                     completed: summary.pulled, total: summary.pulled, unit: "Änderungen", bytes: bytes)
                if !page.more { break }
            }
            // 2. Push, oldest first, before any long download: own recordings are the only copy.
            // Bulk items wait for Wi-Fi unless allowed. One refused item never blocks the others.
            let initialOutbox = store.state.outbox.count
            var processedOutbox = 0
            var index = 0
            var accountFull = false
            while index < store.state.outbox.count {
                let item = store.state.outbox[index]
                if item.bulk && !allowBulk {
                    summary.waitingForWiFi += 1
                    index += 1
                    continue
                }
                if item.bulk && accountFull {
                    index += 1
                    continue
                }
                func hold(_ reason: String) {
                    summary.held += 1
                    summary.rejectedReason = reason
                    index += 1
                }
                emit(onProgress, phase: .pushOutbox,
                     phaseFraction: Double(processedOutbox) / Double(max(1, initialOutbox)),
                     detail: "Übertrage \(item.label) (\(processedOutbox + 1) von \(initialOutbox)) …",
                     completed: processedOutbox, total: initialOutbox, unit: "Pakete", bytes: bytes)
                var photoData: Data?
                var photoClient: UUID?
                if case .photo(let client, _, _, _, _) = item {
                    photoClient = client
                    photoData = try? Data(contentsOf: store.existingOutgoingFile(client))
                }
                let req = try api.outgoing(item, photo: photoData)
                let reqBytes = Int64(req.httpBody?.count ?? 0)
                // Helper: safely consume only the exact points uploaded, preserving any fixes appended in-place during await call(req).
                func consumeUploaded() throws {
                    try store.update { s in
                        if case .points(let sentClient, let sentStart, let sentFixes) = item,
                           let found = s.outbox.firstIndex(where: {
                               if case .points(let c, let st, let f) = $0 {
                                   return c == sentClient && st == sentStart && f.count >= sentFixes.count
                               }
                               return false
                           }),
                           case .points(let curClient, let curStart, let curFixes) = s.outbox[found] {
                            if curFixes.count > sentFixes.count {
                                let remainder = Array(curFixes.dropFirst(sentFixes.count))
                                s.outbox[found] = .points(client: curClient, start: curStart + sentFixes.count, fixes: remainder)
                            } else {
                                s.outbox.remove(at: found)
                            }
                        } else if let found = s.outbox.firstIndex(of: item) {
                            s.outbox.remove(at: found)
                        }
                    }
                }
                do {
                    _ = try await call(req)
                    bytes += reqBytes
                    try consumeUploaded()
                    summary.pushed += 1
                } catch SyncError.storageFull where item.bulk {
                    accountFull = true
                    hold(SyncError.storageFull.localizedDescription)
                } catch SyncError.conflict {
                    if case .zone = item {
                        // 50 zones at most. Keeping it queued would hide every track in the app.
                        try consumeUploaded()
                        summary.rejected += 1
                        summary.rejectedReason = "Privatzone abgelehnt: Mehr als 50 Zonen sind nicht möglich."
                    } else if case .points = item {
                        hold(SyncError.conflict.localizedDescription)
                    } else {
                        hold("\(item.label): Der Server ist gerade damit beschäftigt. Neuer Versuch beim nächsten Abgleich.")
                    }
                } catch SyncError.server(let code) where (400..<500).contains(code) && code != 408 {
                    if case .points(let client, let start, let fixes) = item {
                        // Only 422 is about the points themselves. Anything else can be a server fault.
                        guard code == 422 else {
                            hold("\(item.label) nicht angenommen (HTTP \(code)). Die Punkte bleiben in der App.")
                            processedOutbox += 1
                            continue
                        }
                        try store.keepRejected(client: client, start: start, fixes: fixes)
                    }
                    // Already gone on DELETE (404) is harmless; otherwise record the rejection clearly.
                    let isHarmlessDelete: Bool
                    switch item {
                    case .deleteTrack, .deletePhoto, .deleteZone: isHarmlessDelete = (code == 404)
                    default: isHarmlessDelete = false
                    }
                    try consumeUploaded()
                    if let photoClient { try? FileManager.default.removeItem(at: store.existingOutgoingFile(photoClient)) }
                    if isHarmlessDelete {
                        summary.pushed += 1
                    } else {
                        summary.rejected += 1
                        summary.rejectedReason = "\(item.label) vom Server abgelehnt (HTTP \(code))."
                    }
                }
                processedOutbox += 1
            }
            if initialOutbox > 0 {
                emit(onProgress, phase: .pushOutbox, phaseFraction: 1.0,
                     detail: "\(summary.pushed) von \(initialOutbox) Paketen bestätigt.",
                     completed: summary.pushed, total: initialOutbox, unit: "Pakete", bytes: bytes)
            }
            // 3. Pick up the server IDs of what was just pushed.
            if summary.pushed > 0 {
                while true {
                    let raw = try await call(api.changes(after: store.state.cursor))
                    bytes += Int64(raw.count)
                    let page = try decode(SyncPage.self, raw)
                    try store.apply(page, activeRecording: activeRecording)
                    if !page.more { break }
                }
            }
            // 4. Bulk downloads. On rate limit, stop cleanly and continue in the next run.
            if allowBulk {
                do {
                    try await loadMissingMedia(activeRecording: activeRecording, activeSince: activeSince, bytes: &bytes, onProgress: onProgress)
                } catch SyncError.rateLimited(let retry) {
                    summary.throttled = true
                    summary.retryAfterSeconds = retry
                }
            }
            // 5. Statistics of the current year + all time (0000) from the server engine.
            if !summary.throttled {
                let spansToLoad = [year, 0].filter { span in
                    summary.pulled + summary.pushed > 0
                        || !FileManager.default.fileExists(atPath: store.statsFile(span).path)
                }
                if !spansToLoad.isEmpty {
                    emit(onProgress, phase: .loadStats, phaseFraction: 0,
                         detail: "Lade Server-Statistik …", completed: 0,
                         total: spansToLoad.count, unit: "Auswertungen", bytes: bytes)
                    try await withThrowingTaskGroup(of: Int.self) { group in
                        for span in spansToLoad {
                            group.addTask { try await fetchStats(year: span, timeZone: timeZone).count }
                        }
                        var done = 0
                        for try await count in group {
                            bytes += Int64(count)
                            done += 1
                            emit(onProgress, phase: .loadStats, phaseFraction: Double(done) / Double(spansToLoad.count),
                                 detail: "Statistik aktualisiert", completed: done,
                                 total: spansToLoad.count, unit: "Auswertungen", bytes: bytes)
                        }
                    }
                }
            }
            try store.update {
                if !summary.throttled && summary.rejectedReason == nil { $0.lastSync = Date() }
                $0.lastError = summary.throttled ? "Abgleich pausiert (Server-Limit)" : summary.rejectedReason
            }
        } catch {
            try? store.update { $0.lastError = error.localizedDescription }
            throw error
        }
        return summary
    }

    private func call(_ request: URLRequest) async throws -> Data {
        let (data, status) = try await transport.send(request)
        switch status {
        case 200..<300: return data
        case 401, 403: throw SyncError.notAllowed
        case 409: throw SyncError.conflict
        case 413: throw SyncError.storageFull
        case 429: throw SyncError.rateLimited(nil)
        default: throw SyncError.server(status)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
