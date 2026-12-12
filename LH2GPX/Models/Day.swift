import Foundation
import SwiftData

/// Ein Kalendertag mit allen Wegen und Aufenthalten.
/// CloudKit-Regeln: alle Felder mit Default oder optional, keine Unique-Constraints,
/// Beziehungen optional.
@Model
final class Day {
    /// Beginn des Tages in der lokalen Zeitzone.
    var date: Date = Date.distantPast
    var distanceMeters: Double = 0

    // Wetter-Snapshot (WeatherKit), einmal geladen und dann gespeichert.
    var weatherSymbol: String?
    var temperatureMax: Double?
    var temperatureMin: Double?
    var weatherFetchedAt: Date?

    /// Tagesrückblick von Apple Intelligence (auf dem Gerät erzeugt).
    var aiSummary: String?

    @Relationship(deleteRule: .cascade, inverse: \Track.day)
    var tracks: [Track]? = []

    @Relationship(deleteRule: .cascade, inverse: \Visit.day)
    var visits: [Visit]? = []

    init(date: Date) {
        self.date = Calendar.current.startOfDay(for: date)
    }

    func recalculateDistance() {
        distanceMeters = (tracks ?? []).reduce(0) { $0 + $1.distanceMeters }
    }
}
