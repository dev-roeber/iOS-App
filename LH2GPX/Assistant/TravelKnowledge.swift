import Foundation
import SwiftData
import NaturalLanguage
import LH2GPXCore

/// Immutable personal index for one conversation. Only source IDs and derived
/// facts survive the background read. Never added to a provider request.
nonisolated struct TravelKnowledge: Sendable {
    private struct Entry: Sendable {
        let id: PersistentIdentifier
        let label: String
        let fact: TravelFact
    }
    private let visits: [Entry]
    private let flights: [Entry]
    private let links: [Int:Int]
    private let snapshot: Date

    @concurrent
    static func load(_ container: ModelContainer) async throws -> Self {
        let context = ModelContext(container)
        let now = Date()
        typealias Source = (PersistentIdentifier,String,Date,Date?,TrackPoint)
        var raw = [Source]()
        try context.enumerate(FetchDescriptor<Visit>(), batchSize:128) { v in
            try Task.checkCancellation()
            guard !v.isWaypoint, let start = v.startDate, start < now else { return }
            let point = TrackPoint(latitude:v.latitude,longitude:v.longitude)
            let label = (v.name ?? "").split(whereSeparator:{ $0.isWhitespace }).joined(separator:" ")
            raw.append((v.persistentModelID,String(label.prefix(100)),start,v.endDate,point))
        }
        let count = raw.count
        try context.enumerate(FetchDescriptor<Track>(), batchSize:128) { t in
            try Task.checkCancellation()
            guard t.isGoogleActivity, Mobility(t.activityType) == .flight,
                  let start = t.startDate, let end = t.endDate, end > start, end <= now,
                  t.pointCount >= 2, let point = t.points.last else { return }
            raw.append((t.persistentModelID,"",start,end,point))
        }
        let codes = try Country.classify(raw.map { $0.4 })
        let entries = zip(raw,codes).map { source,code in
            Entry(id:source.0,label:source.1,fact:TravelFact(code:code,start:source.2,end:source.3))
        }
        let visits = entries.prefix(count).sorted { $0.fact.start < $1.fact.start }
        let flights = Array(entries.dropFirst(count))
        let links = TravelFact.arrivals(visits.map(\.fact),flights:flights.map(\.fact))
        return Self(visits:visits,flights:flights,links:links,snapshot:now)
    }

    @concurrent
    func evaluate(_ plan: TravelPlan) async throws -> RecordedEvidence {
        let de = Locale.current.language.languageCode == .german
        func tr(_ a:String,_ b:String) -> String { de ? a : b }
        func name(_ code:String) -> String { Locale.current.localizedString(forRegionCode:code) ?? code }
        let range = plan.interval(now:snapshot)
        let embedding = plan.term == nil ? nil : NLEmbedding.wordEmbedding(for:de ? .german : .english)
        var matches = [String:Bool]()
        func accepts(_ label:String) -> Bool {
            guard let term = plan.term else { return true }
            if let value = matches[label] { return value }
            let normalized = LocalQuery.normalized(label)
            var hit = normalized.contains(term)
            if !hit, let embedding, embedding.contains(term) {
                hit = normalized.split(separator:" ").contains { part in
                    let word = String(part)
                    return embedding.contains(word) && embedding.distance(between:term,and:word) < 0.45
                }
            }
            matches[label] = hit
            return hit
        }
        var groups = [String:[Int]](), unknown = 0
        for (i,v) in visits.enumerated() {
            if i.isMultiple(of:256) { try Task.checkCancellation() }
            guard v.fact.start < range.upperBound, max(v.fact.end ?? v.fact.start,v.fact.start) >= range.lowerBound,
                  v.fact.start >= range.lowerBound || (v.fact.end ?? v.fact.start) > range.lowerBound,
                  accepts(v.label) else { continue }
            guard let code = v.fact.code else { unknown += 1; continue }
            guard plan.country == nil || plan.country == code else { continue }
            if plan.flights {
                guard let f = links[i], range.contains(flights[f].fact.start) else { continue }
            }
            groups[code,default:[]].append(i)
        }
        var lines = [plan.year.map { (plan.since ? tr("Seit ","Since ") : "") + String($0) } ?? tr("Gesamter Verlauf","All history")]
        if let code = plan.country { lines.append(name(code)) }
        if let term = plan.term {
            lines.append(tr("Ortsnamen","Place labels") + " · " + term + (embedding?.contains(term) == true ? tr(" · inkl. ähnlicher Begriffe"," · includes similar terms") : tr(" · Textsuche"," · text search")))
        }
        if plan.flights {
            lines.append(tr("Vermutete Flugziele · erster Aufenthalt im Zielland binnen 24 h, Folgeaufenthalte mit höchstens 24 h Lücke bis zum nächsten Flug oder Länderwechsel.",
                            "Likely flight destinations · first stay in destination within 24 h, subsequent gaps up to 24 h until next flight or country change."))
        }
        lines.append(tr("Länder mit Belegen","Countries with evidence") + " · " + String(groups.count))
        var rows = [RecordedEvidence.Row](), pins = [PersistentIdentifier]()
        var flightRows = [RecordedEvidence.Row]()
        var seen = Set<Int>()
        for code in groups.keys.sorted(by:{ name($0) < name($1) }) {
            guard let indices = groups[code], let first = indices.first else { continue }
            let country = name(code)
            pins.append(visits[first].id)
            let facts = indices.map { visits[$0].fact }
            let duration = TravelFact.seconds(facts,within:range).map { seconds in
                Duration.seconds(seconds).formatted(.units(allowed:[.hours,.minutes],width:.abbreviated))
            } ?? "–"
            lines.append(country + " · " + String(indices.count) + tr(" Aufenthalte · "," stays · ") + duration)
            for i in indices {
                let v = visits[i]
                let end = v.fact.end.flatMap { $0 > v.fact.start ? $0.formatted(date:.abbreviated,time:.shortened) : nil }
                let label = [country,v.label,end.map { "→ " + $0 } ?? "–"].filter { !$0.isEmpty }.joined(separator:" · ")
                rows.append(.init(id:v.id,date:v.fact.start,text:label,issue:end == nil))
                if plan.flights, let f = links[i], seen.insert(f).inserted {
                    flightRows.append(.init(id:flights[f].id,date:flights[f].fact.start,text:country,issue:false))
                }
            }
        }
        lines.append(tr("Nur belegte Aufenthaltszeit, Überschneidungen einmal gezählt. Grenzen näherungsweise. Ohne Länderzuordnung vor Länder- und Flugfilter",
                        "Recorded time only, overlaps counted once. Approximate borders. Unassigned before country and flight filters") + " · " + String(unknown))
        lines.append(tr("Lokale Besuche · Natural Earth · Stand ","Local visits · Natural Earth · Snapshot ") + snapshot.formatted())
        return RecordedEvidence(text:lines.joined(separator:"\n"),rows:rows,places:true,world:pins,air:flightRows,output:plan.output)
    }
}
