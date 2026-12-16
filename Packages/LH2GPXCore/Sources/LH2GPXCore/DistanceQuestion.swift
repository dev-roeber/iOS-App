import Foundation

/// Only answer unqualified distance questions. Transport, place and comparison
/// questions still require tools. The end of the range is exclusive.
public enum DistanceQuestion {
    public static func range(_ text: String, followUp: Bool = false,
                             now: Date = .now, calendar: Calendar = .current) -> Range<Date>? {
        let q = text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        let leads = ["wie weit war ich ", "wie weit bin ich ", "wie viele kilometer war ich ",
                     "wie viele kilometer bin ich ", "wie viel km war ich ", "gesamtstrecke ",
                     "how far did i travel ", "how far have i travelled ", "how far have i traveled ",
                     "total distance "]
        var period = q
        if let lead = leads.first(where: { q.hasPrefix($0) }) {
            period = String(q.dropFirst(lead.count))
            if period.hasSuffix(" unterwegs") { period.removeLast(" unterwegs".count) }
        } else if followUp {
            for suffix in [" und nicht heute", " nicht heute", " not today"] where period.hasSuffix(suffix) {
                period.removeLast(suffix.count)
            }
        } else { return nil }

        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        let component: Calendar.Component
        let previous: Bool
        switch period {
        case "heute", "today": return today..<tomorrow
        case "gestern", "yesterday": component = .day; previous = true
        case "diese woche", "in dieser woche", "this week": component = .weekOfYear; previous = false
        case "letzte woche", "last week": component = .weekOfYear; previous = true
        case "diesen monat", "in diesem monat", "dieser monat", "this month": component = .month; previous = false
        case "letzten monat", "last month": component = .month; previous = true
        case "dieses jahr", "in diesem jahr", "this year": component = .year; previous = false
        case "letztes jahr", "last year": component = .year; previous = true
        default: return nil
        }
        guard let start = calendar.dateInterval(of: component, for: today)?.start else { return nil }
        if previous {
            guard let prior = calendar.date(byAdding: component, value: -1, to: start) else { return nil }
            return prior..<start
        }
        return start..<tomorrow
    }

    public static func dateStyle(in zone: TimeZone) -> Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(timeZone: zone).year().month().day()
    }
}
