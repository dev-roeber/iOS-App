import Foundation

public struct TravelPlan: Sendable, Equatable {
    public enum Output: Sendable { case list, duration, map, pdf, clarify }
    public var output: Output = .list
    public var flights = false
    public var country: String?
    public var term: String?
    public var year: Int?
    public var since = false
    public var fresh = true

    public static func parse(_ text: String, previous: Self?, calendar: Calendar = .current, now: Date = .now) -> Self? {
        let q = LocalQuery.normalized(text)
        let words = q.split(separator:" ").map(String.init)
        func has(_ terms: String...) -> Bool { terms.contains(where:words.contains) }
        let start = has("länder","laender","countries","reiseland","reiseländer")
        let search = ["suche nach ","suche ähnliche orte wie ","find places like ","search for "].first(where:q.hasPrefix)
        let flight = has("flugreisen","flugreise","flüge","flights","geflogen","flight")
        let map = has("weltkarte","karte","map")
        let pdf = has("pdf","reisebericht","report")
        let duration = q.contains("wie lange") || q.contains("how long") || has("dauer","duration")
        let follow = has("davon","dort","darauf","daraus","jeweils","there","those","them") || (previous != nil && (map || pdf || q.hasPrefix("nur ") || q.hasPrefix("only ") || q.hasPrefix("seit ") || q.hasPrefix("since ")))
        guard start || search != nil || (follow && (previous != nil || has("davon","daraus","those","them"))) else { return nil }
        var plan = start || search != nil ? Self() : previous ?? Self()
        plan.fresh = start || search != nil
        plan.output = pdf ? .pdf : map ? .map : duration ? .duration : .list
        func clarify() -> Self { var copy = plan; copy.output = .clarify; return copy }
        guard plan.fresh || previous != nil else { return clarify() }
        if let search {
            let term = String(q.dropFirst(search.count))
            guard !term.isEmpty else { return clarify() }
            plan.term = term
            return plan
        }
        if has("ohne","nicht","except","excluding","without","not") { return clarify() }
        if flight { plan.flights = true }
        let numbers = words.compactMap(Int.init)
        if let year = numbers.first {
            guard numbers.count == 1, (1900...calendar.component(.year,from:now)).contains(year) else { return clarify() }
            plan.year = year
            plan.since = has("seit","since","ab")
        } else if has("seit","since","ab") { return clarify() }
        var rest = words.filter { Int($0) == nil }
        let allowed = Set("welche wie viele länder laender habe ich besucht war in welchen bin gereist zeig zeige mir alle reiseländer reiseland die reisen seit ab im jahr davon nur flugreisen flugreise flüge geflogen mit dem flugzeug wie lange jeweils dort auf einer der weltkarte karte erstelle daraus einen als pdf reisebericht dauer bitte und welche waren das countries which what have i visited since in year show me my all trips only flights flight by plane how long was there each them those on a world map create travel report as pdf duration please list".split(separator:" ").map(String.init))
        if let i = rest.lastIndex(where:{ ["in","nur","only"].contains($0) }), i+1 < rest.count {
            let name = rest[(i+1)...].joined(separator:" ")
            if let c = Country.parse("wo war ich in " + name) {
                plan.country = c.code
                rest.removeSubrange(i...)
            }
        }
        guard rest.allSatisfy(allowed.contains), plan.fresh || map || pdf || duration || flight || plan.country != previous?.country || !numbers.isEmpty else { return clarify() }
        return plan
    }

    public func interval(calendar: Calendar = .current, now: Date = .now) -> Range<Date> {
        guard let year, let date = calendar.date(from:DateComponents(year:year,month:1,day:1)) else { return Date.distantPast..<now }
        let end = since ? now : min(now,calendar.date(byAdding:.year,value:1,to:date) ?? now)
        return date..<max(date,end)
    }
}

public struct TravelFact: Sendable {
    public let code: String?
    public let start: Date
    public let end: Date?
    public init(code: String?, start: Date, end: Date?) {
        self.code = code
        self.start = start
        self.end = end
    }

    /// Input stays are sorted. A flight can seed only the first matching block.
    public static func arrivals(_ stays: [Self], flights: [Self]) -> [Int:Int] {
        let sorted = flights.indices.filter { i in
            guard let end = flights[i].end else { return false }
            return end > flights[i].start && flights[i].code != nil
        }.sorted { flights[$0].start < flights[$1].start }
        var cursor = 0, links = [Int:Int]()
        var active: Int?
        for (i,s) in stays.enumerated() {
            while cursor < sorted.count, flights[sorted[cursor]].start <= s.start {
                active = sorted[cursor]
                cursor += 1
            }
            guard let f = active, let arrival = flights[f].end, s.start >= arrival else { continue }
            let last = i > 0 && links[i-1] == f ? max(stays[i-1].start,stays[i-1].end ?? stays[i-1].start) : arrival
            guard s.code == flights[f].code, s.start.timeIntervalSince(last) <= 86400 else { active = nil; continue }
            links[i] = f
        }
        return links
    }

    public static func seconds(_ stays: [Self], within range: Range<Date>) -> TimeInterval? {
        var cursor = range.lowerBound, total: TimeInterval?
        for stay in stays.sorted(by: { $0.start < $1.start }) {
            guard let end = stay.end, end > stay.start else { continue }
            let upper = min(end, range.upperBound)
            let lower = max(cursor,stay.start)
            if upper > lower { total = (total ?? 0) + upper.timeIntervalSince(lower); cursor = upper }
        }
        return total
    }
}
