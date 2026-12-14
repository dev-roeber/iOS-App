import LH2GPXCore
import Foundation
import FoundationModels
import SwiftData

/// Werkzeuge für den Assistenten „Frag deine Wege“. Das Sprachmodell ruft sie selbst auf,
/// sie suchen und rechnen direkt in den eigenen Daten. Ausgaben bleiben kurz, weil das
/// On-Device-Modell nur ein kleines Kontextfenster hat.
nonisolated enum AssistantData {
    static var dateStyle: Date.ISO8601FormatStyle { DistanceQuestion.dateStyle(in: .current) }

    static func parse(_ text: String) -> Date? {
        try? dateStyle.parse(text.trimmingCharacters(in: .whitespaces))
    }

    static func iso(_ date: Date) -> String {
        date.formatted(dateStyle)
    }

    /// Zeitraum aus zwei Datumsangaben; ohne Angaben alle Daten.
    static func interval(start: String, end: String) -> DateInterval {
        let calendar = Calendar.current
        let first = parse(start).map { calendar.startOfDay(for: $0) } ?? .distantPast
        let last = parse(end).flatMap { calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: $0)) } ?? .distantFuture
        return DateInterval(start: min(first, last), end: max(first, last))
    }

    @MainActor
    static func days(in interval: DateInterval) -> [Day] {
        let start = interval.start, end = interval.end
        let descriptor = FetchDescriptor<Day>(
            predicate: #Predicate { $0.date >= start && $0.date < end },
            sortBy: [SortDescriptor(\.date)]
        )
        return (try? DataStore.shared.mainContext.fetch(descriptor)) ?? []
    }

    @MainActor
    static func line(for day: Day) -> String {
        var parts = [iso(day.date), Formatting.distance(day.distanceMeters)]
        if let title = day.aiTitle { parts.append("„\(title)“") }
        let activities = Set((day.tracks ?? []).compactMap(\.activityType)).map { ActivityName.display(for: $0) }
        if !activities.isEmpty { parts.append(activities.sorted().joined(separator: "/")) }
        let places = Array(Set((day.visits ?? []).compactMap(\.name))).sorted().prefix(4)
        if !places.isEmpty { parts.append("Orte: " + places.joined(separator: ", ")) }
        if let max = day.temperatureMax { parts.append("bis \(Formatting.temperature(max))") }
        return parts.joined(separator: " · ")
    }
}

/// Listet Tage in einem Zeitraum mit Strecke, Aktivitäten, Orten und Wetter.
nonisolated struct DaysTool: Tool {
    let name = "listDays"
    let description = "Listet die Tage in einem Zeitraum mit Strecke, Fortbewegung, Orten und Temperatur."

    @Generable
    struct Arguments {
        @Guide(description: "Erster Tag als JJJJ-MM-TT")
        var startDate: String
        @Guide(description: "Letzter Tag als JJJJ-MM-TT")
        var endDate: String
        @Guide(description: "Sortierung: date oder distance")
        var sortBy: String
    }

    func call(arguments: Arguments) async throws -> String {
        await MainActor.run {
            var days = AssistantData.days(in: AssistantData.interval(start: arguments.startDate, end: arguments.endDate))
            guard !days.isEmpty else { return "Keine Tage mit Daten in diesem Zeitraum." }
            if arguments.sortBy == "distance" { days.sort { $0.distanceMeters > $1.distanceMeters } }
            let shown = days.prefix(15).map(AssistantData.line(for:))
            let more = days.count > 15 ? "\n… und \(days.count - 15) weitere Tage" : ""
            return "\(days.count) Tage:\n" + shown.joined(separator: "\n") + more
        }
    }
}

/// Summen und Rekorde für einen Zeitraum.
nonisolated struct TotalsTool: Tool {
    let name = "totals"
    let description = "Rechnet Summen für einen Zeitraum: Gesamtstrecke, Tage, Strecke je Fortbewegungsart, häufigste Orte, aktivster Tag."

    @Generable
    struct Arguments {
        @Guide(description: "Erster Tag als JJJJ-MM-TT, leer für alle Daten")
        var startDate: String
        @Guide(description: "Letzter Tag als JJJJ-MM-TT, leer für alle Daten")
        var endDate: String
    }

    func call(arguments: Arguments) async throws -> String {
        await MainActor.run {
            let days = AssistantData.days(in: AssistantData.interval(start: arguments.startDate, end: arguments.endDate))
            guard !days.isEmpty else { return "Keine Daten in diesem Zeitraum." }
            return ReviewService.facts(days: days, label: "\(AssistantData.iso(days.first!.date)) bis \(AssistantData.iso(days.last!.date))")
        }
    }
}

/// Sucht Tage, an denen ein Ort besucht wurde oder ein Weg so heißt.
nonisolated struct PlaceTool: Tool {
    let name = "findPlace"
    let description = "Findet die Tage, an denen ein Ort besucht wurde, mit erstem und letztem Besuch und Anzahl."

    @Generable
    struct Arguments {
        @Guide(description: "Ortsname oder Teil davon, z. B. Ammersee")
        var place: String
    }

    func call(arguments: Arguments) async throws -> String {
        await MainActor.run {
            let query = arguments.place.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { return "Kein Ort angegeben." }
            let all = AssistantData.days(in: DateInterval(start: .distantPast, end: .distantFuture))
            let matches = all.filter { $0.mentions(query) || ($0.aiTitle?.localizedStandardContains(query) ?? false) }
            guard let first = matches.first, let last = matches.last else { return "Keine Besuche bei „\(query)“ gefunden." }
            let recent = matches.suffix(8).reversed().map(AssistantData.line(for:))
            return """
                „\(query)“: an \(matches.count) Tagen, zuerst am \(AssistantData.iso(first.date)), zuletzt am \(AssistantData.iso(last.date)).
                Letzte Tage:
                \(recent.joined(separator: "\n"))
                """
        }
    }
}

/// Längste Wege eines Zeitraums, optional nach Fortbewegungsart.
nonisolated struct LongestTracksTool: Tool {
    let name = "longestTracks"
    let description = "Findet die längsten einzelnen Wege in einem Zeitraum, optional nur eine Fortbewegungsart wie Rad, zu Fuß oder Auto."

    @Generable
    struct Arguments {
        @Guide(description: "Erster Tag als JJJJ-MM-TT, leer für alle Daten")
        var startDate: String
        @Guide(description: "Letzter Tag als JJJJ-MM-TT, leer für alle Daten")
        var endDate: String
        @Guide(description: "Fortbewegungsart auf Deutsch, z. B. Rad, zu Fuß, Auto, Zug; leer für alle")
        var activity: String
    }

    func call(arguments: Arguments) async throws -> String {
        await MainActor.run {
            let days = AssistantData.days(in: AssistantData.interval(start: arguments.startDate, end: arguments.endDate))
            let wanted = arguments.activity.trimmingCharacters(in: .whitespaces)
            var tracks = days.flatMap { $0.tracks ?? [] }.filter { $0.isGoogleActivity || $0.source != .googleTimeline }
            if !wanted.isEmpty {
                tracks = tracks.filter { ActivityName.display(for: $0.activityType).localizedStandardContains(wanted) }
            }
            tracks.sort { $0.distanceMeters > $1.distanceMeters }
            guard !tracks.isEmpty else { return "Keine passenden Wege gefunden." }
            return tracks.prefix(5).map { track in
                var parts = [track.startDate.map(AssistantData.iso) ?? "?", Formatting.distance(track.distanceMeters), track.displayName]
                if let duration = Formatting.duration(from: track.startDate, to: track.endDate) { parts.append(duration) }
                return parts.joined(separator: " · ")
            }.joined(separator: "\n")
        }
    }
}
