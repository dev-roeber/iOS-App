import Charts
import CoreLocation
import MapKit
import SwiftUI

/// Tab 2: Unified interactive map with live path, synced tracks, photo markers, privacy zones and track details.
@MainActor
struct MapTabView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel

    struct MapTrackLine: Identifiable {
        let id: String
        let coordinates: [CLLocationCoordinate2D]
    }

    @Environment(\.colorScheme) private var scheme
    @State private var camera: MapCameraPosition = .automatic
    @State private var lines: [MapTrackLine] = []
    @State private var showTracksSheet = false
    @State private var selectedPhoto: SyncModel.GalleryPhoto?
    @State private var selectedTrackID: UUID?
    @State private var confirmDeletePhoto: SyncModel.GalleryPhoto?
    @AppStorage("lh2gpx_map_style") private var mapStyleChoice = "standard"

    private var resolvedMapStyle: MapStyle {
        switch mapStyleChoice {
        case "hybrid": return .hybrid(elevation: .realistic)
        case "imagery": return .imagery(elevation: .realistic)
        default: return .standard(elevation: .realistic)
        }
    }

    private var mapStyleLabel: String {
        switch mapStyleChoice {
        case "hybrid": return "Hybrid"
        case "imagery": return "Satellit"
        default: return "Standard"
        }
    }

    private func cycleMapStyle() {
        switch mapStyleChoice {
        case "standard": mapStyleChoice = "hybrid"
        case "hybrid": mapStyleChoice = "imagery"
        default: mapStyleChoice = "standard"
        }
    }

    /// 0 is the newest tracks, -1 all of them, otherwise a year.
    @State private var period = 0
    @State private var heat = UserDefaults.standard.bool(forKey: "heat")
    @State private var localYears: Set<Int> = []
    @State private var localCount = 0
    @State private var heatLayers: [MKMultiPolyline] = []
    @State private var heatFocus = MKMapRect.null
    @State private var loadingLines = false
    @State private var tilted = false
    @State private var view = ViewMemory()

    /// Not a state: moving the map must not draw everything again.
    private final class ViewMemory { var camera: MapCamera? }

    private var chosen: [UUID] {
        let calendar = Calendar.current
        let list = sync.state.tracks.filter { _, track in
            guard track.loaded else { return false }
            guard period > 0 else { return true }
            return [track.first, track.last].contains { $0.map { calendar.component(.year, from: $0) == period } ?? false }
        }
        .sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
        .map(\.key)
        return period == 0 ? Array(list.prefix(60)) : list
    }

    private var years: [Int] {
        let calendar = Calendar.current
        return localYears.union(sync.state.tracks.values.compactMap { $0.last.map { calendar.component(.year, from: $0) } }).sorted(by: >)
    }

    private var trackCount: Int { sync.state.tracks.count + localCount }

    private var periodLabel: String { period == 0 ? "Neueste" : period == -1 ? "Alle Wege" : String(period) }

    private func tilt() {
        tilted.toggle()
        guard let now = view.camera else { return }
        withAnimation(.easeInOut(duration: 0.8)) {
            camera = .camera(MapCamera(centerCoordinate: now.centerCoordinate, distance: now.distance, heading: now.heading, pitch: tilted ? 60 : 0))
        }
    }

    private var validZones: [(id: UUID, center: CLLocationCoordinate2D, radius: CLLocationDistance)] {
        sync.state.zones.compactMap { key, z in
            let center = CLLocationCoordinate2D(latitude: z.lat, longitude: z.lon)
            let radius = CLLocationDistance(z.radius)
            guard CLLocationCoordinate2DIsValid(center), radius.isFinite, radius > 0 else { return nil }
            return (key, center, radius)
        }
    }

    private var validMapPhotos: [(photo: SyncModel.GalleryPhoto, coord: CLLocationCoordinate2D)] {
        sync.mapPhotos.prefix(120).compactMap { photo in
            guard let lat = photo.lat, let lon = photo.lon else { return nil }
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            guard CLLocationCoordinate2DIsValid(coord) else { return nil }
            return (photo, coord)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                if heat {
                    HeatmapView(layers: heatLayers, focus: heatFocus).ignoresSafeArea(edges: .horizontal)
                } else { Map(position: $camera) {
                    UserAnnotation()

                    ForEach(lines) { line in
                        MapPolyline(coordinates: line.coordinates)
                            .stroke(LHTheme.trackLine, lineWidth: 3)
                    }

                    ForEach(Array(model.routeSections().enumerated()), id: \.offset) { _, section in
                        MapPolyline(coordinates: section.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) })
                            .stroke(Color.orange, lineWidth: 4.5)
                    }

                    if sync.showZones {
                        ForEach(validZones, id: \.id) { item in
                            MapCircle(center: item.center, radius: item.radius)
                                .foregroundStyle(.red.opacity(0.14))
                                .stroke(.red.opacity(0.55), lineWidth: 1.5)
                        }
                    }

                    if sync.showPhotos {
                        ForEach(validMapPhotos, id: \.photo.id) { item in
                            Annotation("", coordinate: item.coord) {
                                Button { selectedPhoto = item.photo } label: {
                                    AsyncThumbnail(file: item.photo.file, size: 42, bordered: true)
                                }
                                .accessibilityLabel(item.photo.name ?? "Foto")
                            }
                        }
                    }
                }
                .mapStyle(resolvedMapStyle)
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                    MapScaleView()
                }
                .safeAreaPadding(.top, 52)
                .onMapCameraChange(frequency: .onEnd) { view.camera = $0.camera }
                }

                // Compact top overlay pills (never collide with Apple Maps logo or floating tab bar)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button { showTracksSheet = true } label: {
                            pill("list.bullet", trackCount == 1 ? "1 Strecke" : "\(trackCount) Strecken")
                        }
                        .accessibilityLabel(trackCount == 1 ? "Liste mit 1 Strecke" : "Liste mit \(trackCount) Strecken")
                        Menu {
                            Picker("Zeitraum", selection: $period) {
                                Text("Neueste").tag(0)
                                ForEach(years, id: \.self) { Text(String($0)).tag($0) }
                                Text("Alle Wege").tag(-1)
                            }
                        } label: { pill("calendar", periodLabel) }
                        .accessibilityLabel("Zeitraum: \(periodLabel)")
                        Button { heat.toggle() } label: { pill("flame.fill", "Heatmap", on: heat) }
                            .accessibilityAddTraits(heat ? .isSelected : [])
                        if !heat {
                            Button(action: tilt) { pill("mountain.2.fill", "3D", on: tilted) }
                                .accessibilityAddTraits(tilted ? .isSelected : [])
                            Button(action: cycleMapStyle) {
                                pill(mapStyleChoice == "standard" ? "map" : "globe.europe.africa.fill", mapStyleLabel)
                            }
                            .accessibilityLabel("Kartenstil wechseln: \(mapStyleLabel)")
                        }
                        if loadingLines { ProgressView().padding(8).background(.ultraThinMaterial, in: Circle()) }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .environment(\.colorScheme, heat ? .dark : scheme)
                }
                .padding(.top, 10)
            }
            .navigationTitle("Karte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Toggle(isOn: $sync.showPhotos) { Label("Fotos", systemImage: "photo") }
                        .toggleStyle(.button)
                    Toggle(isOn: $sync.showZones) { Label("Privatzonen", systemImage: "eye.slash") }
                        .toggleStyle(.button)
                    Button { Task { await sync.sync(manual: true) } } label: {
                        if sync.running {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(sync.running)
                    .accessibilityLabel("Mit Webkonto abgleichen")
                }
            }
            .task(id: "\(sync.revision) \(period) \(heat)") { await reloadLinesAsync() }
            .sheet(isPresented: $showTracksSheet) {
                NavigationStack {
                    TracksListView { id in
                        showTracksSheet = false
                        selectedTrackID = id
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Schließen") { showTracksSheet = false }
                        }
                    }
                }
            }
            .sheet(item: Binding(
                get: { selectedTrackID.map(TrackSelection.init) },
                set: { selectedTrackID = $0?.id }
            )) { item in
                NavigationStack {
                    TrackDetailView(trackID: item.id)
                }
            }
            .sheet(item: $selectedPhoto) { photo in
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 14) {
                            AsyncThumbnail(file: photo.file, size: nil)
                            if let name = photo.name, !name.isEmpty {
                                Text(name).font(.headline)
                            }
                            if let taken = photo.taken {
                                Label(taken.formatted(date: .abbreviated, time: .shortened), systemImage: "clock")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            if let lat = photo.lat, let lon = photo.lon {
                                Label(String(format: "%.5f, %.5f", lat, lon), systemImage: "mappin.and.ellipse")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            if photo.pendingUpload {
                                Label("Wartet auf Upload ins Webkonto", systemImage: "icloud.and.arrow.up")
                                    .font(.caption).foregroundStyle(.orange)
                            } else if photo.serverID != nil {
                                Button("Foto aus Webkonto löschen", role: .destructive) {
                                    confirmDeletePhoto = photo
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding()
                    }
                    .navigationTitle("Foto")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Fertig") { selectedPhoto = nil }
                        }
                    }
                    .confirmationDialog("Foto dauerhaft vom Server und allen Geräten löschen?",
                                        isPresented: Binding(get: { confirmDeletePhoto != nil }, set: { if !$0 { confirmDeletePhoto = nil } }),
                                        titleVisibility: .visible) {
                        Button("Löschen", role: .destructive) {
                            if let sid = confirmDeletePhoto?.serverID { sync.delete(photo: sid) }
                            confirmDeletePhoto = nil
                            selectedPhoto = nil
                        }
                        Button("Abbrechen", role: .cancel) { confirmDeletePhoto = nil }
                    }
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    private struct TrackSelection: Identifiable { let id: UUID }

    private func pill(_ icon: String, _ text: String, on: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .foregroundStyle(on ? LHTheme.onAccent : LHTheme.ink)
        .background(on ? AnyShapeStyle(LHTheme.accent) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
        .overlay(Capsule().stroke(LHTheme.line, lineWidth: 0.75))
    }

    private func reloadLinesAsync() async {
        guard let store = sync.store else { return }
        loadingLines = true
        defer { loadingLines = false }
        let ids = chosen, wanted = period, running = model.recordingID
        let uploaded = Set(sync.state.tracks.values.filter(\.loaded).compactMap(\.client))
        // What is not in the Webkonto yet belongs on the map, too.
        let found = await Task.detached(priority: .userInitiated) { () -> ([[TrackPoint]], Set<Int>, Int) in
            let calendar = Calendar.current
            let own = store.localRecordings().filter { $0.id != running && !uploaded.contains($0.id) }
            let year = { (r: LocalRecording) in r.last.map { calendar.component(.year, from: $0) } }
            return (own.filter { wanted <= 0 || year($0) == wanted }.map(\.points), Set(own.compactMap(year)), own.count)
        }.value
        guard !Task.isCancelled else { return }
        localYears = found.1
        localCount = found.2
        let local = wanted == 0 ? Array(found.0.prefix(60)) : found.0
        if heat {
            let tracks = await Self.read(ids, local: local, from: store, total: 120_000, most: 300)
            guard !Task.isCancelled else { return }
            // Everything on one screen would only show dots after a journey: begin with the newest ways.
            var rect = MKMapRect.null
            for point in tracks.prefix(30).joined().joined() {
                rect = rect.union(MKMapRect(origin: MKMapPoint(point), size: MKMapSize(width: 0, height: 0)))
            }
            heatFocus = rect
            heatLayers = HeatmapView.build(tracks)
            return
        }
        // One view per line: too many make the map slow or exhaust the memory.
        let tracks = await Self.read(ids, local: local, from: store, total: period == 0 ? 12_000 : 24_000, most: 240)
        guard !Task.isCancelled else { return }
        var built: [MapTrackLine] = []
        for (number, sections) in tracks.enumerated() {
            for (index, section) in sections.enumerated() where built.count < 600 {
                built.append(MapTrackLine(id: "\(number)-\(index)", coordinates: section))
            }
        }
        lines = built
    }

    /// Lines of the tracks in the same order, thinned out to about `total` points together.
    nonisolated private static func read(_ ids: [UUID], local: [[TrackPoint]], from store: SyncStore, total: Int,
                                         most: Int) async -> [[[CLLocationCoordinate2D]]] {
        let job = Task.detached(priority: .userInitiated) { () -> [[[CLLocationCoordinate2D]]] in
            let each = max(8, min(most, total / max(1, ids.count + local.count)))
            var left = total
            var result: [[[CLLocationCoordinate2D]]] = []
            for index in 0..<(local.count + ids.count) {
                if Task.isCancelled || left <= 0 { break }
                let sections = index < local.count ? lines(local[index]) : splitSegments(store.points(ids[index - local.count]))
                let count = sections.reduce(0) { $0 + $1.count }
                let kept = sections.map { downsample($0, maxCount: max(2, each * $0.count / max(1, count))) }
                left -= kept.reduce(0) { $0 + $1.count }
                if !kept.isEmpty { result.append(kept) }
            }
            return result
        }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }

    /// Never draw through a privacy gap, even if it lasted just a few seconds; drops invalid coordinates.
    nonisolated static func splitSegments(_ rows: [[Double?]]) -> [[CLLocationCoordinate2D]] {
        lines(rows.compactMap(TrackPoint.init))
    }

    nonisolated static func lines(_ points: [TrackPoint]) -> [[CLLocationCoordinate2D]] {
        TrackPoint.sections(points).compactMap { section in
            let valid = section
                .map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
                .filter { $0.latitude.isFinite && $0.longitude.isFinite && CLLocationCoordinate2DIsValid($0) }
            return valid.count >= 2 ? valid : nil
        }
    }

    /// Uniform stride downsampling preserving start and end coordinates for smooth MapKit rendering.
    nonisolated static func downsample(_ coords: [CLLocationCoordinate2D], maxCount: Int) -> [CLLocationCoordinate2D] {
        guard coords.count > maxCount, maxCount >= 2 else { return coords }
        var out: [CLLocationCoordinate2D] = []
        out.reserveCapacity(maxCount)
        let last = coords.count - 1
        let step = Double(last) / Double(maxCount - 1)
        for i in 0..<(maxCount - 1) {
            out.append(coords[Int((Double(i) * step).rounded())])
        }
        out.append(coords[last])
        return out
    }
}

// MARK: - Tracks List & Track Detail Sheet

@MainActor
struct TracksListView: View {
    @EnvironmentObject private var sync: SyncModel
    let onSelect: (UUID) -> Void
    @State private var query = ""
    @State private var pendingDelete: UUID?
    @State private var local: [LocalRecording] = []

    private var sortedTracks: [(UUID, SyncTrack)] {
        let all = sync.state.tracks.sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return all }
        let q = query.lowercased()
        return all.filter { trackID, trk in
            let name = sync.state.name(of: trackID) ?? ""
            let label = "\(name) \(trk.first?.formatted(date: .abbreviated, time: .shortened) ?? "")".lowercased()
            return label.contains(q)
        }
    }

    var body: some View {
        List {
            if !local.isEmpty && query.isEmpty {
                Section("Noch nicht im Webkonto") {
                    ForEach(local) { recording in
                        NavigationLink { LocalRecordingView(recording: recording) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(sync.state.names?[recording.id] ?? recording.first?.formatted(date: .abbreviated, time: .shortened) ?? "Ohne Datum").font(.headline)
                                Text(recording.rejected ? "Vom Server abgelehnt · \(recording.points.count) Punkte" : "Nur auf diesem iPhone · \(recording.points.count) Punkte")
                                    .font(.caption).foregroundStyle(recording.rejected ? .red : .orange)
                            }
                        }
                    }
                }
            }
            ForEach(sortedTracks, id: \.0) { id, trk in
                Button { onSelect(id) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sync.state.name(of: id) ?? trk.first?.formatted(date: .abbreviated, time: .shortened) ?? "Ohne Datum")
                                .font(.headline).foregroundStyle(.primary)
                            HStack(spacing: 8) {
                                Text("\(trk.points) Punkte")
                                if let first = trk.first, let last = trk.last, last > first {
                                    Text("· \(LHFormat.duration(last.timeIntervalSince(first)))")
                                }
                                if !trk.loaded { Text("· lädt …").foregroundStyle(.orange) }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .swipeActions {
                    Button("Löschen", role: .destructive) { pendingDelete = id }
                }
            }
        }
        .searchable(text: $query, prompt: "Name oder Datum suchen")
        .task(id: sync.revision) {
            guard let store = sync.store else { return }
            local = await Task.detached(priority: .userInitiated) { store.localRecordings() }.value
        }
        .overlay {
            if sortedTracks.isEmpty && (local.isEmpty || !query.isEmpty) {
                ContentUnavailableView("Keine Strecken", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                       description: Text("Starte eine Aufnahme, importiere eine Datei oder gleiche mit deinem Webkonto ab."))
            }
        }
        .navigationTitle("Strecken (\(sortedTracks.count))")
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
}

/// A recording that exists only on this iPhone: look at it, share it or throw it away.
@MainActor
struct LocalRecordingView: View {
    let recording: LocalRecording
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var data: TrackInsightData?
    @State private var sharing = false
    @State private var format: ExportFormat = .gpx
    @State private var file: URL?
    @State private var confirmDiscard = false
    @State private var naming = false
    @State private var newName = ""

    private var name: String? { sync.state.names?[recording.id] }

    var body: some View {
        List {
            if let data, !data.sections.isEmpty {
                TrackMap(data: data).listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 8, trailing: 4))
            }
            if let m = data?.metrics {
                Section("Messwerte") {
                    LabeledContent("Strecke", value: LHFormat.distance(m.distanceMetres, miles: sync.usesMiles))
                    LabeledContent("Dauer", value: LHFormat.duration(m.durationSeconds))
                    LabeledContent("In Bewegung", value: LHFormat.duration(m.movingSeconds))
                    LabeledContent("Aufstieg", value: LHFormat.altitude(m.ascentMetres, miles: sync.usesMiles))
                    LabeledContent("Punkte", value: "\(m.pointCount)")
                }
            }
            if let data {
                SplitsCard(insights: data.insights, miles: sync.usesMiles).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden).padding(.bottom, 8)
            }
            Section("Exportieren") {
                if data?.sections.isEmpty == false {
                    Button { sharing = true } label: { Label("Bild teilen", systemImage: "photo") }
                }
                Picker("Format", selection: $format) {
                    ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) }
                }
                if let file {
                    ShareLink(item: file) { Label("Teilen / sichern", systemImage: "square.and.arrow.up") }
                }
            }
            Section {
                Button("Aufnahme verwerfen", role: .destructive) { confirmDiscard = true }
                    .disabled(sync.running)
            } footer: {
                Text(recording.rejected
                     ? "Der Server hat diese Punkte abgelehnt. Sichere sie bei Bedarf als Datei."
                     : "Wird beim nächsten Abgleich ins Webkonto übertragen und bleibt bis dahin hier.")
            }
        }
        .navigationTitle(name ?? recording.first?.formatted(date: .abbreviated, time: .shortened) ?? "Aufnahme")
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
        .sheet(isPresented: $sharing) {
            if let data { SharePictureView(data: data, title: name ?? recording.first?.formatted(date: .long, time: .omitted) ?? "Strecke") }
        }
        .task { data = await TrackInsightData.make(recording.points, miles: sync.usesMiles) }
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
    @State private var sharing = false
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
                if let data, !data.sections.isEmpty { TrackMap(data: data, photos: relatedPhotos) }

                if let data {
                    let m = data.metrics
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        statBox("Strecke", LHFormat.distance(m.distanceMetres, miles: sync.usesMiles))
                        statBox("Dauer", LHFormat.duration(m.durationSeconds))
                        statBox("In Bewegung", LHFormat.duration(m.movingSeconds))
                        statBox("Ø Tempo", LHFormat.speed(m.averageSpeedKmh, miles: sync.usesMiles))
                        statBox("Aufstieg", LHFormat.altitude(m.ascentMetres, miles: sync.usesMiles))
                        statBox("Abstieg", LHFormat.altitude(m.descentMetres, miles: sync.usesMiles))
                        statBox("Max. Tempo", LHFormat.speed(m.maxSpeedKmh, miles: sync.usesMiles))
                        statBox("Punkte", "\(m.pointCount)")
                    }

                    if m.elevationProfile.count >= 2 {
                        let minAlt = m.elevationProfile.map(\.altitudeMetres).min() ?? 0
                        let maxAlt = m.elevationProfile.map(\.altitudeMetres).max() ?? 0
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Höhenprofil").font(.headline)
                                Spacer()
                                Text("Min \(LHFormat.altitude(minAlt, miles: sync.usesMiles)) · Max \(LHFormat.altitude(maxAlt, miles: sync.usesMiles))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Chart(m.elevationProfile) { sample in
                                AreaMark(
                                    x: .value("Distanz", sync.usesMiles ? sample.distanceMetres / 1609.344 : sample.distanceMetres / 1000),
                                    y: .value("Höhe", sync.usesMiles ? sample.altitudeMetres * 3.28084 : sample.altitudeMetres)
                                )
                                .foregroundStyle(.linearGradient(colors: [.green.opacity(0.45), .green.opacity(0.05)], startPoint: .top, endPoint: .bottom))
                                LineMark(
                                    x: .value("Distanz", sync.usesMiles ? sample.distanceMetres / 1609.344 : sample.distanceMetres / 1000),
                                    y: .value("Höhe", sync.usesMiles ? sample.altitudeMetres * 3.28084 : sample.altitudeMetres)
                                )
                                .foregroundStyle(LHTheme.accent)
                            }
                            .frame(height: 170)
                        }
                        .trackerCard()
                    }

                    SplitsCard(insights: data.insights, miles: sync.usesMiles)

                    if !data.sections.isEmpty {
                        Button { sharing = true } label: { Label("Bild teilen", systemImage: "photo").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).disabled(sync.state.pendingPrivacyChange)
                    }
                } else {
                    ProgressView("Strecke wird geladen …")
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
            .padding()
        }
        .background(LHTheme.bg)
        .navigationTitle(sync.state.name(of: trackID) ?? track?.first?.formatted(date: .abbreviated, time: .omitted) ?? "Strecke")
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
        .sheet(isPresented: $sharing) {
            if let data {
                SharePictureView(data: data, title: sync.state.name(of: trackID) ?? track?.first?.formatted(date: .long, time: .omitted) ?? "Strecke")
            }
        }
        .task(id: "\(sync.revision) \(sync.usesMiles)") {
            exportURL = nil
            guard track?.loaded == true, let store = sync.store else { data = nil; return }
            let points = await Task.detached(priority: .userInitiated) { store.points(trackID).compactMap(TrackPoint.init) }.value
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

    private func statBox(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }
}
