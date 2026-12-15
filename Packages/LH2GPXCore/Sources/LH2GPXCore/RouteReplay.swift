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

    public init(points: [TrackPoint], maxGap: TimeInterval = 300) throws {
        guard points.count <= 50_000 else { throw Failure.tooLarge }
        guard maxGap.isFinite, maxGap > 0 else { throw Failure.invalidGap }
        guard points.count >= 2, let start = points.first?.timestamp,
              start.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalidTrack }
        var offsets = [Double](), distances = [Double](), segments = [Range<Int>]()
        var segmentStart = 0, distance = 0.0
        for (index, point) in points.enumerated() {
            if index.isMultiple(of: 512) { try Task.checkCancellation() }
            guard point.isValid, let date = point.timestamp, date.timeIntervalSinceReferenceDate.isFinite else { throw Failure.invalidTrack }
            let t = date.timeIntervalSince(start)
            guard t.isFinite, index == 0 || t > offsets[index - 1] else { throw Failure.invalidTrack }
            if index > 0 {
                if t - offsets[index - 1] > maxGap {
                    segments.append(segmentStart..<index)
                    segmentStart = index
                } else {
                    distance += TrackStats.distance(points[index - 1], point)
                }
            }
            offsets.append(t); distances.append(distance)
        }
        segments.append(segmentStart..<points.count)
        guard let duration = offsets.last, duration > 0 else { throw Failure.invalidTrack }
        self.points = points; self.duration = duration; self.maxGap = maxGap
        self.offsets = offsets; self.distances = distances; self.segments = segments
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
        guard dt <= maxGap else {
            return Sample(point: nil, date: date, meters: distances[lo], speed: nil, isInterpolated: false)
        }
        let f = (t - offsets[lo]) / dt
        var lon = b.longitude - a.longitude
        if lon > 180 { lon -= 360 }; if lon < -180 { lon += 360 }
        lon = a.longitude + f * lon
        if lon > 180 { lon -= 360 }; if lon < -180 { lon += 360 }
        let elevation: Double?
        if let x = a.elevation, let y = b.elevation, x.isFinite, y.isFinite { elevation = x + (y - x) * f }
        else { elevation = nil }
        let delta = distances[lo + 1] - distances[lo]
        return Sample(point: TrackPoint(latitude: a.latitude + (b.latitude - a.latitude) * f, longitude: lon, timestamp: date, elevation: elevation),
                      date: date, meters: distances[lo] + f * delta, speed: delta / dt, isInterpolated: true)
    }
}
