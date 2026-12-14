import Foundation
import LH2GPXCore
import SwiftData

/// Ergebnis eines Imports für die Anzeige.
nonisolated struct ImportSummary: Sendable {
    var days = 0
    var tracks = 0
    var visits = 0
}

/// Importiert Dateien im Hintergrund direkt in SwiftData.
/// Große Google-Exporte werden Eintrag für Eintrag gelesen und in Blöcken gespeichert.
@ModelActor
actor ImportService {
    private var dayCache: [Date: Day] = [:]
    private var clearedDays: Set<Date> = []
    private var touchedDays: Set<Date> = []
    private var pending = 0

    // MARK: Google-Zeitachse

    /// Ersetzt beim erneuten Import die Google-Daten der betroffenen Tage, statt sie zu verdoppeln.
    func importGoogleTimeline(from url: URL) throws -> ImportSummary {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try TimelineArchive.withJSON(at: url) { try importTimelineJSON(from: $0) }
    }

    private func importTimelineJSON(from url: URL) throws -> ImportSummary {
        try loadDayCache()

        var summary = ImportSummary()
        try GoogleTimelineParser.parse(fileAt: url) { record in
            switch record {
            case .visit(let visit):
                let day = googleDay(for: visit.start)
                let model = Visit(
                    name: Self.visitName(for: visit.semanticType),
                    latitude: visit.latitude,
                    longitude: visit.longitude,
                    startDate: visit.start,
                    endDate: visit.end,
                    placeID: visit.placeID
                )
                modelContext.insert(model)
                model.day = day
                summary.visits += 1

            case .activity(let activity):
                let track = Track(
                    name: ActivityName.display(for: activity.type),
                    source: .googleTimeline,
                    points: [activity.from, activity.to],
                    activityType: activity.type
                )
                if let distance = activity.distanceMeters { track.distanceMeters = distance }
                modelContext.insert(track)
                track.day = googleDay(for: activity.start)
                summary.tracks += 1

            case .path(let path):
                let track = Track(name: String(localized: "Aufgezeichneter Verlauf"), source: .googleTimeline, points: path.points)
                modelContext.insert(track)
                track.day = googleDay(for: path.start)
                summary.tracks += 1
            }
            try saveIfNeeded()
        }
        try finish()
        summary.days = touchedDays.count
        return summary
    }

    // MARK: GPX

    func importGPX(from urls: [URL]) throws -> ImportSummary {
        try loadDayCache()
        var summary = ImportSummary()
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }

            let fallbackName = url.deletingPathExtension().lastPathComponent
            for gpxTrack in try GPXParser.parse(Data(contentsOf: url)) {
                let track = Track(
                    name: gpxTrack.name.isEmpty ? fallbackName : gpxTrack.name,
                    source: .gpxImport,
                    points: gpxTrack.points
                )
                // Ohne Zeitstempel landet der Weg am Tag des Imports.
                let date = track.startDate ?? .now
                modelContext.insert(track)
                track.day = day(for: date)
                summary.tracks += 1
                try saveIfNeeded()
            }
        }
        try finish()
        summary.days = touchedDays.count
        return summary
    }

    // MARK: Tage

    private func loadDayCache() throws {
        dayCache = [:]
        clearedDays = []
        touchedDays = []
        for day in try modelContext.fetch(FetchDescriptor<Day>()) {
            dayCache[day.date] = day
        }
    }

    private func day(for date: Date) -> Day {
        let start = Calendar.current.startOfDay(for: date)
        touchedDays.insert(start)
        if let day = dayCache[start] { return day }
        let day = Day(date: start)
        modelContext.insert(day)
        dayCache[start] = day
        return day
    }

    /// Wie `day(for:)`, entfernt aber beim ersten Zugriff alte Google-Daten dieses Tages.
    private func googleDay(for date: Date) -> Day {
        let day = day(for: date)
        if !clearedDays.contains(day.date) {
            clearedDays.insert(day.date)
            for track in day.tracks ?? [] where track.source == .googleTimeline {
                modelContext.delete(track)
            }
            for visit in day.visits ?? [] where !visit.isWaypoint {
                modelContext.delete(visit)
            }
        }
        return day
    }

    private func saveIfNeeded() throws {
        pending += 1
        if pending >= 500 {
            try modelContext.save()
            pending = 0
        }
    }

    private func finish() throws {
        try modelContext.save()
        for date in touchedDays {
            dayCache[date]?.recalculateDistance()
        }
        try modelContext.save()
        pending = 0
    }

    private static func visitName(for semanticType: String?) -> String? {
        switch semanticType?.uppercased() {
        case "HOME", "INFERRED_HOME": String(localized: "Zuhause")
        case "WORK", "INFERRED_WORK": String(localized: "Arbeit")
        default: nil
        }
    }
}
