import Foundation

/// A supported country or German state, optional time and classified mobility.
public struct RegionalScope: Sendable {
    public var country: Country
    public var interval: Range<Date>?
    public var activity: Mobility?

    public init(country:Country,interval:Range<Date>? = nil,activity:Mobility? = nil) {
        self.country = country
        self.interval = interval
        self.activity = activity
    }

    public static func dates(_ phrase:String,now:Date,calendar:Calendar) -> Range<Date>? {
        let q = LocalQuery.normalized(phrase)
        if let direct = LocalQuery.dates(q,now:now,calendar:calendar) { return direct }
        var body = q
        for lead in ["im jahr ","in the year ","jahr ","year "] where body.hasPrefix(lead) {
            return LocalQuery.dates(String(body.dropFirst(lead.count)),now:now,calendar:calendar)
        }
        for lead in ["seit ","since "] where body.hasPrefix(lead) {
            guard let start = LocalQuery.dates(String(body.dropFirst(lead.count)),now:now,calendar:calendar)?.lowerBound,
                  let end = calendar.date(byAdding:.day,value:1,to:calendar.startOfDay(for:now)),start < end else { return nil }
            return start..<end
        }
        let between = body.hasPrefix("zwischen ") || body.hasPrefix("between ")
        for lead in ["von ","zwischen ","from ","between "] where body.hasPrefix(lead) {
            body.removeFirst(lead.count); break
        }
        for separator in (between ? [" und "," and "] : [" bis "," to "]) {
            let parts = body.components(separatedBy:separator)
            if parts.count == 2,
               let a = LocalQuery.dates(parts[0],now:now,calendar:calendar),
               let b = LocalQuery.dates(parts[1],now:now,calendar:calendar),
               a.lowerBound <= b.lowerBound { return a.lowerBound..<b.upperBound }
        }
        return nil
    }
}

public struct RegionalDistanceQuery: Sendable {
    public enum Output: Sendable { case total, longest }
    public var scope: RegionalScope
    public var comparison: RegionalScope?
    public var output: Output = .total

    private static let activityPhrases: [(String,Mobility)] = [
        ("mit dem auto",.vehicle),("mit dem pkw",.vehicle),("by car",.vehicle),
        ("mit dem motorrad",.motorcycle),("by motorcycle",.motorcycle),
        ("mit dem fahrrad",.bicycle),("mit dem rad",.bicycle),("by bike",.bicycle),
        ("zu fuß",.walking),("on foot",.walking),("beim laufen",.running),
        ("mit dem zug",.train),("mit der bahn",.train),("by train",.train),
        ("mit dem bus",.bus),("by bus",.bus),("mit der straßenbahn",.tram),
        ("mit der u bahn",.subway),("mit dem flugzeug",.flight),("by plane",.flight),
        ("mit der fähre",.ferry),("by ferry",.ferry)
    ]
    private static let leads = ["wie viel strecke habe ich ","wie viel strecke hab ich ","wie viele kilometer bin ich ",
        "wie viele kilometer habe ich ","wie viel kilometer bin ich ","wie weit bin ich ","wie weit war ich ",
        "wie weit habe ich mich ","wie viel km bin ich ","gesamtstrecke ","strecke ","how far did i travel ",
        "how far have i travelled ","how far have i traveled ","total distance ","distance ","wie viel davon ",
        "wie weit davon ","wie viele kilometer davon ","and how far ","und wie weit "]
    private static let endings = [" zurückgelegt"," gefahren"," gelaufen"," gereist"," unterwegs"," bewegt"," travelled"," traveled"," gefahren bin"]
    private static func mode(_ phrase:String) -> Mobility? {
        activityPhrases.first(where: { $0.0 == phrase })?.1 ?? Mobility.request("show " + phrase)
    }
    private static func removeMode(_ text:String) -> (String,Mobility?)? {
        let padded = " " + text + " "
        let hits = activityPhrases.filter { padded.contains(" " + $0.0 + " ") }
        guard hits.count <= 1 else { return nil }
        if let hit = hits.first {
            return (padded.replacingOccurrences(of:" " + hit.0 + " ",with:" ").trimmingCharacters(in:.whitespaces),hit.1)
        }
        return (text,nil)
    }

    /// Strictly consume the country and every remaining qualifier. Unknown
    /// qualifiers never become an all-time or all-mode query.
    private static func region(_ phrase:String,now:Date,calendar:Calendar) -> RegionalScope? {
        var phrase = phrase
        if phrase.hasPrefix("in ") { phrase.removeFirst(3) }
        if let country = Country.named(phrase) { return RegionalScope(country:country) }
        let words = phrase.split(separator:" ").map(String.init)
        guard words.count >= 2 else { return nil }
        for split in stride(from:words.count-1,through:1,by:-1) {
            if let country = Country.named(words.prefix(split).joined(separator:" ")),
               let range = RegionalScope.dates(words.dropFirst(split).joined(separator:" "),now:now,calendar:calendar) {
                return RegionalScope(country:country,interval:range)
            }
        }
        return nil
    }

    public static func parse(_ question:String,previous:RegionalScope?,now:Date = .now,calendar:Calendar = .current) -> Self? {
        guard LocalQuery.accepts(question) else { return nil }
        let q = LocalQuery.normalized(question)
        if let previous {
            if ["zeige mir die längste strecke auf der karte","zeige die längste strecke","welche war die längste strecke","longest route","show longest route"].contains(q) {
                return Self(scope:previous,output:.longest)
            }
            if ["und wie weit","und wie viele kilometer","wie viel strecke","and how far","wie viel strecke insgesamt"].contains(q) {
                return Self(scope:previous)
            }
            if ["alle verkehrsmittel","all activities","davon alle verkehrsmittel"].contains(q) {
                var next = previous; next.activity = nil; return Self(scope:next)
            }
            if ["gesamter zeitraum","alle jahre","all time","und insgesamt"].contains(q) {
                var next = previous; next.interval = nil; return Self(scope:next)
            }
            for lead in ["und davon ","davon nur ","davon ","nur ","only ","wie viel davon ","und ","and "] where q.hasPrefix(lead) {
                var body = String(q.dropFirst(lead.count))
                if body.hasPrefix("nur ") { body.removeFirst(4) }
                if let (rest,activity) = removeMode(body), let activity,
                   let range = RegionalScope.dates(rest,now:now,calendar:calendar) {
                    var next = previous; next.interval = range; next.activity = activity; return Self(scope:next)
                }
                if let activity = mode(body) {
                    var next = previous; next.activity = activity; return Self(scope:next)
                }
                if let range = RegionalScope.dates(body,now:now,calendar:calendar) {
                    var next = previous; next.interval = range; return Self(scope:next)
                }
                if body.hasPrefix("in "), let found = region(body,now:now,calendar:calendar) {
                    var next = previous; next.country = found.country
                    if let interval = found.interval { next.interval = interval }
                    return Self(scope:next)
                }
            }
            for lead in ["vergleiche das mit meinen reisen nach ","vergleiche das mit ","vergleiche mit ","compare with ","compare that with "] where q.hasPrefix(lead) {
                let body = String(q.dropFirst(lead.count))
                var next = previous
                if let found = region(body,now:now,calendar:calendar) {
                    next.country = found.country
                    if let range = found.interval { next.interval = range }
                } else if let range = RegionalScope.dates(body,now:now,calendar:calendar) { next.interval = range }
                else { return nil }
                return Self(scope:previous,comparison:next)
            }
        }
        for lead in ["vergleiche die strecken in ","vergleiche strecken in ","vergleiche ","compare distances in ","compare "] where q.hasPrefix(lead) {
            let body = String(q.dropFirst(lead.count))
            for separator in [" mit "," und "," and "," with "," vs "] {
                let parts = body.components(separatedBy:separator)
                guard parts.count == 2 else { continue }
                if let a = region(parts[0],now:now,calendar:calendar),
                   let b = region(parts[1],now:now,calendar:calendar) {
                    return Self(scope:a,comparison:b)
                }
                if let previous,let a = RegionalScope.dates(parts[0],now:now,calendar:calendar),
                   let b = RegionalScope.dates(parts[1],now:now,calendar:calendar) {
                    var first = previous, second = previous; first.interval = a; second.interval = b
                    return Self(scope:first,comparison:second)
                }
            }
        }
        guard let lead = leads.first(where:q.hasPrefix) else { return nil }
        var body = String(q.dropFirst(lead.count))
        for end in endings.sorted(by:{$0.count > $1.count}) where body.hasSuffix(end) { body.removeLast(end.count); break }
        guard let (withoutMode,activity) = removeMode(body) else { return nil }
        body = withoutMode
        if body.hasPrefix("insgesamt ") { body.removeFirst(10) }
        if body.hasSuffix(" insgesamt") { body.removeLast(10) }
        if let previous,["dort","there","davon"].contains(body) {
            var next = previous
            if let activity { next.activity = activity }
            return Self(scope:next)
        }
        if var scope = region(body,now:now,calendar:calendar) {
            scope.activity = activity
            return Self(scope:scope)
        }
        // Time before country, e.g. "2022 in Norwegen".
        if let split = body.range(of:" in "),let range = RegionalScope.dates(String(body[..<split.lowerBound]),now:now,calendar:calendar),
           var scope = region(String(body[split.upperBound...]),now:now,calendar:calendar), scope.interval == nil {
            scope.interval = range; scope.activity = activity; return Self(scope:scope)
        }
        return nil
    }

    public static func isDistanceReference(_ text:String) -> Bool {
        let q = LocalQuery.normalized(text)
        return leads.contains(where:q.hasPrefix) || ["und wie weit","und wie viele kilometer","and how far","wie viel strecke","wie viel strecke insgesamt"].contains(q)
    }

    public static func needsClarification(_ text:String,previous:RegionalScope?) -> Bool {
        let q = LocalQuery.normalized(text)
        if previous != nil && (ConversationContext.isReference(q) || q.hasPrefix("vergleiche das ") || q.hasPrefix("wie viel davon ")) { return true }
        guard leads.contains(where:q.hasPrefix) || q.hasPrefix("vergleiche ") || q.hasPrefix("compare ") else { return false }
        let words = q.split(separator:" ").map(String.init)
        for i in words.indices where ["in","nach","to"].contains(words[i]) {
            for count in 1...4 where i+count < words.count {
                if Country.named(words[(i+1)...(i+count)].joined(separator:" ")) != nil { return true }
            }
        }
        return false
    }
}

/// Approximate in-region length of recorded paths; no line is invented from
/// visits or a Google activity's endpoints. Long gaps are excluded.
public enum RegionalDistance {
    public struct Measure: Sendable {
        public var meters: Double = 0
        public var acceptedSegments = 0
        public var excludedGaps = 0
    }

    private static func interpolate(_ a:TrackPoint,_ b:TrackPoint,_ t:Double) -> TrackPoint {
        var longitude = b.longitude-a.longitude
        if longitude > 180 { longitude -= 360 }
        if longitude < -180 { longitude += 360 }
        var x = a.longitude+longitude*t
        if x > 180 { x -= 360 }
        if x < -180 { x += 360 }
        return TrackPoint(latitude:a.latitude+(b.latitude-a.latitude)*t,longitude:x)
    }

    public static func measured(_ points:[TrackPoint],country:Country,interval:Range<Date>? = nil) throws -> Measure {
        var result = Measure()
        for (a,b) in zip(points,points.dropFirst()) {
            try Task.checkCancellation()
            guard a.isValid,b.isValid else { result.excludedGaps += 1; continue }
            let meters = TrackStats.distance(a,b)
            guard meters.isFinite,meters > 0 else { continue }
            let duration = a.timestamp.flatMap { start in b.timestamp.map { $0.timeIntervalSince(start) } }
            guard meters <= 20_000,duration.map({ $0 >= 0 && $0 <= 1800 }) != false else {
                if country.contains(a) || country.contains(b) { result.excludedGaps += 1 }; continue
            }
            var lower = 0.0, upper = 1.0
            if let interval {
                guard let start = a.timestamp,let duration,duration > 0 else {
                    if country.contains(a) || country.contains(b) { result.excludedGaps += 1 }; continue
                }
                lower = max(0,interval.lowerBound.timeIntervalSince(start)/duration)
                upper = min(1,interval.upperBound.timeIntervalSince(start)/duration)
                guard upper > lower else { continue }
            }
            let steps = max(1,Int(ceil(meters*(upper-lower)/250)))
            let width = (upper-lower)/Double(steps)
            var inside = 0
            for i in 0..<steps where country.contains(interpolate(a,b,lower+(Double(i)+0.5)*width)) { inside += 1 }
            if inside > 0 { result.meters += meters*width*Double(inside); result.acceptedSegments += 1 }
        }
        return result
    }

    /// A reported activity with both endpoints inside the area is only an
    /// endpoint-based estimate, never a measured in-region path.
    public static func endpointEstimate(_ points:[TrackPoint],meters:Double,country:Country,interval:Range<Date>? = nil) -> Double? {
        guard points.count == 2,let a = points.first,let b = points.last,
              country.contains(a),country.contains(b),meters.isFinite,meters > 0 else { return nil }
        if let interval {
            guard let start = a.timestamp,let end = b.timestamp,start <= end,
                  interval.contains(start),interval.contains(end) else { return nil }
        }
        return meters
    }
}
