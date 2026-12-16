import Foundation

/// Auswertungen über Tage für die Statistik und für Apple Intelligence.
public struct StatsRollup: Sendable {
    public struct MonthValue: Identifiable, Sendable {
        public var month: Date
        public var meters: Double
        public var id: Date { month }
    }

    public struct HistoryMonth: Identifiable, Sendable {
        public let month: Date
        public let meters: Double
        public let recordedDays: Int
        public let movingDays: Int
        public let cumulativeMeters: Double
        public var id: Date { month }
    }

    /// Only recorded months; repeated observations of a day count once.
    public var historyMonths: [HistoryMonth] {
        var groups: [Date: (meters: Double, days: Int, moving: Int)] = [:]
        for day in days {
            guard let month = calendar.dateInterval(of: .month, for: day.date)?.start else { continue }
            groups[month, default: (0, 0, 0)].meters += day.distanceMeters
            groups[month, default: (0, 0, 0)].days += 1
            if day.distanceMeters > 0 { groups[month, default: (0, 0, 0)].moving += 1 }
        }
        var cumulative = 0.0
        return groups.keys.sorted().compactMap { month in
            guard let group = groups[month] else { return nil }
            cumulative += group.meters
            return HistoryMonth(month: month, meters: group.meters, recordedDays: group.days,
                                movingDays: group.moving, cumulativeMeters: cumulative)
        }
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

    private let calendar: Calendar
    private var indices: [Date: Int] = [:]
    public private(set) var invalidDistances = 0
    public private(set) var validDistances = 0
    public var measuredMeters: Double? { validDistances == 0 ? nil : totalMeters }

    public init(calendar: Calendar = .current) { self.calendar = calendar }
    public private(set) var days: [Row] = []
    public private(set) var totalMeters = 0.0
    public private(set) var visitCount = 0
    public private(set) var longestDay: Row?
    private var totals: [String: Double] = [:]
    private var counts: [String: Int] = [:]
    public var averageMeters: Double { days.isEmpty ? 0 : totalMeters / Double(days.count) }

    public mutating func addDay(date: Date, meters: Double) {
        let key = calendar.startOfDay(for: date)
        let previous = indices[key].map { days[$0].distanceMeters } ?? 0
        let valid = meters.isFinite && meters >= 0 && (totalMeters + meters).isFinite
        if valid {
            validDistances += 1
            totalMeters += meters
        } else {
            invalidDistances += 1
        }
        let row = Row(date: key, distanceMeters: previous + (valid ? meters : 0))
        if let index = indices[key] {
            days[index] = row
        } else {
            indices[key] = days.count
            days.append(row)
        }
        if valid && row.distanceMeters > (longestDay?.distanceMeters ?? -1) { longestDay = row }
    }

    public mutating func addVisit(name: String?, isWaypoint: Bool = false) {
        guard !isWaypoint else { return }
        visitCount += 1
        guard let label = name?.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "),
              !label.isEmpty else { return }
        counts[label, default: 0] += 1
    }

    public mutating func addActivity(name: String, meters: Double) {
        guard meters > 0, meters.isFinite else { return }
        let sum = (totals[name] ?? 0) + meters
        if sum.isFinite { totals[name] = sum }
    }

    /// Strecke pro Monat für die letzten `count` Monate (auch leere Monate).
    public func months(count: Int = 12, until end: Date = .now) -> [MonthValue] {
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

    /// Same month/day cutoff (not ordinal day) for the running year's previous
    /// year comparison. Clamp leap day to February 28 in non-leap years.
    public func priorYearMeters(comparedTo year: Int, now: Date = .now) -> Double {
        let previous = year - 1
        guard calendar.component(.year, from: now) == year else {
            return total(year: previous, untilDayOfYear: 366)
        }
        let components = calendar.dateComponents([.month, .day], from: now)
        guard let month = components.month, let day = components.day,
              let start = calendar.date(from: DateComponents(year: previous, month: month, day: 1)),
              let range = calendar.range(of: .day, in: .month, for: start),
              let cutoff = calendar.date(byAdding: .day, value: min(day, range.count) - 1, to: start),
              let limit = calendar.ordinality(of: .day, in: .year, for: cutoff) else { return 0 }
        return total(year: previous, untilDayOfYear: limit)
    }

    /// Strecke eines Jahres bis zum gleichen Kalendertag wie heute.
    public func total(year: Int, untilDayOfYear limit: Int) -> Double {
        return days
            .filter { calendar.component(.year, from: $0.date) == year && (calendar.ordinality(of: .day, in: .year, for: $0.date) ?? 0) <= limit }
            .reduce(0) { $0 + $1.distanceMeters }
    }
}
