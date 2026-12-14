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
    @State private var page = 0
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
            EvidenceMap(ids: chunk.map(\.id), places: result.places)
                .id(page)
                .frame(height: 310)
                .listRowInsets(EdgeInsets())
            Text(result.places ? (de ? "Besuchspunkte dieser Seite" : "Visits on this page") :
                 (de ? "Start–Ziel-Verbindungen dieser Seite. Kein tatsächlicher GPS-Verlauf." : "Endpoint connections on this page. Not recorded paths."))
                .font(.caption)
            }
            ForEach(chunk) { row in
                NavigationLink {
                    EvidenceMap(ids: [row.id], places: result.places).navigationTitle(row.text)
                } label: {
                    VStack(alignment: .leading) {
                        Text(row.date.formatted(date: .abbreviated, time: .shortened))
                        if !row.text.isEmpty { Text(row.text).font(.subheadline).foregroundStyle(row.issue ? Color.orange : Color.secondary) }
                    }
                }
            }
        }
        .navigationTitle(de ? "Treffer" : "Results")
        .navigationBarTitleDisplayMode(.inline)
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
    var body: some View {
        Group {
            if let report { EvidenceView(result: report) }
            else if failed { Text("Das hat nicht geklappt. Versuche es gleich noch einmal.") }
            else { ProgressView() }
        }
        .task {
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
