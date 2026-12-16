import Foundation

/// Assign each step to the day of its arrival. Shared boundary samples
/// retain distance without inventing timestamps or duplicating a step.
public enum RecordingSegments {
    public struct Segment: Sendable {
        public let day: Date
        public let points: [TrackPoint]
    }
    public static func split(_ points:[TrackPoint],fallback:Date,calendar:Calendar = .current,limit:Int = 20_000) throws -> [Segment] {
        guard limit >= 2, let first = points.first, points.allSatisfy(\.isValid) else { throw CocoaError(.fileReadCorruptFile) }
        var result:[Segment] = []
        var day = calendar.startOfDay(for:first.timestamp ?? fallback)
        var part = [first]
        for point in points.dropFirst() {
            try Task.checkCancellation()
            let next = calendar.startOfDay(for:point.timestamp ?? fallback)
            if next != day || part.count == limit {
                result.append(Segment(day:day,points:part))
                part = [part[part.count-1]]
                day = next
            }
            part.append(point)
        }
        result.append(Segment(day:day,points:part))
        return result
    }
}
