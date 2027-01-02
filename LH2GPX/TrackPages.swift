import CoreLocation
import SwiftUI

// List of the tracks and the page of one track.

/// Small picture and length of a track, worked out once.
actor TrackOutlines {
    struct Outline: Sendable { let shape: [Double]; let metres: Double }
    static let shared = TrackOutlines()
    private var known: [String: Outline] = [:]

    func outline(_ id: UUID, count: Int, points: @Sendable () -> [TrackPoint], ways: (@Sendable () -> [Way])? = nil) -> Outline? {
        let key = "\(id) \(count)"
        if let found = known[key] { return found }
        guard !Task.isCancelled else { return nil }
        if count >= SyncStore.longTrack, let ways {
            let list = ways()
            guard !list.isEmpty else { return nil }
            let places = list.flatMap { way in stride(from: 0, to: way.places.count - 1, by: 2).map { (Double(way.places[$0]), Double(way.places[$0 + 1])) } }
            let outline = Outline(shape: RouteShape.make(places.map { (lat: $0.0, lon: $0.1) }, maxCount: 40), metres: list.reduce(0) { $0 + $1.metres })
            known[key] = outline
            return outline
        }
        let list = points()
        guard !list.isEmpty else { return nil }
        let outline = Outline(shape: RouteShape.make(list.map { ($0.lat, $0.lon) }, maxCount: 40), metres: TrackAnalytics.summarize(list).distanceMetres)
        known[key] = outline
        return outline
    }
}

private struct TrackRow: View {
    let id: UUID
    let title: String
    let detail: String
    let count: Int
    var tint = Color.secondary
    var ways: (@Sendable () -> [Way])?
    let points: @Sendable () -> [TrackPoint]
    @EnvironmentObject private var sync: SyncModel
    @State private var outline: TrackOutlines.Outline?

    var body: some View {
        HStack(spacing: 12) {
            Canvas { context, size in
                guard let shape = outline?.shape, shape.count >= 4 else { return }
                let room = min(size.width, size.height) - 12
                var path = Path()
                for index in stride(from: 0, to: shape.count - 1, by: 2) {
                    let place = CGPoint(x: 6 + shape[index] * room, y: 6 + shape[index + 1] * room)
                    if index == 0 { path.move(to: place) } else { path.addLine(to: place) }
                }
                context.stroke(path, with: .color(LHTheme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 52, height: 52)
            .background(LHTheme.surface2, in: RoundedRectangle(cornerRadius: 12))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(LHTheme.ink).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(tint).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let outline {
                Text(LHFormat.distance(outline.metres, miles: sync.usesMiles)).font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(LHTheme.ink)
            }
        }
        .contentShape(Rectangle())
        .task(id: count) { outline = await TrackOutlines.shared.outline(id, count: count, points: points, ways: ways) }
    }
}

@MainActor
struct TracksListView: View {
    @EnvironmentObject private var sync: SyncModel
    let onSelect: (UUID) -> Void
    @State private var query = ""
    @State private var pendingDelete: UUID?
    @State private var local: [LocalRecording] = []
    @ObservedObject private var shelf = TourShelf.shared

    private struct Month: Identifiable {
        let id: Date
        var tracks: [(id: UUID, track: SyncTrack)]
    }

    private func matches(_ name: String?, _ date: Date?) -> Bool {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty else { return true }
        return "\(name ?? "") \(date?.formatted(date: .long, time: .shortened) ?? "") \(date?.formatted(date: .numeric, time: .omitted) ?? "")"
            .localizedStandardContains(wanted)
    }

    private var months: [Month] {
        let calendar = Calendar.current
        var result: [Month] = []
        for (id, track) in sync.state.tracks.sorted(by: { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) })
        where matches(sync.state.name(of: id), track.first) {
            let month = calendar.dateInterval(of: .month, for: track.last ?? .distantPast)?.start ?? .distantPast
            if result.last?.id == month { result[result.count - 1].tracks.append((id, track)) } else { result.append(Month(id: month, tracks: [(id, track)])) }
        }
        return result
    }

    private var own: [LocalRecording] { local.filter { matches(sync.state.names?[$0.id], $0.first) } }

    var body: some View {
        let months = months, own = own, tours = shelf.tours.filter { matches($0.name, nil) }
        List {
            if !tours.isEmpty {
                Section {
                    ForEach(tours) { tour in
                        Button { FollowModel.shared.start(tour) } label: {
                            TrackRow(id: tour.id, title: tour.name, detail: "Antippen zum Folgen", count: tour.places.count / 2) {
                                // Only for outline and length; five minutes apart, so that no step looks too fast.
                                stride(from: 0, to: tour.places.count - 1, by: 2).map {
                                    TrackPoint(segment: 0, seq: $0 / 2, time: Date(timeIntervalSince1970: Double($0) * 149), lat: tour.places[$0], lon: tour.places[$0 + 1], altitude: nil)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions { Button("Löschen", role: .destructive) { shelf.remove(tour.id) } }
                    }
                } header: { Text("Geplante Touren") } footer: { Text("Aus Dateien ohne Uhrzeit, nur auf diesem iPhone.") }
            }
            if !own.isEmpty {
                Section("Noch nicht im Webkonto") {
                    ForEach(own) { recording in
                        NavigationLink { LocalRecordingView(recording: recording) } label: {
                            TrackRow(id: recording.id, title: sync.state.names?[recording.id] ?? date(recording.first),
                                     detail: recording.rejected ? "Vom Server abgelehnt" : "Nur auf diesem Gerät",
                                     count: recording.points.count, tint: recording.rejected ? .red : .orange) { recording.points }
                        }
                    }
                }
            }
            ForEach(months) { month in
                Section(month.id == .distantPast ? "Ohne Datum" : month.id.formatted(.dateTime.month(.wide).year())) {
                    ForEach(month.tracks, id: \.id) { id, track in row(id, track) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(LHTheme.bg)
        .searchable(text: $query, prompt: "Name oder Datum suchen")
        .task(id: sync.dataKey) {
            guard let store = sync.store else { return }
            local = await Task.detached(priority: .userInitiated) { store.localRecordings() }.value
        }
        .overlay {
            if months.isEmpty && own.isEmpty && tours.isEmpty {
                ContentUnavailableView("Keine Strecken", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                       description: Text(query.isEmpty ? "Starte eine Aufnahme, importiere eine Datei oder gleiche mit deinem Webkonto ab."
                                                                       : "Versuche einen anderen Namen oder ein Datum wie „März 2026“."))
            }
        }
        .navigationTitle("Strecken")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Strecke dauerhaft aus dem Webkonto löschen?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                if let id = pendingDelete { sync.delete(track: id) }
                pendingDelete = nil
            }
            Button("Abbrechen", role: .cancel) { pendingDelete = nil }
        }
    }

    private func date(_ date: Date?) -> String { date?.formatted(date: .abbreviated, time: .shortened) ?? "Ohne Datum" }

    private func row(_ id: UUID, _ track: SyncTrack) -> some View {
        let name = sync.state.name(of: id), store = sync.store
        let time = track.isHistory ? "Import" : track.first.flatMap { first in track.last.map { LHFormat.duration($0.timeIntervalSince(first)) } }
        // An import of many years is one track; the day it begins says little.
        let span = track.isHistory ? track.years().map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound) bis \($0.upperBound)" } : nil
        let when = span ?? date(track.first)
        let parts = [name == nil ? nil : when, time, track.loaded ? nil : "wird noch geladen"].compactMap { $0 }
        return Button { onSelect(id) } label: {
            TrackRow(id: id, title: name ?? when, detail: parts.joined(separator: " · "), count: track.loaded ? track.points : -1, ways: { store?.ways(id) ?? [] }) {
                store?.trackPoints(id) ?? []
            }
        }
        .buttonStyle(.plain)
        .swipeActions { Button("Löschen", role: .destructive) { pendingDelete = id } }
    }
}

// MARK: - Everything about one track

/// Map, 3D, values and profiles; the same for tracks of the account and recordings on the phone.
@MainActor
struct TrackOverview: View {
    let data: TrackInsightData
    let title: String
    var photos: [SyncModel.GalleryPhoto] = []
    /// While a privacy zone is on its way no picture may leave the phone.
    var locked = false
    /// A history of many years is no way to walk again.
    var follows = true
    @EnvironmentObject private var sync: SyncModel
    @State private var spot: Double?
    @State private var page: Page?

    private enum Page: String, Identifiable { case flight, relief, picture; var id: String { rawValue } }

    var body: some View {
        let m = data.metrics, miles = sync.usesMiles
        CardColumns {
            if !data.sections.isEmpty { TrackMap(data: data, photos: photos, spot: spot) }
            if !data.sections.isEmpty { actions }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                value("Strecke", LHFormat.distance(m.distanceMetres, miles: miles), "point.topleft.down.to.point.bottomright.curvepath")
                value("Dauer", LHFormat.duration(m.durationSeconds), "clock")
                value("In Bewegung", LHFormat.duration(m.movingSeconds), "figure.walk")
                value("Ø Tempo", LHFormat.speed(m.averageSpeedKmh, miles: miles), "speedometer")
                value("Aufstieg", LHFormat.altitude(m.ascentMetres, miles: miles), "arrow.up.right")
                value("Abstieg", LHFormat.altitude(m.descentMetres, miles: miles), "arrow.down.right")
                value("Max. Tempo", LHFormat.speed(m.maxSpeedKmh, miles: miles), "gauge.with.dots.needle.67percent")
                value("Punkte", m.pointCount.formatted(), "mappin.and.ellipse")
            }
            ElevationCard(metrics: m, miles: miles, spot: $spot)
            SplitsCard(insights: data.insights, miles: miles, spot: $spot)
        }
        .sensoryFeedback(.selection, trigger: page)
        .fullScreenCover(item: $page) { page in
            switch page {
            case .flight: if let flight = data.flight { FlightView(path: flight, title: title, miles: miles) }
            case .relief: if let relief = data.relief { TrackReliefView(relief: relief, title: title, miles: miles) }
            case .picture: SharePictureView(data: data, title: title)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if data.flight != nil { action("Abfliegen", "airplane", .flight) }
            if data.relief != nil { action("Höhenrelief", "mountain.2.fill", .relief) }
            action("Bild teilen", "photo", .picture).disabled(locked)
            if follows {
                Button {
                    let list = data.sections.flatMap { $0 }.map { (lat: $0.lat, lon: $0.lon) }
                    if let route = FollowRoute(name: title, places: list) { FollowModel.shared.start(route) }
                } label: { tile("Folgen", "signpost.right.fill") }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint("Zeigt den Weg auf der Karte und wie weit es noch ist.")
            }
        }
    }

    private func action(_ title: String, _ icon: String, _ target: Page) -> some View {
        Button { page = target } label: { tile(title, icon, strong: target == .flight) }.buttonStyle(PressableStyle())
    }

    private func tile(_ title: String, _ icon: String, strong: Bool = false) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3).frame(height: 24)
            Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12).padding(.horizontal, 4)
        .foregroundStyle(strong ? LHTheme.onAccent : LHTheme.ink)
        .background(strong ? LHTheme.accent : LHTheme.accentSoft, in: RoundedRectangle(cornerRadius: LHTheme.Radius.card))
    }

    private func value(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct LocalRecordingView: View {
    let recording: LocalRecording
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var data: TrackInsightData?
    @State private var format: ExportFormat = .gpx
    @State private var file: URL?
    @State private var confirmDiscard = false
    @State private var trims = false
    @State private var trimming = false
    @State private var naming = false
    @State private var newName = ""

    private var name: String? { sync.state.names?[recording.id] }
    private var shownTitle: String { name ?? recording.first?.formatted(date: .abbreviated, time: .shortened) ?? "Aufnahme" }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let data { TrackOverview(data: data, title: shownTitle); SameWayCard(track: recording.id) } else { ProgressView("Strecke wird geladen …").padding(.top, 60) }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Exportieren").font(.headline)
                    Picker("Format", selection: $format) { ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) } }
                        .pickerStyle(.segmented)
                    if let file {
                        ShareLink(item: file) { Label("Teilen / sichern", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).foregroundStyle(LHTheme.onAccent)
                    }
                    Divider()
                    Text(recording.rejected
                         ? "Der Server hat diese Punkte abgelehnt. Sichere sie bei Bedarf als Datei."
                         : "Wird beim nächsten Abgleich ins Webkonto übertragen und bleibt bis dahin hier.")
                        .font(.caption).foregroundStyle(.secondary)
                    if trims { Button("Anfang und Ende kürzen", systemImage: "scissors") { trimming = true }.disabled(sync.running) }
                    Button("Aufnahme verwerfen", role: .destructive) { confirmDiscard = true }.disabled(sync.running)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .trackerCard()
            }
            .pageWidth()
            .padding()
        }
        .background(LHTheme.bg)
        .navigationTitle(shownTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Umbenennen", systemImage: "pencil") { newName = name ?? ""; naming = true }
        }
        .alert("Aufnahme umbenennen", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Sichern") { sync.rename(recording.id, to: newName) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Der Name steht auch in exportierten Dateien. Leer lassen, um das Datum zu zeigen.")
        }
        .task { data = await TrackInsightData.make(recording.points, miles: sync.usesMiles) }
        .task(id: sync.dataKey) { trims = !recording.rejected && recording.points.count > 2 && sync.store?.canTrim(recording.id) == true }
        .sheet(isPresented: $trimming) { TrimView(recording: recording) { dismiss() } }
        .task(id: "\(format.rawValue) \(name ?? "")") {
            file = nil
            file = await sync.exportLocal(recording, format: format)
        }
        .confirmationDialog("Diese Aufnahme endgültig löschen? Sie ist nicht im Webkonto.",
                            isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { sync.discard(recording); dismiss() }
            Button("Abbrechen", role: .cancel) {}
        }
    }
}

@MainActor
struct TrackDetailView: View {
    let trackID: UUID
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss

    @State private var data: TrackInsightData?
    /// Height of the half-open sheet on the map.
    static let small = PresentationDetent.height(170)
    @State private var flying = false
    @State private var naming = false
    @State private var newName = ""
    @State private var exportURL: URL?
    @State private var exporting = false
    @State private var exportFormat: ExportFormat = .gpx
    @State private var confirmDelete = false

    private var track: SyncTrack? { sync.state.tracks[trackID] }

    private var relatedPhotos: [SyncModel.GalleryPhoto] {
        guard let start = track?.first, let end = track?.last else { return [] }
        let lo = start.addingTimeInterval(-900)
        let hi = end.addingTimeInterval(900)
        return sync.allPhotos.filter { p in
            guard let t = p.taken else { return false }
            return t >= lo && t <= hi
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let data {
                    TrackOverview(data: data, title: title, photos: relatedPhotos, locked: sync.state.pendingPrivacyChange, follows: track?.isHistory != true)
                    SameWayCard(track: trackID)
                } else {
                    ProgressView("Strecke wird geladen …").frame(maxWidth: .infinity)
                }

                if !relatedPhotos.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Fotos entlang der Strecke (\(relatedPhotos.count))").font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(relatedPhotos) { photo in
                                    AsyncThumbnail(file: photo.file, size: 78)
                                }
                            }
                        }
                    }
                    .trackerCard()
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Exportieren").font(.headline)
                    Picker("Format", selection: $exportFormat) {
                        ForEach(ExportFormat.allCases) { f in Text(f.displayName).tag(f) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: exportFormat) { _, _ in
                        exportURL = nil
                    }
                    if let url = exportURL, !sync.running, !sync.state.pendingPrivacyChange {
                        ShareLink(item: url) {
                            Label("Als \(exportFormat.displayName) teilen / sichern", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button {
                            exporting = true
                            Task {
                                exportURL = await sync.exportTracksAsync([trackID], format: exportFormat)
                                exporting = false
                            }
                        } label: {
                            if exporting {
                                ProgressView("Export wird erstellt …")
                                    .frame(maxWidth: .infinity)
                            } else {
                                Label("Als \(exportFormat.displayName) vorbereiten", systemImage: "doc.badge.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(exporting || sync.running || sync.state.pendingPrivacyChange || track?.loaded != true)
                    }
                }
                .trackerCard()

                Button("Strecke aus Webkonto löschen", role: .destructive) { confirmDelete = true }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity)
            }
            .pageWidth()
            .padding()
        }
        .background(LHTheme.bg)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            ToolbarItem(placement: .topBarLeading) {
                Button("Umbenennen", systemImage: "pencil") { newName = sync.state.name(of: trackID) ?? ""; naming = true }
            }
        }
        .alert("Strecke umbenennen", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Sichern") { sync.rename(track?.client ?? trackID, to: newName) }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Der Name steht auch in exportierten Dateien. Leer lassen, um das Datum zu zeigen.")
        }
        .fullScreenCover(isPresented: $flying) {
            if let flight = data?.flight { FlightView(path: flight, title: title, miles: sync.usesMiles) }
        }
        .task(id: "\(sync.dataKey) \(sync.usesMiles)") {
            exportURL = nil
            guard track?.loaded == true, let store = sync.store else { data = nil; return }
            let points = await Task.detached(priority: .userInitiated) { store.trackPoints(trackID) }.value
            let result = await TrackInsightData.make(points, miles: sync.usesMiles)
            guard !Task.isCancelled, track?.loaded == true else { return }
            data = result
        }
        .confirmationDialog("Strecke dauerhaft aus dem Webkonto und allen Geräten löschen?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) {
                sync.delete(track: trackID)
                dismiss()
            }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    private var title: String { sync.state.name(of: trackID) ?? track?.first?.formatted(date: .abbreviated, time: .omitted) ?? "Strecke" }

    /// What the half-open sheet on the map shows.
    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(data.map { LHFormat.distance($0.metrics.distanceMetres, miles: sync.usesMiles) } ?? "–")
                    .font(.system(.title, design: .rounded).bold()).monospacedDigit()
                Text([track?.first?.formatted(date: .abbreviated, time: .shortened), data.map { LHFormat.duration($0.metrics.durationSeconds) }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if data?.flight != nil {
                Button { flying = true } label: { Label("Abfliegen", systemImage: "airplane") }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).foregroundStyle(LHTheme.onAccent)
            }
        }
    }
}
