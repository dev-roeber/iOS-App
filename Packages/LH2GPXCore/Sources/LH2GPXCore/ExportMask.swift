import Foundation

public struct PrivacyZone: Codable, Equatable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let radius: Double
    public init(latitude: Double, longitude: Double, radius: Double) {
        self.latitude = latitude
        self.longitude = longitude
        self.radius = radius
    }
    public var valid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude) && (25...10000).contains(radius)
    }
    var center: TrackPoint { TrackPoint(latitude: latitude, longitude: longitude) }
}

public enum ExportMask {
    public static func segments(_ points: [TrackPoint], zones: [PrivacyZone], endpoints: Int) -> [GPXTrack] {
        guard zones.allSatisfy(\.valid), endpoints >= 0,
              let first = points.first(where: \.isValid), let last = points.last(where: \.isValid) else { return [] }
        var circles = zones.map { ($0.center, $0.radius) }
        if endpoints > 0 { circles += [(first, Double(endpoints)), (last, Double(endpoints))] }
        var result: [GPXTrack] = []
        var part: [TrackPoint] = []
        func split() {
            if !part.isEmpty { result.append(GPXTrack(name: "LH2GPX", points: part)) }
            part = []
        }
        for point in points {
            guard point.isValid, !circles.contains(where: { TrackStats.distance($0.0, point) <= $0.1 }) else {
                split()
                continue
            }
            // A segment touching a circle has length >= d(start,c) + d(end,c) - 2r.
            if let previous = part.last {
                let length = TrackStats.distance(previous, point)
                if circles.contains(where: { center, radius in
                    TrackStats.distance(previous, center) + TrackStats.distance(point, center) <= length + 2 * radius
                }) { split() }
            }
            part.append(TrackPoint(latitude: point.latitude, longitude: point.longitude))
        }
        split()
        return result
    }
}
