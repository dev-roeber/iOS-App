import Foundation

public enum HistoryQuestion: Equatable, Sendable {
    case months(previous: Range<Date>, current: Range<Date>)
    case topDays
    case lastLake
    case location(Date)

    public static func parse(_ text: String, now: Date = .now, calendar: Calendar = .current) -> Self? {
        let q = text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        switch q {
        case "vergleiche diesen und letzten monat", "vergleiche diesen und den letzten monat",
             "vergleiche diesen monat mit dem letzten monat", "compare this month with last month",
             "compare this and last month", "compare this month to last month":
            guard let start = calendar.dateInterval(of: .month, for: now)?.start,
                  let prior = calendar.date(byAdding: .month, value: -1, to: start),
                  let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
            return .months(previous: prior..<start, current: start..<end)
        case "an welchen tagen war ich am meisten unterwegs", "on which days did i travel the most":
            return .topDays
        case "wann war ich zuletzt am see", "when was i last at the lake":
            return .lastLake
        case "wo war ich heute vor einer woche um diese uhrzeit", "wo war ich vor einer woche um diese uhrzeit",
             "wo war ich vor einer woche um diese zeit", "where was i this time last week",
             "where was i a week ago at this time":
            return calendar.date(byAdding: .day, value: -7, to: now).map(Self.location)
        default: return nil
        }
    }

    public static func lakeName(_ name: String) -> Bool {
        let words = name.lowercased().split { !$0.isLetter }
        return words.contains { $0 == "lake" || $0 == "see" || ($0.hasSuffix("see") && !$0.hasSuffix("chaussee")) }
    }

    public static func closest(_ points: [TrackPoint], to date: Date, current: TrackPoint? = nil) -> TrackPoint? {
        var match = current
        var limit = current?.timestamp.map { abs($0.timeIntervalSince(date)) } ?? 300
        for point in points where point.isValid {
            guard let time = point.timestamp else { continue }
            let delta = abs(time.timeIntervalSince(date))
            if delta <= limit { match = point; limit = delta }
        }
        return match
    }
}
