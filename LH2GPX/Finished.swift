import Foundation

// What follows a recording that was just stopped (tested on Linux): its values, and a name or a deletion
// that still has to reach the Webkonto.

struct FinishedRecording: Identifiable, Equatable, Sendable {
    /// Shorter ways are mostly started by mistake.
    static let shortest = 50.0
    let id: UUID
    var start: Date, end: Date
    var metres: Double
    var movingSeconds: Double
    var ascent: Double
    var live: Bool
    var points: [GPSPoint]
    var isShort: Bool { metres < Self.shortest }
}

/// A track sent live gets its own number on the server. It is found again by its points: same time, same place.
struct FollowUp: Codable, Equatable, Sendable {
    struct Mark: Codable, Equatable, Sendable { var time: Date; var lat, lon: Double }
    /// Long enough for a phone without a network over a weekend.
    static let lifetime: TimeInterval = 7 * 86400
    let id: UUID
    var start: Date, end: Date
    var marks: [Mark]
    var name: String?
    var deletes = false
    var done: Set<UUID> = []

    init(_ recording: FinishedRecording, name: String? = nil, deletes: Bool = false) {
        id = recording.id
        start = recording.start
        end = recording.end
        let step = max(1, recording.points.count / 500)
        marks = recording.points.enumerated().filter { $0.offset % step == 0 }
            .map { Mark(time: $0.element.recordedAt, lat: $0.element.latitude, lon: $0.element.longitude) }
        self.name = name
        self.deletes = deletes
    }

    /// Only tracks that lie completely within the recording are looked at.
    func fits(_ track: SyncTrack) -> Bool {
        if let client = track.client { return client == id }
        guard track.loaded, let first = track.first, let last = track.last else { return false }
        return first >= start.addingTimeInterval(-60) && last <= end.addingTimeInterval(60)
    }

    func owns(_ points: [TrackPoint]) -> Bool {
        let places = Dictionary(points.map { (Int(($0.time.timeIntervalSince1970 * 100).rounded()), $0) }) { a, _ in a }
        return marks.contains { mark in
            let key = Int((mark.time.timeIntervalSince1970 * 100).rounded())
            return (key - 1...key + 1).contains { places[$0].map { abs($0.lat - mark.lat) < 1e-5 && abs($0.lon - mark.lon) < 1e-5 } ?? false }
        }
    }

    /// Tracks of this recording that have not been handled yet.
    func open(in store: SyncStore) -> [UUID] {
        store.state.tracks.filter { id, track in
            !done.contains(id) && fits(track) && (track.client == self.id || owns(store.trackPoints(id)))
        }.map(\.key)
    }
}

/// Lies in the folder of the account, so it never touches another one.
struct FollowUps: Sendable {
    private let file: URL
    init(_ store: SyncStore) { file = store.root.appendingPathComponent("follow-ups.json") }

    func load(now: Date = Date()) -> [FollowUp] {
        guard let data = try? Data(contentsOf: file), let list = try? JSONDecoder().decode([FollowUp].self, from: data) else { return [] }
        return list.filter { now.timeIntervalSince($0.end) < FollowUp.lifetime }
    }

    func save(_ list: [FollowUp]) {
        guard !list.isEmpty else { try? FileManager.default.removeItem(at: file); return }
        try? JSONEncoder().encode(list).write(to: file, options: .atomic)
    }

    func put(_ item: FollowUp) { save(load().filter { $0.id != item.id } + [item]) }
}

/// Notices once per stop that a recording started by hand may have been forgotten.
struct ForgottenCheck: Equatable, Sendable {
    static let after: TimeInterval = 3600
    private var asked: Date?

    /// `since`: when the phone arrived at the place where it still is.
    mutating func due(since: Date?, now: Date) -> Bool {
        guard let since, since != asked, now.timeIntervalSince(since) >= Self.after else { return false }
        asked = since
        return true
    }
}

/// Direction of travel for the map that turns along.
enum Heading {
    static let reach = 30.0

    /// Degrees from north over the last 30 metres; nil if the way is shorter.
    static func last(_ places: [(lat: Double, lon: Double)]) -> Double? {
        guard let here = places.last else { return nil }
        for place in places.reversed() where TrackAnalytics.haversine(lat1: place.lat, lon1: place.lon, lat2: here.lat, lon2: here.lon) >= reach {
            let x = (here.lon - place.lon) * cos(here.lat * .pi / 180), y = here.lat - place.lat
            return (atan2(x, y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        }
        return nil
    }
}
