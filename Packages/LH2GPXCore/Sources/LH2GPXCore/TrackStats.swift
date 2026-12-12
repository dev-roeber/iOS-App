import Foundation

/// Einfache Kennzahlen eines Weges.
public enum TrackStats {
    private static let earthRadius = 6_371_000.0

    /// Großkreis-Distanz zweier Punkte in Metern (Haversine).
    public static func distance(_ a: TrackPoint, _ b: TrackPoint) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(h)))
    }

    /// Gesamtlänge in Metern.
    public static func totalDistance(_ points: [TrackPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + distance($1.0, $1.1) }
    }

    /// Dauer zwischen erstem und letztem Zeitstempel in Sekunden.
    public static func duration(_ points: [TrackPoint]) -> TimeInterval? {
        let times = points.compactMap(\.timestamp)
        guard let first = times.min(), let last = times.max() else { return nil }
        return last.timeIntervalSince(first)
    }
}
