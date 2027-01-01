import Foundation

// Platform-independent parts of the recorder (tested on Linux): which fixes are kept,
// what the running recording adds up to, and how it survives the end of the process.

/// Decides which fixes are kept. Core Location delivers without a distance filter: since
/// iOS 16.4 the system may suspend a background app that sets one, so distance is checked here.
enum RecordingGate {
    /// While standing still a point is kept at least this often. The server starts a new live
    /// track after a gap of 10 minutes and the app draws no line across more than 5.
    static let stationaryInterval: TimeInterval = 120
    static let maximumSpeed = 1200.0 / 3.6

    static func keeps(_ point: GPSPoint, after previous: GPSPoint?, now: Date,
                      interval: TimeInterval, minimumDistance: Double) -> Bool {
        guard TrackerPolicy.accepts(point, after: previous, now: now, interval: interval) else { return false }
        guard let previous else { return true }
        let elapsed = point.recordedAt.timeIntervalSince(previous.recordedAt)
        let distance = point.distance(to: previous)
        let blur = point.horizontalAccuracy + previous.horizontalAccuracy
        if elapsed > 0, (distance - blur) / elapsed > maximumSpeed { return false }
        return distance >= minimumDistance || elapsed >= max(interval, stationaryInterval)
    }
}

extension GPSPoint {
    func distance(to other: GPSPoint) -> Double {
        TrackAnalytics.haversine(lat1: latitude, lon1: longitude, lat2: other.latitude, lon2: other.longitude)
    }
}

/// Counts climbs and descents only once they exceed the noise of GPS heights.
struct ClimbCounter: Codable, Equatable, Sendable {
    static let threshold = 3.0
    private(set) var ascent = 0.0
    private(set) var descent = 0.0
    private var reference: Double?

    mutating func add(_ altitude: Double) {
        guard let last = reference else { reference = altitude; return }
        let change = altitude - last
        guard abs(change) >= Self.threshold else { return }
        if change > 0 { ascent += change } else { descent -= change }
        reference = altitude
    }

    mutating func interrupt() { reference = nil }
}

/// Totals of the running recording. Jitter while standing still adds no distance.
struct SessionMeter: Codable, Equatable, Sendable {
    private(set) var distance = 0.0
    private(set) var movingSeconds = 0.0
    private(set) var maxSpeed = 0.0
    private(set) var climb = ClimbCounter()
    private var anchor: GPSPoint?
    private var last: GPSPoint?
    /// Optional for recordings of earlier versions.
    private var kilometre: Split?
    private var mile: Split?

    /// Moving time of the last whole kilometre or mile.
    func lastSplit(miles: Bool) -> Double? { miles ? mile?.last : kilometre?.last }

    private struct Split: Codable, Equatable, Sendable {
        var last: Double?
        var start: Double?

        mutating func advance(from before: Double, to now: Double, unit: Double, moving: Double) {
            let old = Int(before / unit), new = Int(now / unit)
            guard new > old else { return }
            // Several at once come only from a jump, which says nothing about one kilometre.
            last = new == old + 1 && (start != nil || old == 0) ? moving - (start ?? 0) : nil
            start = moving
        }
    }

    var averageSpeed: Double? { movingSeconds >= 5 ? distance / movingSeconds : nil }

    /// After a pause the way in between does not count.
    mutating func interrupt() {
        anchor = nil
        last = nil
        climb.interrupt()
    }

    mutating func add(_ point: GPSPoint) {
        defer { last = point }
        guard let anchor, let last else {
            self.anchor = point
            if let altitude = point.altitude { climb.add(altitude) }
            return
        }
        let elapsed = point.recordedAt.timeIntervalSince(last.recordedAt)
        guard elapsed >= 0, elapsed <= 300 else {
            self.anchor = point
            climb.interrupt()
            if let altitude = point.altitude { climb.add(altitude) }
            return
        }
        let step = point.distance(to: anchor)
        let noise = min(30, max(2, 0.6 * max(point.horizontalAccuracy, anchor.horizontalAccuracy)))
        let moved = step >= noise
        let before = distance
        if moved {
            distance += step
            self.anchor = point
        }
        if point.speed.map({ $0 >= 0.5 }) ?? moved { movingSeconds += elapsed }
        var splits = (kilometre ?? Split(), mile ?? Split())
        splits.0.advance(from: before, to: distance, unit: 1000, moving: movingSeconds)
        splits.1.advance(from: before, to: distance, unit: 1609.344, moving: movingSeconds)
        (kilometre, mile) = splits
        if let speed = point.speed, speed <= RecordingGate.maximumSpeed { maxSpeed = max(maxSpeed, speed) }
        if let altitude = point.altitude { climb.add(altitude) }
    }
}

/// What is needed to continue a recording after iOS ended the app or the phone restarted.
struct RecordingSession: Codable, Equatable, Sendable {
    static let maximumGap: TimeInterval = 12 * 3600

    let id: UUID
    let startedAt: Date
    var lastActive: Date
    var profile: String
    var interval: Int
    var liveSince: Date?
    var accepted = 0
    var meter = SessionMeter()
    /// Started by the app itself; such a recording also ends by itself.
    var automatic: Bool?
    var modes: ModeMeter?
    /// Set while the user has paused the recording.
    var pausedAt: Date?
    /// Finished pauses.
    var pausedSeconds: Double?
    /// The map draws no line across these times.
    var breaks: [Date]?

    func canResume(at now: Date) -> Bool {
        let gap = now.timeIntervalSince(lastActive)
        return gap >= -300 && gap <= Self.maximumGap
    }
}

/// Append-only point file: one line per point, so that a long recording costs the same per
/// point at the end as at the start. A line cut off by a crash is skipped when reading.
final class PointJournal {
    let url: URL
    private var handle: FileHandle?

    init(url: URL) { self.url = url }
    deinit { try? handle?.close() }

    func load() throws -> [GPSPoint] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let decoder = JSONDecoder()
        return try Data(contentsOf: url).split(separator: UInt8(ascii: "\n"))
            .compactMap { try? decoder.decode(GPSPoint.self, from: Data($0)) }
    }

    func append(_ point: GPSPoint) throws {
        // The leading newline also separates the point from a line cut off by a crash.
        let line = Data("\n".utf8) + (try JSONEncoder().encode(point))
        if handle == nil {
            if !FileManager.default.fileExists(atPath: url.path) { try write(Data()) }
            handle = try FileHandle(forWritingTo: url)
        }
        do {
            try handle?.seekToEnd()
            try handle?.write(contentsOf: line)
        } catch {
            try? handle?.close()
            handle = nil
            throw error
        }
    }

    /// Replaces the whole content; no points removes the file.
    func replace(with points: [GPSPoint]) throws {
        try? handle?.close()
        handle = nil
        if points.isEmpty {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        let encoder = JSONEncoder()
        var data = Data()
        for point in points {
            data.append(UInt8(ascii: "\n"))
            data.append(try encoder.encode(point))
        }
        try write(data)
    }

    private func write(_ data: Data) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var target = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? target.setResourceValues(values)
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
