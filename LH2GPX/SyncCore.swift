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

struct SyncFix: Codable, Equatable, Sendable {
    let lat, lon: Double
    let time: Date
    let altitude: Double?

    init(lat: Double, lon: Double, time: Date, altitude: Double?) {
        self.lat = lat
        self.lon = lon
        self.time = time
        self.altitude = altitude
    }

    init?(_ point: GPSPoint) {
        guard point.isValid else { return nil }
        lat = point.latitude
        lon = point.longitude
        time = point.recordedAt
        altitude = point.altitude.flatMap { (-12000...100000).contains($0) ? $0 : nil }
    }
}

// MARK: Local copy

struct SyncTrack: Codable, Equatable, Sendable {
    var client: UUID?
    var first: Date?, last: Date?
    var points: Int
    var loaded: Bool   // points file matches the server version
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

struct SyncState: Codable, Equatable, Sendable {
    var cursor = ""
    var tracks: [UUID: SyncTrack] = [:]
    var photos: [UUID: SyncPhoto] = [:]
    var zones: [UUID: SyncZone] = [:]
    var settings: [String: JSONValue] = [:]
    var outbox: [SyncOutgoing] = []
    /// Next point index per recording that is still being uploaded.
    var nextSeq: [UUID: Int] = [:]
    var lastSync: Date?
    var lastError: String?
}

enum SyncError: LocalizedError, Equatable {
    case notAllowed, rateLimited(Int?), server(Int), storageFull

    var errorDescription: String? {
        switch self {
        case .notAllowed: return "Abgleich nicht erlaubt. Erlaube auf der Website beim Gerät „App-Abgleich“."
        case .rateLimited: return "Zu viele Anfragen. Der Abgleich läuft gleich weiter."
        case .server(let code): return "Der Server antwortet mit Fehler \(code). Der Abgleich wird wiederholt."
        case .storageFull: return "Der Speicher im Webkonto ist voll."
        }
    }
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
        if let data = try? Data(contentsOf: file) {
            _state = try JSONDecoder().decode(SyncState.self, from: data)
        } else {
            _state = SyncState()
        }
    }

    func update(_ change: (inout SyncState) -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        change(&_state)
        let data = try JSONEncoder().encode(_state)
        try data.write(to: root.appendingPathComponent("state.json"), options: .atomic)
    }

    func pointsFile(_ track: UUID) -> URL { root.appendingPathComponent("points/\(track.uuidString.lowercased()).json") }
    func photoFile(_ photo: UUID) -> URL { root.appendingPathComponent("photos/\(photo.uuidString.lowercased()).jpg") }
    func outgoingFile(_ client: UUID) -> URL { root.appendingPathComponent("outgoing/\(client.uuidString.lowercased()).jpg") }
    func statsFile(_ year: Int) -> URL { root.appendingPathComponent("stats/\(year).json") }

    /// Points of a track as [segment, seq, ms, lat, lon, altitude?].
    /// Checks lowercase filename first and falls back to uppercase for upgrades from older builds.
    func points(_ track: UUID) -> [[Double?]] {
        let lower = pointsFile(track)
        let legacy = root.appendingPathComponent("points/\(track.uuidString).json")
        let data = (try? Data(contentsOf: lower)) ?? (try? Data(contentsOf: legacy))
        guard let data else { return [] }
        return (try? JSONDecoder().decode([[Double?]].self, from: data)) ?? []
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
        guard let fix = SyncFix(point) else { return }
        try update { s in
            let seq = s.nextSeq[recording, default: 0]
            s.nextSeq[recording] = seq + 1
            if case .points(let client, let start, var fixes)? = s.outbox.last, client == recording,
               fixes.count < 2000, start + fixes.count == seq {
                fixes.append(fix)
                s.outbox[s.outbox.count - 1] = .points(client: client, start: start, fixes: fixes)
            } else {
                s.outbox.append(.points(client: recording, start: seq, fixes: [fix]))
            }
        }
    }

    /// Queues an imported list of fixes in chunks of up to 2000 points under a fresh client UUID.
    @discardableResult
    func importFixes(_ fixes: [SyncFix], recording: UUID = UUID()) throws -> Int {
        guard !fixes.isEmpty else { return 0 }
        try update { s in
            var seq = s.nextSeq[recording, default: 0]
            var i = 0
            while i < fixes.count {
                let end = min(i + 2000, fixes.count)
                let slice = Array(fixes[i..<end])
                s.outbox.append(.points(client: recording, start: seq, fixes: slice))
                seq += slice.count
                i = end
            }
            s.nextSeq[recording] = seq
        }
        return fixes.count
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
        if case .deleteTrack(let id) = item { try? FileManager.default.removeItem(at: pointsFile(id)) }
        if case .deletePhoto(let id) = item { try? FileManager.default.removeItem(at: photoFile(id)) }
    }

    /// Forces a clean reload from the server (source of truth) while preserving pending outbox work.
    func resetForFullSync() throws {
        try update { s in
            s.cursor = ""
            s.tracks = [:]
            s.photos = [:]
            s.zones = [:]
            s.lastError = nil
        }
    }

    // MARK: Applying the server feed (server wins)

    func apply(_ page: SyncPage, activeRecording: UUID? = nil) throws {
        var removed: [URL] = []
        try update { s in
            for c in page.changes {
                switch (c.kind, c.deleted) {
                case (.track, true):
                    s.tracks[c.id] = nil
                    removed.append(pointsFile(c.id))
                case (.track, false):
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

    static func date(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    func request(_ method: String, _ path: String, query: [URLQueryItem] = [], json: Encodable? = nil,
                 body: Data? = nil) throws -> URLRequest {
        var parts = URLComponents(string: Self.origin + "/api/v1/sync/" + path)!
        if !query.isEmpty { parts.queryItems = query }
        var req = URLRequest(url: parts.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 45)
        req.httpMethod = method
        req.setValue(Self.origin, forHTTPHeaderField: "Origin")
        req.setValue("1", forHTTPHeaderField: "X-Web1")
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let json {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .sortedKeys
            req.httpBody = try encoder.encode(json)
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
            return try request("PUT", "tracks/\(client.uuidString.lowercased())", json: Part(start: start, points: fixes))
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
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

struct SyncSummary: Equatable, Sendable {
    var pulled = 0, pushed = 0, waitingForWiFi = 0, rejected = 0
    /// Downloads paused by the server's rate limit; the next run continues where this one stopped.
    var throttled = false
    var retryAfterSeconds: Int?
    var rejectedReason: String?
}

/// One sync run: pull every page, load missing points/photos, push the outbox, refresh stats.
struct SyncEngine: Sendable {
    let api: SyncAPI
    let store: SyncStore
    let transport: SyncTransport

    /// First sync: every track's points in one request (NDJSON, one track per line).
    private func loadAllPoints() async throws {
        struct Line: Decodable { let track: UUID; let points: [[Double?]] }
        let all = "00000000-0000-0000-0000-000000000000"
        let data: Data
        do { data = try await call(try api.request("GET", "tracks/\(all)/points")) }
        catch SyncError.server { return }   // older server: load track by track
        var lines: [Line] = []
        for part in data.split(separator: UInt8(ascii: "\n")) where !part.isEmpty {
            guard let line = try? JSONDecoder().decode(Line.self, from: Data(part)) else { return }
            lines.append(line)
        }
        guard !lines.isEmpty || data.first != UInt8(ascii: "[") else { return }   // older server
        let pending = Set(store.state.tracks.filter { !$0.value.loaded }.keys)
        for line in lines where pending.contains(line.track) {
            try JSONEncoder().encode(line.points).write(to: store.pointsFile(line.track), options: .atomic)
        }
        // Tracks without a line have no visible points (e.g. all inside a privacy zone).
        let delivered = Set(lines.map(\.track))
        for id in pending.subtracting(delivered) {
            try Data("[]".utf8).write(to: store.pointsFile(id), options: .atomic)
        }
        try store.update { s in for id in pending { s.tracks[id]?.loaded = true } }
    }

    /// Loads one track's points; automatically paginates tracks larger than 50,000 points.
    private func loadTrackPoints(_ id: UUID, expectedPoints: Int) async throws {
        let path = "tracks/\(id.uuidString.lowercased())/points"
        if expectedPoints <= 150_000 {
            do {
                let data = try await call(try api.request("GET", path))
                try data.write(to: store.pointsFile(id), options: .atomic)
                try store.update { $0.tracks[id]?.loaded = true }
                return
            } catch SyncError.storageFull {
                // Fall through to paginated fetch if server returned 413 (>200k points).
            }
        }
        let pageSize = 50_000
        var combined: [[Double?]] = []
        var afterSeg: Int?
        var afterSeq: Int?
        while true {
            var q = [URLQueryItem(name: "limit", value: String(pageSize))]
            if let s = afterSeg, let n = afterSeq {
                q.append(URLQueryItem(name: "after_segment", value: String(s)))
                q.append(URLQueryItem(name: "after_seq", value: String(n)))
            }
            let data = try await call(try api.request("GET", path, query: q))
            let rows = try decode([[Double?]].self, data)
            combined.append(contentsOf: rows)
            if rows.count < pageSize { break }
            guard let last = rows.last, last.count >= 2, let seg = last[0], let seq = last[1] else { break }
            afterSeg = Int(seg)
            afterSeq = Int(seq)
        }
        try JSONEncoder().encode(combined).write(to: store.pointsFile(id), options: .atomic)
        try store.update { $0.tracks[id]?.loaded = true }
    }

    private func loadMissingMedia(allowBulk: Bool) async throws {
        guard allowBulk else { return }
        if store.state.tracks.values.filter({ !$0.loaded }).count > 1 { try await loadAllPoints() }
        for (id, track) in store.state.tracks where !track.loaded {
            try await loadTrackPoints(id, expectedPoints: track.points)
        }
        for (id, photo) in store.state.photos where !photo.loaded {
            if let client = photo.client {
                let outgoing = store.existingOutgoingFile(client)
                if let local = try? Data(contentsOf: outgoing) {
                    try local.write(to: store.photoFile(id), options: .atomic)
                    try? FileManager.default.removeItem(at: outgoing)
                    try store.update { $0.photos[id]?.loaded = true }
                    continue
                }
            }
            let data = try await call(try api.request("GET", "photos/\(id.uuidString.lowercased())"))
            try data.write(to: store.photoFile(id), options: .atomic)
            try store.update { $0.photos[id]?.loaded = true }
        }
    }

    func fetchStats(year: Int, timeZone: String) async throws -> Data {
        let path = "stats/" + String(format: "%04d", year)
        let data = try await call(try api.request("GET", path, query: [URLQueryItem(name: "tz", value: timeZone)]))
        try data.write(to: store.statsFile(year), options: .atomic)
        return data
    }

    func run(allowBulk: Bool, year: Int, timeZone: String, activeRecording: UUID? = nil) async throws -> SyncSummary {
        var summary = SyncSummary()
        do {
            // 1. Pull (server wins). The cursor is saved with each page.
            while true {
                let page = try decode(SyncPage.self, try await call(api.changes(after: store.state.cursor)))
                try store.apply(page, activeRecording: activeRecording)
                summary.pulled += page.changes.count
                if !page.more { break }
            }
            // 2. Bulk downloads. On rate limit, stop cleanly and continue in next run.
            if allowBulk {
                do {
                    try await loadMissingMedia(allowBulk: true)
                } catch SyncError.rateLimited(let retry) {
                    summary.throttled = true
                    summary.retryAfterSeconds = retry
                    return summary
                }
            }
            // 3. Push, oldest first. Bulk items wait for Wi-Fi unless allowed.
            var index = 0
            while index < store.state.outbox.count {
                let item = store.state.outbox[index]
                if item.bulk && !allowBulk {
                    summary.waitingForWiFi += 1
                    index += 1
                    continue
                }
                var photoData: Data?
                var photoClient: UUID?
                if case .photo(let client, _, _, _, _) = item {
                    photoClient = client
                    photoData = try? Data(contentsOf: store.existingOutgoingFile(client))
                }
                do {
                    _ = try await call(api.outgoing(item, photo: photoData))
                    try store.update { $0.outbox.remove(at: index) }
                    summary.pushed += 1
                } catch SyncError.server(let code) where (400..<500).contains(code) && code != 408 {
                    // Already gone on DELETE (404) is harmless; otherwise record the rejection clearly.
                    let isHarmlessDelete: Bool
                    switch item {
                    case .deleteTrack, .deletePhoto, .deleteZone: isHarmlessDelete = (code == 404)
                    default: isHarmlessDelete = false
                    }
                    try store.update { $0.outbox.remove(at: index) }
                    if let photoClient { try? FileManager.default.removeItem(at: store.existingOutgoingFile(photoClient)) }
                    if isHarmlessDelete {
                        summary.pushed += 1
                    } else {
                        summary.rejected += 1
                        summary.rejectedReason = "\(item.label) vom Server abgelehnt (HTTP \(code))."
                    }
                }
            }
            // 4. Pick up server IDs of freshly pushed items and immediately materialize them locally.
            if summary.pushed > 0 {
                while true {
                    let page = try decode(SyncPage.self, try await call(api.changes(after: store.state.cursor)))
                    try store.apply(page, activeRecording: activeRecording)
                    if !page.more { break }
                }
                if allowBulk {
                    do {
                        try await loadMissingMedia(allowBulk: true)
                    } catch SyncError.rateLimited(let retry) {
                        summary.throttled = true
                        summary.retryAfterSeconds = retry
                    }
                }
            }
            // 5. Statistics of the current year + all time (0000) from the server engine.
            if !summary.throttled {
                for span in [year, 0] where summary.pulled + summary.pushed > 0
                    || !FileManager.default.fileExists(atPath: store.statsFile(span).path) {
                    _ = try await fetchStats(year: span, timeZone: timeZone)
                }
            }
            try store.update {
                $0.lastSync = Date()
                $0.lastError = summary.rejectedReason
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
        case 413: throw SyncError.storageFull
        case 429: throw SyncError.rateLimited(nil)
        default: throw SyncError.server(status)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}
