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
                let result = try StatsRollup.history(context, range: range, visits: true)
                let last = Calendar.current.date(byAdding: .day, value: -1, to: end) ?? start
                let label = start.formatted(date: .abbreviated, time: .omitted) + " – " + last.formatted(date: .abbreviated, time: .omitted)
                guard !result.days.isEmpty else { return label + "\n" + empty }
                let count = result.days.count
                let visits = result.visitCount
                let details = de ? "Tage mit Daten: \(count) · Aufenthalte: \(visits)" : "Days with data: \(count) · Visits: \(visits)"
                return label + "\n" + (result.measuredMeters.map { Formatting.distance($0) } ?? "—") + " · " + details
            }
            return try summary(current) + "\n\n" + summary(previous)
        case .topDays:
            let result = try StatsRollup.history(context, range: Date.distantPast..<Date.distantFuture, visits: false)
            let top = result.days.filter { $0.distanceMeters > 0 }.sorted { a, b in
                a.distanceMeters == b.distanceMeters ? a.date > b.date : a.distanceMeters > b.distanceMeters
            }.prefix(5)
            guard !top.isEmpty else { return empty }
            let heading = de ? "Längste Tagesstrecken aller Jahre" : "Longest daily distances across all years"
            return heading + "\n" + top.map { row in
                row.date.formatted(date: .abbreviated, time: .omitted) + " · " + Formatting.distance(row.distanceMeters)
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

extension HistoryAnswer {
    @concurrent
    static func visits(_ request: VisitIndex.Request, container: ModelContainer) async throws -> String {
        let context = ModelContext(container)
        let de = Locale.current.language.languageCode == .german
        var index = VisitIndex()
        try context.enumerate(FetchDescriptor<Visit>(), batchSize: 128) { visit in
            try Task.checkCancellation()
            guard !visit.isWaypoint, let date = visit.startDate else { return }
            index.add(id: visit.placeID, name: visit.name, date: date,
                      point: TrackPoint(latitude: visit.latitude, longitude: visit.longitude))
        }
        try Task.checkCancellation()
        switch index.search(request) {
        case .missing:
            return de ? "Kein Ort mit diesem exakten Namen, gültigen Koordinaten und Orts-ID gefunden." :
                        "No exact saved name with valid coordinates and a place ID."
        case .ambiguous:
            return de ? "Mehrere Orte heißen so. Welchen Ort meinst du? Bitte nenne einen eindeutigen gespeicherten Namen." :
                        "Several places share that name. Please specify a unique saved name."
        case let .found(count, first, last):
            let basis: String
            if let meters = request.radius {
                basis = String(meters) + (de ? " m um den letzten Besuchspunkt, alle Orts-IDs und namenlosen Aufenthalte" :
                                               " m around the latest visit point, including unnamed stays")
            } else {
                basis = de ? "Gleiche Orts-ID" : "Same place ID"
            }
            let dates = first.formatted(date: .abbreviated, time: .shortened) + " – " + last.formatted(date: .abbreviated, time: .shortened)
            return basis + "\n" + (de ? "Erfasste Aufenthalte: " : "Recorded visits: ") + String(count) + "\n" + dates
        }
    }
}
