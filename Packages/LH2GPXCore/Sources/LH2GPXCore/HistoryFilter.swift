import Foundation

/// Calendar predicates are applied to the stored day, activity predicates to tracks.
public struct HistoryFilter: Sendable, Hashable {
    public var interval: Range<Date>
    public var weekends: Bool
    public var cycling: Bool

    public init(interval: Range<Date>, weekends: Bool = false, cycling: Bool = false) {
        self.interval = interval
        self.weekends = weekends
        self.cycling = cycling
    }

    public func includes(_ date: Date, calendar: Calendar = .current) -> Bool {
        interval.contains(date) && (!weekends || calendar.isDateInWeekend(date))
    }

    public func matches(activity: String?) -> Bool {
        !cycling || ["cycling", "on_bicycle"].contains(activity?.lowercased() ?? "")
    }

    public static func parse(_ question: String, previous: Self?, now: Date = .now,
                             calendar: Calendar = .current) -> Self? {
        let q = LocalQuery.normalized(question)
        if var result = previous {
            switch q {
            case "nur wochenenden", "davon nur die wochenenden", "nur am wochenende", "weekends only":
                result.weekends = true
            case "nur fahrradfahrten", "zeige ausschließlich fahrradfahrten", "nur mit dem rad", "cycling only":
                result.cycling = true
            case "alle tage", "all days": result.weekends = false
            case "alle verkehrsmittel", "all activities": result.cycling = false
            case "und wie weit", "and how far": guard result.cycling || result.weekends else { return nil }
            default:
                if result.cycling || result.weekends, let prefix = ["und ", "and "].first(where: { q.hasPrefix($0) }),
                   let range = LocalQuery.dates(String(q.dropFirst(prefix.count)), now: now, calendar: calendar) {
                    result.interval = range
                } else { return nil }
            }
            return result
        }
        for lead in ["zeige fahrradfahrten ", "show bike rides ", "zeige fahrradfahrten an wochenenden ", "show weekend bike rides "] where q.hasPrefix(lead) {
            if let range = LocalQuery.dates(String(q.dropFirst(lead.count)), now: now, calendar: calendar) {
                return Self(interval: range, weekends: lead.contains("wochenenden") || lead.contains("weekend"), cycling: true)
            }
        }
        return nil
    }
}
