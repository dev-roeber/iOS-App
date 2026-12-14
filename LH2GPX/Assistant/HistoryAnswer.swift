import Foundation
import LH2GPXCore
import SwiftData

/// Structured answers for the built-in prompts. No generated dates or metrics.
nonisolated enum HistoryAnswer {
    @concurrent
    static func read(_ query: HistoryQuestion, container: ModelContainer) async throws -> String {
        let context = ModelContext(container)
        let de = Locale.current.language.languageCode == .german
        let empty = String(localized: "In diesem Zeitraum gibt es keine Daten.")
        switch query {
        case .months(let previous, let current):
            func summary(_ range: Range<Date>) throws -> String {
                let start = range.lowerBound, end = range.upperBound
                let days = try context.fetch(FetchDescriptor<Day>(predicate: #Predicate {
                    $0.date >= start && $0.date < end
                }))
                let last = Calendar.current.date(byAdding: .day, value: -1, to: end) ?? start
                let label = start.formatted(date: .abbreviated, time: .omitted) + " – " + last.formatted(date: .abbreviated, time: .omitted)
                guard !days.isEmpty else { return label + "\n" + empty }
                let meters = days.reduce(0.0) { $0 + ($1.distanceMeters.isFinite ? max(0, $1.distanceMeters) : 0) }
                let count = Set(days.map { Calendar.current.startOfDay(for: $0.date) }).count
                let visits = days.reduce(0) { $0 + ($1.visits ?? []).filter { !$0.isWaypoint }.count }
                let details = de ? "Tage mit Daten: \(count) · Aufenthalte: \(visits)" : "Days with data: \(count) · Visits: \(visits)"
                return label + "\n" + Formatting.distance(meters) + " · " + details
            }
            return try summary(current) + "\n\n" + summary(previous)
        case .topDays:
            var totals: [Date: Double] = [:]
            let calendar = Calendar.current
            try context.enumerate(FetchDescriptor<Day>(), batchSize: 128) { day in
                guard day.distanceMeters.isFinite, day.distanceMeters > 0 else { return }
                totals[calendar.startOfDay(for: day.date), default: 0] += day.distanceMeters
            }
            guard !totals.isEmpty else { return empty }
            let top = totals.sorted { a, b in a.value == b.value ? a.key > b.key : a.value > b.value }.prefix(5)
            let heading = de ? "Längste Tagesstrecken aller Jahre" : "Longest daily distances across all years"
            return heading + "\n" + top.map { date, distance in
                date.formatted(date: .abbreviated, time: .omitted) + " · " + Formatting.distance(distance)
            }.joined(separator: "\n")
        case .lastLake:
            var latest: (Date, String)?
            try context.enumerate(FetchDescriptor<Visit>(), batchSize: 128) { visit in
                guard !visit.isWaypoint, let time = visit.startDate, time > (latest?.0 ?? .distantPast),
                      let name = visit.name, HistoryQuestion.lakeName(name) else { return }
                latest = (time, name)
            }
            guard let latest else {
                return de ? "Kein Aufenthalt mit einem passenden Seenamen gespeichert. Ohne Ortsnamen kann ich einen See nicht sicher erkennen." : "No recorded visit matches a lake name. Unnamed locations cannot be identified as lakes."
            }
            let prefix = de ? "Letzter möglicher Treffer nach Ortsname" : "Last possible match by place name"
            return prefix + "\n" + latest.1 + " · " + latest.0.formatted(date: .abbreviated, time: .shortened)
        case .location(let target):
            let time = target.formatted(date: .abbreviated, time: .shortened)
            let future = Date.distantFuture, past = Date.distantPast
            let visits = try context.fetch(FetchDescriptor<Visit>(predicate: #Predicate {
                ($0.startDate ?? future) <= target && ($0.endDate ?? past) > target
            })).filter { !$0.isWaypoint }
            if visits.count == 1, let visit = visits.first {
                let label = visit.name ?? (de ? "Aufenthalt ohne Ortsnamen" : "Unnamed stay")
                return time + " · " + label
            }
            let from = target.addingTimeInterval(-300), to = target.addingTimeInterval(300)
            let tracks = try context.fetch(FetchDescriptor<Track>(predicate: #Predicate {
                ($0.startDate ?? future) <= to && ($0.endDate ?? past) >= from
            }))
            var nearest: TrackPoint?
            for track in tracks where !track.isGoogleActivity {
                nearest = HistoryQuestion.closest(track.points, to: target, current: nearest)
            }
            guard let point = nearest, let stamp = point.timestamp else {
                return time + " · " + (de ? "Kein eindeutiger Aufenthalt und kein GPS-Punkt innerhalb von fünf Minuten." : "No unique stay or GPS sample within five minutes.")
            }
            let prefix = de ? "Nächste Messung" : "Nearest sample"
            return time + "\n" + prefix + " · " + stamp.formatted(date: .abbreviated, time: .shortened)
                + "\n" + String(format: "%.5f, %.5f", point.latitude, point.longitude)
        }
    }
}
