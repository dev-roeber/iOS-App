import Foundation

/// A replay is based on one recorded path in its original order, never on a Google
/// activity's endpoints. Time gaps remain gaps; interpolated positions are estimates.
public struct RouteReplay: Sendable {
    public struct Sample: Sendable {
        public let point: TrackPoint?
        public let date: Date
        public let meters: Double
        public let speed: Double?
        public let isInterpolated: Bool
    }
    public enum Failure: Error, Equatable { case invalidTrack, tooLarge, invalidGap }
    public let points: [TrackPoint]
    public let duration: TimeInterval
    public let maxGap: TimeInterval
    public let segments: [Range<Int>]
    private let offsets: [Double]
    private let distances: [Double]
    private let breaks: Set<Int>
    public let omittedPoints: Int
    public let implausibleSteps: Int

    /// Original coordinates and timestamps stay untouched. Minute-resolution exports
    /// can repeat times; identical positions collapse, conflicting positions are
    /// omitted and force a discontinuity rather than inventing time or movement.
    public static func preparing(_ source: [TrackPoint], maxGap: TimeInterval = 300) throws -> RouteReplay {
        guard source.count <= 50_000 else { throw Failure.tooLarge }
        var points: [TrackPoint] = [], breaks = Set<Int>()
        var i = 0, pendingBreak = false
        var previous: Date?
        while i < source.count {
            if i.isMultiple(of: 512) { try Task.checkCancellation() }
            let first = source[i]
            guard first.isValid, let time = first.timestamp, time.timeIntervalSinceReferenceDate.isFinite,
                  previous.map({ time > $0 }) ?? true else { throw Failure.invalidTrack }
            var end = i + 1, conflict = false
            while end < source.count, source[end].timestamp == time {
                let other = source[end]
                guard other.isValid else { throw Failure.invalidTrack }
                if other.latitude != first.latitude || other.longitude != first.longitude { conflict = true }
                end += 1
            }
            if conflict { pendingBreak = true }
            else {
                if pendingBreak && !points.isEmpty { breaks.insert(points.count) }
                points.append(first); pendingBreak = false
            }
            previous = time; i = end
        }
        return try RouteReplay(points: points, maxGap: maxGap, breaks: breaks, omitted: source.count - points.count)
    }

    public init(points: [TrackPoint], maxGap: TimeInterval = 300) throws {
        try self.init(points: points, maxGap: maxGap, breaks: [], omitted: 0)
    }

    private init(points: [TrackPoint], maxGap: TimeInterval, breaks: Set<Int>, omitted: Int) throws {
        guard points.count <= 50_000 else { throw Failure.tooLarge }
        guard maxGap.isFinite, maxGap > 0 else { throw Failure.invalidGap }
        guard points.count >= 2, let start = points.first?.timestamp,
              start.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalidTrack }
        var offsets = [Double](), distances = [Double](), segments = [Range<Int>]()
        var segmentStart = 0, distance = 0.0, rejectedSteps = 0
        var discontinuities = breaks
        for (index, point) in points.enumerated() {
            if index.isMultiple(of: 512) { try Task.checkCancellation() }
            guard point.isValid, let date = point.timestamp, date.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalidTrack }
            let t = date.timeIntervalSince(start)
            guard t.isFinite, index == 0 || t > offsets[index - 1] else { throw Failure.invalidTrack }
            if index > 0 {
                let dt = t - offsets[index - 1]
                let step = TrackStats.distance(points[index - 1], point)
                let impossible = dt <= maxGap && !breaks.contains(index) &&
                    (!step.isFinite || step / dt > 1200 / 3.6)
                if impossible { rejectedSteps += 1; discontinuities.insert(index) }
                if discontinuities.contains(index) || dt > maxGap {
                    segments.append(segmentStart..<index)
                    segmentStart = index
                } else {
                    distance += step
                }
            }
            offsets.append(t); distances.append(distance)
        }
        segments.append(segmentStart..<points.count)
        guard let duration = offsets.last, duration > 0 else { throw Failure.invalidTrack }
        self.points = points; self.duration = duration; self.maxGap = maxGap
        self.offsets = offsets; self.distances = distances; self.segments = segments
        self.breaks = discontinuities; self.omittedPoints = omitted; self.implausibleSteps = rejectedSteps
    }

    /// O(log n) lookup. No decoding, sorting, or fetching per display tick.
    public func sample(at seconds: TimeInterval) -> Sample {
        let t = seconds.isFinite ? min(duration, max(0, seconds)) : 0
        var lo = 0, hi = offsets.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if offsets[mid] <= t { lo = mid } else { hi = mid - 1 }
        }
        var a = points[lo]
        if let elevation = a.elevation, !elevation.isFinite { a.elevation = nil }
        let date = points[0].timestamp!.addingTimeInterval(t)
        if t == offsets[lo] || lo == points.count - 1 {
            return Sample(point: a, date: date, meters: distances[lo], speed: nil, isInterpolated: false)
        }
        let b = points[lo + 1], dt = offsets[lo + 1] - offsets[lo]
        guard dt <= maxGap, !breaks.contains(lo + 1) else {
            return Sample(point: nil, date: date, meters: distances[lo], speed: nil, isInterpolated: false)
        }
        let f = (t - offsets[lo]) / dt
        var lon = b.longitude - a.longitude
        if lon > 180 { lon -= 360 }; if lon < -180 { lon += 360 }
        lon = a.longitude + f * lon
        if lon > 180 { lon -= 360 }; if lon < -180 { lon += 360 }
        let elevation: Double?
        if let x = a.elevation, let y = b.elevation, x.isFinite, y.isFinite {
            let value = x * (1 - f) + y * f
            elevation = value.isFinite ? value : nil
        }
        else { elevation = nil }
        let delta = distances[lo + 1] - distances[lo]
        return Sample(point: TrackPoint(latitude: a.latitude + (b.latitude - a.latitude) * f, longitude: lon, timestamp: date, elevation: elevation),
                      date: date, meters: distances[lo] + f * delta, speed: delta / dt, isInterpolated: true)
    }
}
