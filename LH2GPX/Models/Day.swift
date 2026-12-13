import Foundation
import SwiftData

/// Ein Kalendertag mit allen Wegen und Aufenthalten.
/// CloudKit-Regeln: alle Felder mit Default oder optional, keine Unique-Constraints,
/// Beziehungen optional.
@Model
nonisolated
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

    /// Wege für Karte und Export. Google-Aktivitäten sind nur Luftlinien;
    /// gibt es echte Verläufe, werden nur diese gezeigt.
    var displayTracks: [Track] {
        let all = tracks ?? []
        let hasRealPaths = all.contains { !$0.isGoogleActivity }
        return hasRealPaths ? all.filter { !$0.isGoogleActivity } : all
    }

    /// Google liefert Aktivitäten mit eigener Distanz und zusätzlich rohe Verläufe,
    /// die sich zeitlich überschneiden. Gibt es Aktivitäten, zählen nur diese plus
    /// eigene Aufnahmen und GPX-Wege, sonst alle Wege.
    func recalculateDistance() {
        let all = tracks ?? []
        let hasActivities = all.contains { $0.isGoogleActivity }
        distanceMeters = all
            .filter { !hasActivities || $0.isGoogleActivity || $0.source != .googleTimeline }
            .reduce(0) { $0 + $1.distanceMeters }
    }
}
