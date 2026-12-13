import Foundation

/// Auswertungen über Tage für die Statistik und für Apple Intelligence.
struct StatsModel {
    struct MonthValue: Identifiable {
        var month: Date
        var meters: Double
        var id: Date { month }
    }

    struct ActivityValue: Identifiable {
        var name: String
        var symbol: String
        var meters: Double
        var id: String { name }
    }

    struct WeekdayValue: Identifiable {
        var weekday: Int
        var label: String
        var averageMeters: Double
        var id: Int { weekday }
    }

    struct PlaceValue: Identifiable {
        var name: String
        var count: Int
        var id: String { name }
    }

    let days: [Day]

    var totalMeters: Double { days.reduce(0) { $0 + $1.distanceMeters } }
    var visitCount: Int { days.reduce(0) { $0 + ($1.visits?.count ?? 0) } }
    var longestDay: Day? { days.max { $0.distanceMeters < $1.distanceMeters } }
    var averageMeters: Double { days.isEmpty ? 0 : totalMeters / Double(days.count) }

    var longestTrack: Track? {
        days.flatMap(\.displayTracks).max { $0.distanceMeters < $1.distanceMeters }
    }

    /// Strecke pro Monat für die letzten `count` Monate (auch leere Monate).
    func months(count: Int = 12, until end: Date = .now) -> [MonthValue] {
        let calendar = Calendar.current
        guard let current = calendar.dateInterval(of: .month, for: end)?.start else { return [] }
        var totals: [Date: Double] = [:]
        for day in days {
            if let month = calendar.dateInterval(of: .month, for: day.date)?.start {
                totals[month, default: 0] += day.distanceMeters
            }
        }
        return (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .month, value: -offset, to: current).map { MonthValue(month: $0, meters: totals[$0] ?? 0) }
        }
    }

    /// Strecke nach Fortbewegungsart. Google-Pfade ohne Aktivität zählen nicht doppelt.
    var activities: [ActivityValue] {
        var totals: [String: (symbol: String, meters: Double)] = [:]
        for track in days.flatMap({ $0.tracks ?? [] }) {
            let name: String
            let symbol: String
            switch track.source {
            case .googleTimeline:
                guard track.activityType != nil else { continue }
                name = ActivityName.display(for: track.activityType)
                symbol = ActivityName.symbol(for: track.activityType)
            case .recording:
                name = String(localized: "Eigene Aufnahmen")
                symbol = "record.circle"
            case .gpxImport:
                name = String(localized: "GPX-Import")
                symbol = "doc"
            }
            totals[name, default: (symbol, 0)].meters += track.distanceMeters
        }
        return totals.map { ActivityValue(name: $0.key, symbol: $0.value.symbol, meters: $0.value.meters) }
            .filter { $0.meters > 0 }
            .sorted { $0.meters > $1.meters }
    }

    /// Durchschnittliche Strecke je Wochentag (nur Tage mit Daten).
    var weekdays: [WeekdayValue] {
        let calendar = Calendar.current
        var sums: [Int: (meters: Double, count: Int)] = [:]
        for day in days {
            let weekday = calendar.component(.weekday, from: day.date)
            sums[weekday, default: (0, 0)].meters += day.distanceMeters
            sums[weekday, default: (0, 0)].count += 1
        }
        let symbols = calendar.shortWeekdaySymbols
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        return order.map { weekday in
            let sum = sums[weekday]
            return WeekdayValue(
                weekday: weekday,
                label: symbols[weekday - 1],
                averageMeters: sum.map { $0.meters / Double($0.count) } ?? 0
            )
        }
    }

    /// Längste Serie aufeinanderfolgender Tage mit Daten, und die aktuelle Serie.
    var streaks: (longest: Int, current: Int) {
        let calendar = Calendar.current
        let dates = Set(days.map { calendar.startOfDay(for: $0.date) }).sorted()
        var longest = 0, run = 0
        var previous: Date?
        for date in dates {
            if let previous, calendar.dateComponents([.day], from: previous, to: date).day == 1 {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = date
        }
        var current = 0
        var cursor = calendar.startOfDay(for: .now)
        let set = Set(dates)
        if !set.contains(cursor), let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) {
            cursor = yesterday
        }
        while set.contains(cursor) {
            current += 1
            guard let previousDay = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previousDay
        }
        return (longest, current)
    }

    /// Häufigste benannte Orte.
    func topPlaces(limit: Int = 5) -> [PlaceValue] {
        var counts: [String: Int] = [:]
        for visit in days.flatMap({ $0.visits ?? [] }) {
            if let name = visit.name, !name.isEmpty, !visit.isWaypoint { counts[name, default: 0] += 1 }
        }
        return counts.map { PlaceValue(name: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count }
            .prefix(limit)
            .map { $0 }
    }

    struct CumulativeValue: Identifiable {
        var year: Int
        var dayOfYear: Int
        var meters: Double
        var id: String { "\(year)-\(dayOfYear)" }
    }

    /// Aufsummierte Strecke über das Jahr, in Wochenschritten, für den Vergleich mit dem Vorjahr.
    /// Das laufende Jahr endet am heutigen Tag.
    func cumulative(year: Int, now: Date = .now) -> [CumulativeValue] {
        let calendar = Calendar.current
        var perDay: [Int: Double] = [:]
        for day in days where calendar.component(.year, from: day.date) == year {
            perDay[calendar.ordinality(of: .day, in: .year, for: day.date) ?? 1, default: 0] += day.distanceMeters
        }
        let isCurrent = calendar.component(.year, from: now) == year
        let lastDay = isCurrent ? (calendar.ordinality(of: .day, in: .year, for: now) ?? 365) : 365
        var total = 0.0
        var values: [CumulativeValue] = []
        for dayOfYear in 1...max(1, lastDay) {
            total += perDay[dayOfYear] ?? 0
            if dayOfYear % 7 == 0 || dayOfYear == lastDay {
                values.append(CumulativeValue(year: year, dayOfYear: dayOfYear, meters: total))
            }
        }
        return values
    }

    /// Strecke eines Jahres bis zum gleichen Kalendertag wie heute.
    func total(year: Int, untilDayOfYear limit: Int) -> Double {
        let calendar = Calendar.current
        return days
            .filter { calendar.component(.year, from: $0.date) == year && (calendar.ordinality(of: .day, in: .year, for: $0.date) ?? 0) <= limit }
            .reduce(0) { $0 + $1.distanceMeters }
    }
}
