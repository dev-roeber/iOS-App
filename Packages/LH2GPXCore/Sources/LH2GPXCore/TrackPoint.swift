import Foundation

/// Ein einzelner Punkt eines Weges. Plattformneutral, ohne CoreLocation,
/// damit der Core auch unter Linux getestet werden kann.
public struct TrackPoint: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var timestamp: Date?
    public var elevation: Double?

    public init(latitude: Double, longitude: Double, timestamp: Date? = nil, elevation: Double? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
        self.elevation = elevation
    }

    public var isValid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
            && !(latitude == 0 && longitude == 0)
    }
}
