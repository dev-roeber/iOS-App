import Foundation
import SwiftData

/// Ein Aufenthalt an einem Ort (z. B. aus der Google Timeline).
@Model
nonisolated
final class Visit {
    var name: String?
    var latitude: Double = 0
    var longitude: Double = 0
    var startDate: Date?
    var endDate: Date?
    /// Google-Place-ID, damit gleiche Orte denselben Namen bekommen.
    var placeID: String?

    var day: Day?

    /// Kennzeichen für Wegpunkte, die während einer Aufnahme gesetzt wurden.
    static let waypointMarker = "lh2gpx.waypoint"
    static let importedWaypointMarker = "lh2gpx.gpx.waypoint"
    var isWaypoint: Bool { placeID == Visit.waypointMarker || placeID == Visit.importedWaypointMarker }

    init(name: String?, latitude: Double, longitude: Double, startDate: Date?, endDate: Date?, placeID: String? = nil) {
        self.name = name
        self.placeID = placeID
        self.latitude = latitude
        self.longitude = longitude
        self.startDate = startDate
        self.endDate = endDate
    }
}
