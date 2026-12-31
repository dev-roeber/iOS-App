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

    private var validLiveCoords: [CLLocationCoordinate2D] {
        model.sessionPoints
            .map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            .filter { CLLocationCoordinate2DIsValid($0) }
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
                Map(position: $camera) {
                    UserAnnotation()

                    ForEach(lines) { line in
                        MapPolyline(coordinates: line.coordinates)
                            .stroke(LHTheme.trackLine, lineWidth: 3)
                    }

                    if validLiveCoords.count >= 2 {
                        MapPolyline(coordinates: validLiveCoords)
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

                // Compact top overlay pills (never collide with Apple Maps logo or floating tab bar)
                HStack(spacing: 8) {
                    Button { showTracksSheet = true } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "list.bullet")
                            Text(sync.state.tracks.count > 60
                                 ? "60 / \(sync.state.tracks.count) Strecken · \(sync.mapPhotos.count) Fotos"
                                 : "\(sync.state.tracks.count) Strecken · \(sync.mapPhotos.count) Fotos")
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(LHTheme.line, lineWidth: 0.75))
                    }
                    Button(action: cycleMapStyle) {
                        HStack(spacing: 5) {
                            Image(systemName: mapStyleChoice == "standard" ? "map" : "globe.europe.africa.fill")
                            Text(mapStyleLabel)
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().stroke(LHTheme.line, lineWidth: 0.75))
                    }
                    .accessibilityLabel("Kartenstil wechseln: \(mapStyleLabel)")
                }
                .padding(.horizontal, 12)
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
            .task(id: sync.revision) { await reloadLinesAsync() }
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

    private func reloadLinesAsync() async {
        guard let store = sync.store else { return }
        // Bound tracks and total rendered vertices to prevent MapKit/Metal OOM crashes on large accounts.
        let ids = sync.state.tracks.filter(\.value.loaded)
            .sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
            .prefix(60)
            .map(\.key)
        let built: [MapTrackLine] = await Task.detached(priority: .userInitiated) {
            let maxTotalPoints = 12_000
            let maxPointsPerSegment = 240
            var totalPoints = 0
            var result: [MapTrackLine] = []
            for id in ids {
                if Task.isCancelled || totalPoints >= maxTotalPoints { break }
                let chunks = Self.splitSegments(store.points(id))
                for (idx, coords) in chunks.enumerated() where coords.count >= 2 {
                    if totalPoints >= maxTotalPoints { break }
                    let budget = min(maxPointsPerSegment, maxTotalPoints - totalPoints)
                    guard budget >= 2 else { break }
                    let sampled = Self.downsample(coords, maxCount: budget)
                    guard sampled.count >= 2 else { continue }
                    totalPoints += sampled.count
                    result.append(MapTrackLine(id: "\(id.uuidString)-\(idx)", coordinates: sampled))
                }
            }
            return result
        }.value
        guard !Task.isCancelled else { return }
        lines = built
    }

    /// Never draw through a privacy gap, even if it lasted just a few seconds; drops invalid coordinates.
    nonisolated static func splitSegments(_ rows: [[Double?]]) -> [[CLLocationCoordinate2D]] {
        TrackPoint.sections(rows.compactMap(TrackPoint.init)).compactMap { section in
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
        return all.filter { _, trk in
            let name = trk.client.flatMap { sync.state.names?[$0] } ?? ""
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
                            Text(trk.client.flatMap { sync.state.names?[$0] } ?? trk.first?.formatted(date: .abbreviated, time: .shortened) ?? "Ohne Datum")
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
    @State private var metrics: TrackMetrics?
    @State private var lines: [[CLLocationCoordinate2D]] = []
    @State private var format: ExportFormat = .gpx
    @State private var file: URL?
    @State private var confirmDiscard = false
    @State private var naming = false
    @State private var newName = ""

    private var name: String? { sync.state.names?[recording.id] }

    var body: some View {
        List {
            if !lines.isEmpty {
                Map {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        MapPolyline(coordinates: line).stroke(Color.orange, lineWidth: 4)
                    }
                }
                .frame(height: 230)
                .listRowInsets(EdgeInsets())
            }
            if let m = metrics {
                Section("Messwerte") {
                    LabeledContent("Strecke", value: LHFormat.distance(m.distanceMetres, miles: sync.usesMiles))
                    LabeledContent("Dauer", value: LHFormat.duration(m.durationSeconds))
                    LabeledContent("In Bewegung", value: LHFormat.duration(m.movingSeconds))
                    LabeledContent("Aufstieg", value: LHFormat.altitude(m.ascentMetres, miles: sync.usesMiles))
                    LabeledContent("Punkte", value: "\(m.pointCount)")
                }
            }
            Section("Exportieren") {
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
            Text("Der Name bleibt auf diesem iPhone und steht in exportierten Dateien. Leer lassen, um das Datum zu zeigen.")
        }
        .task {
            let points = recording.points
            let result = await Task.detached(priority: .userInitiated) {
                let lines = TrackPoint.sections(points).filter { $0.count >= 2 }.prefix(60).map { section in
                    MapTabView.downsample(section.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }, maxCount: 1000)
                }
                return (TrackAnalytics.summarize(points), Array(lines))
            }.value
            metrics = result.0
            lines = result.1
        }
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

    @State private var metrics: TrackMetrics?
    @State private var segments: [[CLLocationCoordinate2D]] = []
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
                if !segments.isEmpty {
                    Map {
                        ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                            MapPolyline(coordinates: seg)
                                .stroke(LHTheme.trackLine, lineWidth: 4)
                        }
                        ForEach(relatedPhotos) { photo in
                            if let lat = photo.lat, let lon = photo.lon {
                                Annotation("", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)) {
                                    AsyncThumbnail(file: photo.file, size: 34, bordered: true)
                                }
                            }
                        }
                    }
                    .frame(height: 230)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                if let m = metrics {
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
        .navigationTitle(track?.first?.formatted(date: .abbreviated, time: .omitted) ?? "Strecke")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
        }
        .task(id: sync.revision) {
            exportURL = nil
            metrics = nil
            segments = []
            guard track?.loaded == true else { return }
            guard let store = sync.store else { return }
            let result = await Task.detached(priority: .userInitiated) {
                let rows = store.points(trackID)
                return (TrackAnalytics.summarize(rows: rows), MapTabView.splitSegments(rows))
            }.value
            guard !Task.isCancelled, track?.loaded == true else { return }
            metrics = result.0
            segments = result.1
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
