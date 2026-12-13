import Foundation

/// Wegvereinfachung (Douglas-Peucker) für flüssige Karten bei sehr vielen Punkten.
/// Arbeitet in einer lokalen Meter-Projektion und ohne Rekursion.
public enum TrackSimplifier {
    /// Lässt nur Punkte übrig, die mehr als `tolerance` Meter von der vereinfachten Linie abweichen.
    /// Erster und letzter Punkt bleiben immer erhalten.
    public static func simplify(_ points: [TrackPoint], tolerance: Double) -> [TrackPoint] {
        guard points.count > 2, tolerance > 0 else { return points }
        let projected = project(points)
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true

        var stack = [(0, points.count - 1)]
        let squaredTolerance = tolerance * tolerance
        while let (first, last) = stack.popLast() {
            guard last > first + 1 else { continue }
            var maxDistance = 0.0
            var index = first
            for i in (first + 1)..<last {
                let d = squaredSegmentDistance(projected[i], projected[first], projected[last])
                if d > maxDistance {
                    maxDistance = d
                    index = i
                }
            }
            if maxDistance > squaredTolerance {
                keep[index] = true
                stack.append((first, index))
                stack.append((index, last))
            }
        }
        return zip(points, keep).compactMap { $1 ? $0 : nil }
    }

    /// Passende Toleranz für eine Anzahl Punkte auf einer Karte: je mehr, desto gröber.
    public static func tolerance(forTotalPoints count: Int) -> Double {
        switch count {
        case ..<5_000: 2
        case ..<20_000: 5
        case ..<100_000: 12
        default: 25
        }
    }

    private struct Point { var x: Double; var y: Double }

    private static func project(_ points: [TrackPoint]) -> [Point] {
        let meanLatitude = points.reduce(0) { $0 + $1.latitude } / Double(points.count)
        let metersPerDegree = 111_320.0
        let cosLat = cos(meanLatitude * .pi / 180)
        return points.map { Point(x: $0.longitude * metersPerDegree * cosLat, y: $0.latitude * metersPerDegree) }
    }

    private static func squaredSegmentDistance(_ p: Point, _ a: Point, _ b: Point) -> Double {
        var x = a.x, y = a.y
        var dx = b.x - x, dy = b.y - y
        if dx != 0 || dy != 0 {
            let t = ((p.x - x) * dx + (p.y - y) * dy) / (dx * dx + dy * dy)
            if t > 1 {
                x = b.x; y = b.y
            } else if t > 0 {
                x += dx * t; y += dy * t
            }
        }
        dx = p.x - x
        dy = p.y - y
        return dx * dx + dy * dy
    }
}
