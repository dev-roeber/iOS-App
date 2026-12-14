import Foundation

/// Auswertungen über Tage für die Statistik und für Apple Intelligence.
public struct StatsRollup: Sendable {
    public struct MonthValue: Identifiable, Sendable {
        public var month: Date
        public var meters: Double
        public var id: Date { month }
    }

    public struct ActivityValue: Identifiable, Sendable {
        public var name: String
        public var meters: Double
        public var id: String { name }
    }

    public struct WeekdayValue: Identifiable, Sendable {
        public var weekday: Int
        public var label: String
        public var averageMeters: Double
        public var id: Int { weekday }
    }

    public struct PlaceValue: Identifiable, Sendable {
        public var name: String
        public var count: Int
        public var id: String { name }
    }

    public struct Row: Sendable {
        public let date: Date
        public let distanceMeters: Double
    }

    public init() {}
    public private(set) var days: [Row] = []
    public private(set) var totalMeters = 0.0
    public private(set) var visitCount = 0
    public private(set) var longestDay: Row?
    private var totals: [String: Double] = [:]
    private var counts: [String: Int] = [:]
    public var averageMeters: Double { days.isEmpty ? 0 : totalMeters / Double(days.count) }

    public mutating func addDay(date: Date, meters: Double) {
        let row = Row(date: date, distanceMeters: meters.isFinite ? max(0, meters) : 0)
        days.append(row)
        if (totalMeters + row.distanceMeters).isFinite { totalMeters += row.distanceMeters }
        if row.distanceMeters > (longestDay?.distanceMeters ?? -1) { longestDay = row }
    }

    public mutating func addVisit(name: String?) {
        visitCount += 1
        if let name, !name.isEmpty { counts[name, default: 0] += 1 }
    }

    public mutating func addActivity(name: String, meters: Double) {
        guard meters > 0, meters.isFinite else { return }
        let sum = (totals[name] ?? 0) + meters
        if sum.isFinite { totals[name] = sum }
    }

    /// Strecke pro Monat für die letzten `count` Monate (auch leere Monate).
    public func months(count: Int = 12, until end: Date = .now) -> [MonthValue] {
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
    public var activities: [ActivityValue] {
        totals.map { ActivityValue(name: $0.key, meters: $0.value) }
            .sorted { $0.meters == $1.meters ? $0.name < $1.name : $0.meters > $1.meters }
    }

    /// Durchschnittliche Strecke je Wochentag (nur Tage mit Daten).
    public var weekdays: [WeekdayValue] {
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
    public var streaks: (longest: Int, current: Int) {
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
    public func topPlaces(limit: Int = 5) -> [PlaceValue] {
        let values: [PlaceValue] = counts.map { PlaceValue(name: $0.key, count: $0.value) }
        return values
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
            .prefix(limit)
            .map { $0 }
    }

    public struct CumulativeValue: Identifiable, Sendable {
        public var year: Int
        public var dayOfYear: Int
        public var meters: Double
        public var id: String { "\(year)-\(dayOfYear)" }
    }

    /// Aufsummierte Strecke über das Jahr, in Wochenschritten, für den Vergleich mit dem Vorjahr.
    /// Das laufende Jahr endet am heutigen Tag.
    public func cumulative(year: Int, now: Date = .now) -> [CumulativeValue] {
        let calendar = Calendar.current
        var perDay: [Int: Double] = [:]
        for day in days where calendar.component(.year, from: day.date) == year {
            perDay[calendar.ordinality(of: .day, in: .year, for: day.date) ?? 1, default: 0] += day.distanceMeters
        }
        let isCurrent = calendar.component(.year, from: now) == year
        let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1))
        let length = yearStart.flatMap { calendar.range(of: .day, in: .year, for: $0)?.count } ?? 365
        let lastDay = isCurrent ? (calendar.ordinality(of: .day, in: .year, for: now) ?? length) : length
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
    public func total(year: Int, untilDayOfYear limit: Int) -> Double {
        let calendar = Calendar.current
        return days
            .filter { calendar.component(.year, from: $0.date) == year && (calendar.ordinality(of: .day, in: .year, for: $0.date) ?? 0) <= limit }
            .reduce(0) { $0 + $1.distanceMeters }
    }
}
