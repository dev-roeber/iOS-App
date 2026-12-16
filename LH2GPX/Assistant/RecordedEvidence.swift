import Charts
import Foundation
import LH2GPXCore
import SwiftData
import SwiftUI

nonisolated struct RecordedEvidence: Sendable, Equatable {
    nonisolated struct Row: Identifiable, Sendable, Equatable {
        let id: PersistentIdentifier
        let date: Date
        let text: String
        let issue: Bool
    }
    let text: String
    let rows: [Row]
    let places: Bool
    var world: [PersistentIdentifier] = []
    var air: [Row] = []
    var output: TravelPlan.Output? = nil
    var mapNote: String? = nil
    var openMap = false

    private nonisolated struct RegionalReport: Sendable {
        var title: String
        var measured = 0.0
        var estimated = 0.0
        var measuredRows: [Row] = []
        var estimatedRows: [Row] = []
        var gaps = 0
        var ambiguousActivities = 0

        func lines(de:Bool) -> [String] {
            var lines = [title]
            lines.append((de ? "Aufgezeichnete Teilstrecken: " : "Recorded in-region paths: ") +
                         (measuredRows.isEmpty ? "—" : Formatting.distance(measured)) +
                         " (" + String(measuredRows.count) + (de ? " Wege)" : " tracks)"))
            lines.append((de ? "Google-Aktivitäten · beide Endpunkte im Gebiet: " : "Google activities · both endpoints in region: ") +
                         (estimatedRows.isEmpty ? "—" : Formatting.distance(estimated)) +
                         " (" + String(estimatedRows.count) + (de ? " Aktivitäten)" : " activities)"))
            if measuredRows.isEmpty && estimatedRows.isEmpty {
                lines.append(de ? "Keine ausreichend belegte Strecke gefunden. Das bedeutet nicht 0 km." : "No sufficiently evidenced distance found. This does not mean 0 km.")
            }
            if gaps > 0 { lines.append(de ? "Nicht zurechenbare GPS-Abschnitte: \(gaps)" : "Unassignable GPS segments: \(gaps)") }
            if ambiguousActivities > 0 { lines.append(de ? "Aktivitäten mit unklarer Gebiets-/Zeitzuteilung: \(ambiguousActivities)" : "Activities with uncertain region/time allocation: \(ambiguousActivities)") }
            return lines
        }
    }

    @concurrent
    static func longestTracks(_ filter:HistoryFilter?,container:ModelContainer) async throws -> Self {
        let de = Locale.current.language.languageCode == .german
        let context = ModelContext(container)
        let calendar = Calendar.current
        var recorded:(Double,Row)?
        var estimated:(Double,Row)?
        try context.enumerate(FetchDescriptor<Day>(),batchSize:64) { day in
            try Task.checkCancellation()
            guard filter?.includes(day.date,calendar:calendar) != false else { return }
            for track in day.tracks ?? [] {
                try Task.checkCancellation()
                guard filter?.matches(activity:track.activityType) != false,
                      track.distanceMeters.isFinite,track.distanceMeters>0,track.pointCount>=2,
                      DashboardDistance.assess(meters:track.distanceMeters,start:track.startDate,end:track.endDate) != .excluded else { continue }
                if filter?.activity != nil && track.activityType == nil { continue }
                let old = track.isGoogleActivity ? estimated : recorded
                guard track.distanceMeters > (old?.0 ?? 0) else { continue }
                let points = track.points
                guard zip(points,points.dropFirst()).contains(where:{ pair in
                    let (a,b) = pair
                    return MapRenderProfile.joins(a,b,estimated:track.isGoogleActivity) &&
                    (a.latitude != b.latitude || a.longitude != b.longitude)
                }) else { continue }
                let date = track.startDate ?? day.date
                let kind = track.isGoogleActivity
                    ? (de ? "Google-Aktivität · Start–Ziel" : "Google activity · endpoints")
                    : (de ? "Aufgezeichneter Weg" : "Recorded path")
                let issue = MeasurementIssue.check(meters:track.distanceMeters,start:track.startDate,end:track.endDate) != nil
                let label = kind + " · " + Formatting.distance(track.distanceMeters) +
                    (track.activityType.map { " · " + ActivityName.display(for:$0) } ?? "") +
                    (issue ? (de ? " · Datenqualität prüfen" : " · Review data quality") : "")
                let row = Row(id:track.persistentModelID,date:date,text:label,issue:issue)
                if track.isGoogleActivity { estimated = (track.distanceMeters,row) }
                else { recorded = (track.distanceMeters,row) }
            }
        }
        let rows = [recorded?.1,estimated?.1].compactMap { $0 }
        var lines = [de ? "Längste Einzelwege nach Datenart" : "Longest tracks by source"]
        if let filter { lines.append(filter.caption) }
        else { lines.append(de ? "Alle Jahre" : "All years") }
        lines += rows.map { $0.date.formatted(date:.abbreviated,time:.omitted) + " · " + $0.text }
        if rows.isEmpty { lines.append(de ? "Keine darstellbaren Wege gefunden." : "No mappable tracks found.") }
        lines.append(de ? "Geprüfte Einzelweg-Distanzen, getrennt nach GPS und Google-Aktivitäten. Ohne prüfbare Dauer bleibt ein Weg ungeprüft. Kein Tagesgesamtwert." :
                         "Checked individual-track distances, separated by GPS and Google activities. Tracks without verifiable duration remain unverified. Not a daily total.")
        return Self(text:lines.joined(separator:"\n"),rows:rows,places:false,
                    mapNote:de ? "GPS-Quellweg bzw. gestrichelte Start–Ziel-Verbindung, keine berechnete Straßenroute." :
                                 "Recorded path or dashed endpoint connection, not a computed road route.",openMap:!rows.isEmpty)
    }

    @concurrent
    static func regional(_ query: RegionalDistanceQuery, container:ModelContainer) async throws -> Self {
        let de = Locale.current.language.languageCode == .german
        let first = try await regionalReport(query.scope,container:container,de:de)
        var lines = first.lines(de:de)
        var rows = first.measuredRows + first.estimatedRows
        if let comparison = query.comparison {
            let second = try await regionalReport(comparison,container:container,de:de)
            lines += [""] + second.lines(de:de)
            if !first.measuredRows.isEmpty && !second.measuredRows.isEmpty {
                lines.append((de ? "Differenz aufgezeichneter Teilstrecken (erstes minus zweites Gebiet/Zeitraum): " : "Recorded path difference (first minus second): ") +
                             (first.measured >= second.measured ? "+" : "−") + Formatting.distance(abs(first.measured-second.measured)))
            }
            if !first.estimatedRows.isEmpty && !second.estimatedRows.isEmpty {
                lines.append((de ? "Differenz Google-Aktivitätswerte: " : "Google activity distance difference: ") +
                             (first.estimated >= second.estimated ? "+" : "−") + Formatting.distance(abs(first.estimated-second.estimated)))
            }
            rows += second.measuredRows + second.estimatedRows
            lines.append(de ? "Vergleich nur der jeweils vorhandenen Belege, keine Aussage über vollständige Reisen." : "Comparison of available evidence only, not complete journeys.")
        } else if query.output == .longest {
            rows = Array(first.measuredRows.prefix(1)) + Array(first.estimatedRows.prefix(1))
            lines += [de ? "Längste belegte Einzelwege nach Datenart:" : "Longest evidenced tracks by source:"] + rows.map(\.text)
        }
        lines.append(de ? "GPS: näherungsweise innerhalb Natural-Earth-Grenzen, Teilabschnitte bis 250 m abgetastet. Lücken über 20 km bzw. 30 min ausgeschlossen. Google: gespeicherter Aktivitätswert, kein nachgewiesener Binnenverlauf; nicht zur GPS-Summe addiert. Ohne Verkehrsmittelfilter haben Google-Rohpfade am selben Tag Vorrang. Unklassifizierte GPS-Wege entfallen bei Verkehrsmittelfiltern." :
                         "GPS: approximate length inside Natural Earth borders, sampled at up to 250 m. Gaps over 20 km or 30 min excluded. Google: stored activity distance, not a proven in-region path; not added to GPS totals. Without a mobility filter, raw Google paths take priority on the same day. Unclassified GPS paths are excluded when filtering by mobility.")
        // The same track may appear in both comparison periods. Evidence IDs
        // are unique; the numeric report still compares the independent scopes.
        var seen = Set<PersistentIdentifier>()
        rows = rows.filter { seen.insert($0.id).inserted }
        if query.output != .longest { rows.sort { $0.date > $1.date } }
        return Self(text:lines.joined(separator:"\n"),rows:rows,places:false,
                    mapNote:de ? "Karte zeigt vollständige Quellwege bzw. Start–Ziel-Linien, nicht die ausgeschnittenen Gebietsabschnitte." : "Map shows full source tracks or endpoint lines, not clipped in-region segments.",
                    openMap:query.output == .longest)
    }

    @concurrent
    private static func regionalReport(_ scope:RegionalScope,container:ModelContainer,de:Bool) async throws -> RegionalReport {
        let context = ModelContext(container)
        let country = try scope.country.indexed()
        var title = scope.country.displayName
        if let range = scope.interval {
            title += " · " + range.lowerBound.formatted(date:.abbreviated,time:.omitted) + " – " +
                range.upperBound.addingTimeInterval(-1).formatted(date:.abbreviated,time:.omitted)
        } else { title += de ? " · gesamter gespeicherter Verlauf" : " · all recorded history" }
        if let activity = scope.activity { title += " · " + activity.label(german:de) }
        var result = RegionalReport(title:title)
        var measured: [(Double,Row)] = []
        var estimated: [(Double,Row)] = []
        try context.enumerate(FetchDescriptor<Day>(),batchSize:64) { day in
            try Task.checkCancellation()
            let tracks = day.tracks ?? []
            let raw = tracks.contains { $0.source == .googleTimeline && !$0.isGoogleActivity && $0.pointCount >= 2 }
            for track in tracks {
                try Task.checkCancellation()
                if let activity = scope.activity {
                    guard track.activityType != nil, Mobility(track.activityType) == activity else { continue }
                }
                if let interval = scope.interval,let start = track.startDate,let end = track.endDate,
                   end < interval.lowerBound || start >= interval.upperBound { continue }
                let points = track.points
                let date = track.startDate ?? day.date
                if track.isGoogleActivity {
                    if raw && scope.activity == nil { continue }
                    guard let meters = RegionalDistance.endpointEstimate(points,meters:track.distanceMeters,country:country,interval:scope.interval) else {
                        if points.contains(where:country.contains) { result.ambiguousActivities += 1 }
                        continue
                    }
                    result.estimated += meters
                    estimated.append((meters,Row(id:track.persistentModelID,date:date,
                        text:scope.country.displayName + " · " + Mobility(track.activityType).label(german:de) + " · " + Formatting.distance(meters) + (de ? " · Google (Endpunkte)" : " · Google (endpoints)"),issue:MeasurementIssue.check(meters:meters,start:track.startDate,end:track.endDate) != nil)))
                } else {
                    let measure = try RegionalDistance.measured(points,country:country,interval:scope.interval)
                    result.gaps += measure.excludedGaps
                    guard measure.meters > 0 else { continue }
                    result.measured += measure.meters
                    measured.append((measure.meters,Row(id:track.persistentModelID,date:date,
                        text:scope.country.displayName + " · " + Formatting.distance(measure.meters) + (de ? " · GPS-Teilabschnitt" : " · recorded portion"),issue:measure.excludedGaps > 0)))
                }
            }
        }
        result.measuredRows = measured.sorted { $0.0 > $1.0 }.map { $0.1 }
        result.estimatedRows = estimated.sorted { $0.0 > $1.0 }.map { $0.1 }
        return result
    }

    @concurrent
    static func read(_ question: String, container: ModelContainer, destination: DestinationContext? = nil) async throws -> Self? {
        let de = Locale.current.language.languageCode == .german
        let context = ModelContext(container)
        let calendar = Calendar.current
        var rows: [Row] = []
        if let request = destination?.destination ?? Country.destination(question) {
            guard let country = try? request.indexed() else {
                try Task.checkCancellation()
                return Self(text: de ? "Für dieses Gebiet fehlen lokale Grenzdaten." : "Local borders unavailable.", rows: [], places: true)
            }
            let name = country.displayName + (destination?.interval.map { " · " + $0.lowerBound.formatted(date: .abbreviated, time: .omitted) + " – " + $0.upperBound.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted) } ?? "")
            try context.enumerate(FetchDescriptor<Visit>(), batchSize: 128) { visit in
                try Task.checkCancellation()
                guard !visit.isWaypoint, let date = visit.startDate,
                      destination?.interval?.contains(date) != false,
                      country.contains(TrackPoint(latitude: visit.latitude, longitude: visit.longitude)) else { return }
                let label = visit.name?.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") ?? ""
                rows.append(Row(id: visit.persistentModelID, date: date, text: String(label.prefix(80)), issue: false))
            }
            rows.sort { $0.date > $1.date }
            if rows.isEmpty {
                return Self(text: name + (de ? " · Keine gespeicherten Aufenthalte im Gebiet gefunden. Durchreisen können fehlen." : " · No recorded stays within the borders. Transit may be missing."), rows: [], places: true)
            }
            let days = Set(rows.map { calendar.startOfDay(for: $0.date) }).sorted()
            var ranges: [ClosedRange<Date>] = []
            for day in days {
                if let last = ranges.last, calendar.date(byAdding: .day, value: 1, to: last.upperBound) == day {
                    ranges[ranges.count-1] = last.lowerBound...day
                } else { ranges.append(day...day) }
            }
            let periods = ranges.reversed().prefix(12).map { span in
                span.lowerBound.formatted(date: .abbreviated, time: .omitted) +
                (span.lowerBound == span.upperBound ? "" : " – " + span.upperBound.formatted(date: .abbreviated, time: .omitted))
            }
            var lines = [name, de ? "\(rows.count) Aufenthalte an \(days.count) erfassten Tagen" : "\(rows.count) visits on \(days.count) recorded days"]
            if request.whereAsked {
                let names = Set(rows.map(\.text).filter { !$0.isEmpty }).sorted()
                lines.append(names.isEmpty ? (de ? "Ortsnamen fehlen. Die Karte zeigt die Besuchspunkte." : "No labels. The map shows recorded visits.") : names.prefix(8).joined(separator: ", "))
            }
            lines += periods
            if ranges.count > periods.count { lines.append(de ? "Weitere Treffer in der Liste." : "More matches in the list.") }
            lines.append(de ? "Starttage der Aufenthalte · Grenzen näherungsweise (Natural Earth)" : "Visit start dates · approximate borders (Natural Earth)")
            return Self(text: lines.joined(separator: "\n"), rows: rows, places: true)
        }
        let mode = Mobility.request(question)
        let quality = ["datenqualität","data quality","zeige gps fehler","zeige auffällige strecken"].contains(LocalQuery.normalized(question))
        guard mode != nil || quality else { return nil }
        var original = 0.0, flagged = 0.0, checked = 0
        try context.enumerate(FetchDescriptor<Track>(), batchSize: 128) { track in
            try Task.checkCancellation()
            guard track.isGoogleActivity, mode == nil || Mobility(track.activityType) == mode else { return }
            checked += 1
            let meters = track.distanceMeters
            let issue = MeasurementIssue.check(meters: meters, start: track.startDate, end: track.endDate)
            if meters.isFinite && meters > 0 {
                original += meters
                if issue != nil { flagged += meters }
            }
            if quality && issue == nil { return }
            let reason: String
            switch issue {
            case .distance: reason = de ? "Strecke prüfen" : "Check distance"
            case .time: reason = de ? "Zeit prüfen" : "Check time"
            case .speed: reason = "Ø > 1.200 km/h"
            case nil: reason = ""
            }
            let label = ActivityName.display(for: track.activityType) + " · " + (meters.isFinite ? Formatting.distance(meters) : "—")
            rows.append(Row(id: track.persistentModelID, date: track.startDate ?? track.day?.date ?? .distantPast,
                            text: reason.isEmpty ? label : label + " · " + reason, issue: issue != nil))
        }
        rows.sort { $0.date > $1.date }
        let heading = mode?.label(german: de) ?? (de ? "Datenqualität" : "Data quality")
        let issues = rows.filter(\.issue).count
        var lines = [heading + " · Google", de ? "\(checked) Segmente · Original: " + Formatting.distance(original) : "\(checked) segments · original: " + Formatting.distance(original)]
        if issues > 0 || quality {
            lines.append((de ? "Zu prüfen: " : "Review: ") + String(issues) + " · " + Formatting.distance(flagged))
            lines.append((de ? "Ohne markierte Segmente: " : "Excluding flagged segments: ") + Formatting.distance(max(0, original - flagged)))
        }
        if quality { lines.append(de ? "Prüfung auf fehlende oder ungültige Zeiten, Nullstrecken und Ø über 1.200 km/h. Originaldaten bleiben erhalten." : "Checks time, zero distance and average speed above 1,200 km/h. Originals retained.") }
        return Self(text: lines.joined(separator: "\n"), rows: rows, places: false)
    }
}

struct EvidenceView: View {
    let result: RecordedEvidence
    @Environment(\.modelContext) private var context
    @State private var page = 0
    @State private var resolvedNames: [PersistentIdentifier:String] = [:]
    @State private var attemptedNames: Set<PersistentIdentifier> = []
    @State private var confirmNames = false
    @State private var nameTask: Task<Void,Never>?
    @State private var nameStatus = ""
    private var de: Bool { Locale.current.language.languageCode == .german }
    var body: some View {
        let chunk = Array(result.rows.dropFirst(page * 40).prefix(40))
        List {
            if !result.world.isEmpty {
                Section(de ? "Weltkarte · ein Beleg je Land" : "World map · one source per country") {
                    EvidenceMap(ids:result.world, places:true).frame(height:330).listRowInsets(EdgeInsets())
                }
                TravelShare(result:result)
            }
            Text(result.text)
            if result.places && chunk.contains(where:{ $0.text.isEmpty && !attemptedNames.contains($0.id) }) {
                Button(de ? "Fehlende Ortsnamen ermitteln" : "Resolve missing place names") { confirmNames = true }
                    .disabled(nameTask != nil)
            }
            if nameTask != nil { ProgressView() }
            if !nameStatus.isEmpty { Text(nameStatus).font(.caption).foregroundStyle(.secondary) }
            if !resolvedNames.isEmpty {
                let names = Set(chunk.compactMap { resolvedNames[$0.id] }).sorted()
                if !names.isEmpty { Text(names.joined(separator:", ")).font(.subheadline) }
            }
            if !result.air.isEmpty {
                Section(de ? "Zugeordnete Flugsegmente" : "Matched flight segments") {
                    ForEach(result.air) { row in
                        NavigationLink {
                            EvidenceMap(ids:[row.id],places:false)
                        } label: { Text(row.text + " · " + row.date.formatted()) }
                    }
                }
            }
            if !result.rows.isEmpty {
            if result.rows.count > 40 {
                Stepper((de ? "Seite " : "Page ") + String(page+1) + " / " + String((result.rows.count+39)/40),
                        value: $page, in: 0...((result.rows.count-1)/40))
            }
            EvidenceTimelineCard(rows: chunk).id(page)
            EvidenceMap(ids: chunk.map(\.id), places: result.places)
                .id(page)
                .frame(height: 310)
                .listRowInsets(EdgeInsets())
            Text(result.mapNote ?? (result.places ? (de ? "Besuchspunkte dieser Seite" : "Visits on this page") :
                 (de ? "Start–Ziel-Verbindungen dieser Seite. Kein tatsächlicher GPS-Verlauf." : "Endpoint connections on this page. Not recorded paths.")))
                .font(.caption)
            }
            ForEach(chunk) { row in
                NavigationLink {
                    EvidenceMap(ids: [row.id], places: result.places).navigationTitle(resolvedNames[row.id] ?? row.text)
                } label: {
                    VStack(alignment: .leading) {
                        Text(row.date.formatted(date: .abbreviated, time: .shortened))
                        if let name = resolvedNames[row.id] {
                            Text(name + (de ? " · Ortsname" : " · Place name")).font(.subheadline)
                        } else if !row.text.isEmpty { Text(row.text).font(.subheadline).foregroundStyle(row.issue ? Color.orange : Color.secondary) }
                    }
                }
            }
        }
        .navigationTitle(de ? "Treffer" : "Results")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(de ? "Koordinaten an Apple Karten senden?" : "Send coordinates to Apple Maps?",isPresented:$confirmNames) {
            Button(de ? "Bis zu 8 Ortsnamen abrufen" : "Resolve up to 8 names") { resolveNames(chunk) }
        } message: {
            Text(de ? "Nur fehlende Namen dieser Ergebnisse. Bis zu 8 Besuchskoordinaten werden zur Ortsnamenermittlung an Apple übermittelt. Kein KI-Anbieter und keine automatische Speicherung oder Synchronisierung." : "Only missing names in these results. Up to 8 visit coordinates are sent to Apple to resolve place names. No AI provider, automatic saving or sync.")
        }
        .onDisappear { nameTask?.cancel() }
    }

    private func resolveNames(_ chunk:[RecordedEvidence.Row]) {
        guard nameTask == nil else { return }
        let ids = Array(chunk.filter { $0.text.isEmpty && !attemptedNames.contains($0.id) }.prefix(8).map(\.id))
        nameStatus = ""
        nameTask = Task { @MainActor in
            defer { nameTask = nil }
            let descriptor = FetchDescriptor<Visit>(predicate:#Predicate { ids.contains($0.persistentModelID) })
            guard let visits = try? context.fetch(descriptor) else {
                nameStatus = de ? "Besuche konnten nicht geladen werden." : "Could not load visits."
                return
            }
            var found = 0
            for visit in visits {
                guard !Task.isCancelled else { return }
                let id = visit.persistentModelID
                let name = if let known = visit.name,!known.isEmpty { known } else {
                    await PlaceNameService.city(latitude:visit.latitude,longitude:visit.longitude)
                }
                guard !Task.isCancelled else { return }
                attemptedNames.insert(id)
                if let name,!name.isEmpty { resolvedNames[id] = name; found += 1 }
            }
            nameStatus = de ? "\(found) von \(visits.count) Ortsnamen gefunden. Nur in dieser Ansicht." : "\(found) of \(visits.count) names found. This view only."
        }
    }
}

private struct EvidenceTimelineCard: View {
    private struct DayCount: Identifiable {
        let date: Date
        let count: Int
        var id: Date { date }
    }
    let rows: [RecordedEvidence.Row]
    @State private var selection: Date?

    var body: some View {
        let grouped = Dictionary(grouping: rows) { Calendar.current.startOfDay(for: $0.date) }
        let days = grouped.map { DayCount(date: $0.key, count: $0.value.count) }.sorted { $0.date < $1.date }
        if !days.isEmpty {
            VStack(alignment: .leading) {
                Text("Quellenbelege je Tag · diese Seite").font(.subheadline.weight(.semibold))
                Chart(days) { day in
                    BarMark(x: .value("Tag", day.date, unit: .day), y: .value("Belege", day.count))
                        .foregroundStyle(Theme.accent.opacity((selection.map { Calendar.current.isDate(day.date, inSameDayAs: $0) } ?? true) ? 1 : 0.4))
                }
                .chartXSelection(value: $selection)
                .frame(height: 120)
                if let selection, let count = grouped[Calendar.current.startOfDay(for: selection)]?.count {
                    Text(selection.formatted(date: .abbreviated, time: .omitted) + " · " + count.formatted())
                        .font(.caption)
                }
                Text("Anzahl der Belege, keine Distanz.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct EvidenceMap: View {
    @Query private var tracks: [Track]
    @Query private var visits: [Visit]
    init(ids: [PersistentIdentifier], places: Bool) {
        let paths: [PersistentIdentifier] = places ? [] : ids
        let points: [PersistentIdentifier] = places ? ids : []
        _tracks = Query(filter: #Predicate<Track> { paths.contains($0.persistentModelID) })
        _visits = Query(filter: #Predicate<Visit> { points.contains($0.persistentModelID) })
    }
    var body: some View {
        TerrainMapView(tracks: tracks, visits: visits, bottomPadding: 36)
    }
}

struct QualityInspector: View {
    @Environment(\.modelContext) private var context
    @State private var report: RecordedEvidence?
    @State private var failed = false
    @State private var retry = 0
    var body: some View {
        Group {
            if let report { EvidenceView(result: report) }
            else if failed { Button("Erneut versuchen") { retry += 1 }.buttonStyle(.glass) }
            else { MotionLoadingLabel(title: "Datenqualität wird geprüft …") }
        }
        .task(id: retry) {
            failed = false
            do {
                report = try await RecordedEvidence.read("data quality", container: context.container)
            } catch { failed = !Task.isCancelled }
        }
    }
}

import UniformTypeIdentifiers
import UIKit
import CoreText

private nonisolated struct TravelDocument: Transferable {
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType:.pdf) { item in
            await item.render()
        }.suggestedFileName("LH2GPX.pdf")
    }

    @MainActor private func render() -> Data {
        let page = CGRect(x:0,y:0,width:595,height:842)
        let area = page.insetBy(dx:40,dy:45)
        let body = NSAttributedString(string:text,attributes:[.font:UIFont.systemFont(ofSize:13),.foregroundColor:UIColor.black])
        let framesetter = CTFramesetterCreateWithAttributedString(body)
        return UIGraphicsPDFRenderer(bounds:page).pdfData { pdf in
            var start = 0
            while start < body.length {
                pdf.beginPage()
                let context = pdf.cgContext
                context.textMatrix = .identity
                context.translateBy(x:0,y:page.height)
                context.scaleBy(x:1,y:-1)
                let frame = CTFramesetterCreateFrame(framesetter,CFRangeMake(start,0),CGPath(rect:area,transform:nil),nil)
                CTFrameDraw(frame,context)
                let count = CTFrameGetVisibleStringRange(frame).length
                guard count > 0 else { break }
                start += count
            }
        }
    }
}

struct TravelShare: View {
    let result: RecordedEvidence
    var body: some View {
        let de = Locale.current.language.languageCode == .german
        let title = de ? "Reisebericht" : "Travel report"
        let report = TravelDocument(text:title + "\n\n" + result.text)
        ShareLink(item:report,preview:SharePreview(title)) {
            Label(de ? "Reisebericht als PDF teilen" : "Share PDF report",systemImage:"square.and.arrow.up")
        }
    }
}

extension RecordedEvidence {
    @concurrent
    static func frequent(_ question: MapQuestion, container:ModelContainer) async throws -> Self {
        let context = ModelContext(container)
        let de = Locale.current.language.languageCode == .german
        var groups = [String:[Row]]()
        let places = question == .place
        if places {
            try context.enumerate(FetchDescriptor<Visit>(),batchSize:128) { v in
                try Task.checkCancellation()
                guard !v.isWaypoint, let date = v.startDate,
                      let cell = MapQuestion.cell(TrackPoint(latitude:v.latitude,longitude:v.longitude)) else { return }
                let id = v.placeID ?? ""
                groups[id.isEmpty ? "grid:"+cell : "id:"+id,default:[]].append(Row(id:v.persistentModelID,date:date,text:v.name ?? "",issue:false))
            }
        } else {
            try context.enumerate(FetchDescriptor<Track>(),batchSize:64) { t in
                try Task.checkCancellation()
                guard t.isGoogleActivity, Mobility(t.activityType) == .vehicle, let date = t.startDate,
                      let key = MapQuestion.connection(t.points) else { return }
                groups[key,default:[]].append(Row(id:t.persistentModelID,date:date,text:date.formatted(),issue:false))
            }
        }
        let count = groups.values.map(\.count).max() ?? 0
        let winners = groups.keys.filter { groups[$0]?.count == count }.sorted()
        let rows = winners.flatMap { groups[$0] ?? [] }.sorted { $0.date > $1.date }
        let title: String
        if places {
            let names = winners.prefix(5).map { key in
                groups[key]?.first(where:{ !$0.text.isEmpty })?.text ?? (de ? "Ohne Namen" : "Unnamed")
            }
            title = names.joined(separator:", ") + (de ? " · Besuche je Ort nach Orts-ID oder Koordinatenraster" : " · Visits per place by place ID or coordinate grid")
        } else {
            title = de ? "Fahrzeugsegmente je Verbindung · Google, Start und Ziel im ca. 200-m-Raster, beide Richtungen. Straßenverlauf kann abweichen." : "Vehicle segments per connection · Google, endpoints on an approximate 200 m grid, both directions. Roads may differ."
        }
        let tied = winners.count > 1 ? (de ? " · Gleichstand " : " · Tied ") + String(winners.count) : ""
        let text = count == 0 ? (de ? "Keine passenden Daten gefunden." : "No matching records.") : "\(count) · " + title + tied
        return Self(text:text,rows:rows,places:places)
    }

    @concurrent
    func longest(container:ModelContainer) async throws -> StatsRollup.Row? {
        let calendar = Calendar.current
        let dates = Set(rows.map { calendar.startOfDay(for:$0.date) })
        var totals = StatsRollup(calendar:calendar)
        try ModelContext(container).enumerate(FetchDescriptor<Day>(),batchSize:128) { day in
            try Task.checkCancellation()
            if dates.contains(calendar.startOfDay(for:day.date)), day.distanceMeters.isFinite, day.distanceMeters >= 0 {
                totals.addDay(date:day.date,meters:day.distanceMeters)
            }
        }
        return totals.longestDay
    }
}
