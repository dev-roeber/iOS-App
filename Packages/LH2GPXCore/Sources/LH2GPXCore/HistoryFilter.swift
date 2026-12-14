import Foundation

/// Calendar predicates are applied to the stored day, activity predicates to tracks.
public struct HistoryFilter: Sendable, Hashable {
    public var interval: Range<Date>
    public var weekends: Bool
    public var activity: Mobility?
    public var cycling: Bool {
        get { activity == .bicycle }
        set { if newValue { activity = .bicycle } else if activity == .bicycle { activity = nil } }
    }

    public init(interval: Range<Date>, weekends: Bool = false, cycling: Bool = false, activity: Mobility? = nil) {
        self.interval = interval
        self.weekends = weekends
        self.activity = activity ?? (cycling ? .bicycle : nil)
    }

    public func includes(_ date: Date, calendar: Calendar = .current) -> Bool {
        interval.contains(date) && (!weekends || calendar.isDateInWeekend(date))
    }

    public func matches(activity: String?) -> Bool {
        self.activity == nil || Mobility(activity) == self.activity
    }

    public static func parse(_ question: String, previous: Self?, now: Date = .now,
                             calendar: Calendar = .current) -> Self? {
        guard LocalQuery.accepts(question) else { return nil }
        let q = LocalQuery.normalized(question)
        // Explicit new scoped query, independent of the preceding conversation.
        let prefixes = ["zeige mir ", "zeige ", "show me ", "show "]
        if let lead = prefixes.first(where:q.hasPrefix) {
            let body = String(q.dropFirst(lead.count))
            let words = body.split(separator:" ").map(String.init)
            if words.count >= 2 {
                for split in stride(from:words.count-1,through:1,by:-1) {
                    var name = words.prefix(split).joined(separator:" ")
                    var weekends = false
                    for suffix in [" an wochenenden"," on weekends"," am wochenende"] where name.hasSuffix(suffix) {
                        name.removeLast(suffix.count); weekends = true; break
                    }
                    if name.hasPrefix("weekend ") { name.removeFirst(8); weekends = true }
                    guard let activity = Mobility.request("show " + name),
                          let range = LocalQuery.dates(words.dropFirst(split).joined(separator:" "),now:now,calendar:calendar) else { continue }
                    return Self(interval:range,weekends:weekends,activity:activity)
                }
            }
        }
        guard var result = previous else { return nil }
        switch q {
        case "nur wochenenden", "davon nur die wochenenden", "nur am wochenende", "weekends only", "only weekends":
            result.weekends = true
        case "nur mit dem rad": result.activity = .bicycle
        case "alle tage", "all days": result.weekends = false
        case "alle verkehrsmittel", "all activities": result.activity = nil
        case "und wie weit", "und wie viele kilometer", "and how far":
            guard result.activity != nil || result.weekends else { return nil }
        case "und wo", "wo war ich da", "and where", "zeige das auf der karte", "show on map":
            guard result.activity != nil || result.weekends else { return nil }
        default:
            if let prefix = ["davon nur ", "nur ", "only ", "zeige ausschließlich ", "show only "].first(where:q.hasPrefix),
               let mode = Mobility.request("show " + q.dropFirst(prefix.count)) {
                result.activity = mode
            } else if let prefix = ["und ", "and ", "nur ", "only "].first(where:q.hasPrefix),
                      let range = LocalQuery.dates(String(q.dropFirst(prefix.count)),now:now,calendar:calendar),
                      result.activity != nil || result.weekends {
                result.interval = range
            } else { return nil }
        }
        return result
    }
}
