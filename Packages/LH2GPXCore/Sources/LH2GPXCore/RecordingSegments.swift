import Foundation

/// Assign each step to the day of its arrival. Shared boundary samples
/// retain distance without inventing timestamps or duplicating a step.
public enum RecordingSegments {
    public struct Segment: Sendable {
        public let day: Date
        public let points: [TrackPoint]
    }
    public static func split(_ points:[TrackPoint],fallback:Date,calendar:Calendar = .current,limit:Int = 20_000) throws -> [Segment] {
        guard limit >= 2, fallback.timeIntervalSinceReferenceDate.isFinite,
              let first = points.first, points.allSatisfy({ point in
                  point.isValid && (point.timestamp?.timeIntervalSinceReferenceDate.isFinite ?? true)
              }) else { throw CocoaError(.fileReadCorruptFile) }
        var result:[Segment] = []
        var day = calendar.startOfDay(for:first.timestamp ?? fallback)
        var part = [first]
        for point in points.dropFirst() {
            try Task.checkCancellation()
            let next = calendar.startOfDay(for:point.timestamp ?? fallback)
            let previous = part[part.count-1]
            let gap = previous.timestamp.flatMap { start in point.timestamp.map { $0.timeIntervalSince(start) } }
            if let gap, gap > 300 || gap <= 0 {
                result.append(Segment(day:day,points:part)); part = []; day = next
            } else if next != day || part.count == limit {
                result.append(Segment(day:day,points:part))
                part = [previous]; day = next
            }
            part.append(point)
        }
        result.append(Segment(day:day,points:part))
        return result
    }
}
