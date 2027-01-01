import Charts
import CoreLocation
import MapKit
import SwiftUI

/// Tab 2: the map fills the screen. Top left what is shown, on the right how it is shown, at the bottom the recording.
@MainActor
struct MapTabView: View {
    /// Not observed: otherwise every new position would draw the whole map again.
    let model: TrackerModel
    @EnvironmentObject private var sync: SyncModel

    struct Line: Identifiable {
        let id: String
        let track: UUID
        let local: Bool
        /// Set for a piece of a long history: it opens the day instead of the whole.
        let day: Date?
        let coordinates: [CLLocationCoordinate2D]
    }

    enum Page: Identifiable {
        case tracks, layers, track(UUID), local(LocalRecording), photo(SyncModel.GalleryPhoto)
        var id: String {
            switch self {
            case .tracks: return "tracks"
            case .layers: return "layers"
            case .track(let id): return id.uuidString
            case .local(let recording): return recording.id.uuidString
            case .photo(let photo): return photo.id.uuidString
            }
        }
    }

    @AppStorage("lh2gpx_map_style") private var style = MapLook.standard.rawValue
    @AppStorage("lh2gpx_tempo_colors") private var tempo = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var scope
    @State private var camera: MapCameraPosition = .automatic
    @State private var lines: [Line] = []
    @State private var page: Page?
    @State private var detent: PresentationDetent = TrackDetailView.small
    /// The chosen track with its tempo colors.
    @State private var chosenPieces: [(id: Int, level: Int, coordinates: [CLLocationCoordinate2D])] = []
    /// 0 is the newest tracks, -1 all of them, otherwise a year.
    @State private var period = 0
    @State private var recording = false
    @State private var heat = UserDefaults.standard.bool(forKey: "heat")
    @State private var localYears: Set<Int> = []
    @State private var localCount = 0
    @State private var heatLayers: [MKMultiPolyline] = []
    @State private var heatFocus = MKMapRect.null
    @State private var heatFits = 0
    @State private var loading = false
    /// Short ways left out because there are too many.
    @State private var hidden = 0
    @State private var framed = 0
    @EnvironmentObject private var notices: NoticeCenter
    @State private var tilted = false
    @State private var full = false
    /// The camera follows the recording and turns with the direction of travel.
    @State private var turning = false
    @State private var view = ViewMemory()
    @StateObject private var live = LiveRoute()

    /// Not a state: moving the map must not draw everything again.
    private final class ViewMemory { var camera: MapCamera? }

    private var chosenID: UUID? {
        switch page {
        case .track(let id): return id
        case .local(let recording): return recording.id
        default: return nil
        }
    }

    /// Tracks that touch the period, the newest first. "Neueste" leaves out long histories unless there is nothing else.
    private var chosen: [UUID] {
        let all = sync.state.tracks.sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
        if period == 0 {
            let single = all.filter { $0.value.loaded && !$0.value.isHistory }
            return (single.isEmpty ? all.filter(\.value.loaded) : single).prefix(60).map(\.key)
        }
        return all.filter { $0.value.loaded && touches($0.value) }.map(\.key)
    }

    private func touches(_ track: SyncTrack) -> Bool { period <= 0 || track.years()?.contains(period) ?? false }

    private var missing: Int { sync.state.tracks.values.filter { !$0.loaded && $0.points > 0 && touches($0) }.count }

    /// The list of the statistics knows the years exactly; without it every year a track spans.
    private var years: [Int] {
        if sync.allStats["years"] != nil { return localYears.union(sync.availableYears).sorted(by: >) }
        return localYears.union(sync.state.tracks.values.compactMap { $0.years() }.flatMap { Array($0) }).sorted(by: >)
    }

    private var trackCount: Int { sync.state.tracks.count + localCount }

    var body: some View {
        NavigationStack {
            content
                .ignoresSafeArea()
                .overlay(alignment: .topLeading) { VStack(alignment: .leading, spacing: 8) { choices; missingHint } }
                .overlay(alignment: .topTrailing) { tools }
                .overlay(alignment: .bottom) { MapLiveBar(model: model) }
                .mapScope(scope)
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(full ? .hidden : .automatic, for: .tabBar)
                .navigationTitle("Karte")
        }
        .following(live, of: model)
        .onReceive(model.$tracking.removeDuplicates()) { now in
            recording = now
            if !now, turning { turning = false }
        }
        .onReceive(live.$lines) { turn(along: $0) }
        .onReceive(notices.$place) { area in
            guard let area else { return }
            Task { show(area) }
        }
        // Touching the map takes over.
        .onChange(of: camera.positionedByUser) { _, byHand in if byHand { turning = false } }
        .task(id: "\(sync.dataKey) \(period) \(heat)") { await reload() }
        .task(id: chosenID) { await loadChosen() }
        .sheet(item: $page) { sheet($0) }
        .sensoryFeedback(.selection, trigger: page?.id)
    }

    // MARK: Map

    @ViewBuilder
    private var content: some View {
        if heat {
            HeatmapView(layers: heatLayers, focus: heatFocus, fits: heatFits, lift: recording ? 76 : 0, look: MapLook(rawValue: style) ?? .standard)
        } else {
            MapReader { proxy in
                map.onTapGesture { place in
                    guard let here = proxy.convert(place, from: .local), let edge = proxy.convert(CGPoint(x: place.x + 22, y: place.y), from: .local)
                    else { return }
                    choose(near: here, within: MKMapPoint(here).distance(to: MKMapPoint(edge)))
                }
            }
        }
    }

    private var map: some View {
        Map(position: $camera, scope: scope) {
            UserAnnotation()
            ForEach(lines) { line in
                MapPolyline(coordinates: line.coordinates)
                    .stroke(LHTheme.trackLine.opacity(chosenID == nil || chosenID == line.track ? 1 : 0.35), lineWidth: 3)
            }
            ForEach(chosenPieces, id: \.id) { piece in
                MapPolyline(coordinates: piece.coordinates).stroke(tempo ? TempoColor.all[piece.level] : Color.orange, lineWidth: 6)
            }
            ForEach(Array(live.lines.enumerated()), id: \.offset) { _, line in
                MapPolyline(coordinates: line).stroke(Color.orange, lineWidth: 5)
            }
            if sync.showZones {
                ForEach(zones, id: \.id) { zone in
                    MapCircle(center: zone.center, radius: zone.radius)
                        .foregroundStyle(.red.opacity(0.14)).stroke(.red.opacity(0.55), lineWidth: 1.5)
                }
            }
            if sync.showPhotos {
                ForEach(photos, id: \.photo.id) { item in
                    Annotation("", coordinate: item.place) {
                        Button { page = .photo(item.photo) } label: { AsyncThumbnail(file: item.photo.file, size: 42, bordered: true) }
                            .accessibilityLabel(item.photo.name ?? "Foto")
                    }
                }
            }
        }
        .mapStyle((MapLook(rawValue: style) ?? .standard).style)
        .mapControls { MapScaleView() }
        // Keeps Apple's mark, the scale and the fitted tracks clear of the controls.
        .safeAreaPadding(EdgeInsets(top: 110, leading: 8, bottom: (full ? 24 : 92) + (recording ? 76 : 0), trailing: 62))
        .onMapCameraChange(frequency: .onEnd) { view.camera = $0.camera }
    }

    private var zones: [(id: UUID, center: CLLocationCoordinate2D, radius: CLLocationDistance)] {
        sync.state.zones.compactMap { key, zone in
            let center = CLLocationCoordinate2D(latitude: zone.lat, longitude: zone.lon), radius = CLLocationDistance(zone.radius)
            guard CLLocationCoordinate2DIsValid(center), radius.isFinite, radius > 0 else { return nil }
            return (key, center, radius)
        }
    }

    private var photos: [(photo: SyncModel.GalleryPhoto, place: CLLocationCoordinate2D)] {
        sync.mapPhotos.prefix(120).compactMap { photo in
            guard let lat = photo.lat, let lon = photo.lon else { return nil }
            let place = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            return CLLocationCoordinate2DIsValid(place) ? (photo, place) : nil
        }
    }

    // MARK: Controls

    private var choices: some View {
        HStack(spacing: 8) {
            Button { page = .tracks } label: { pill("list.bullet", "Strecken") }
                .accessibilityLabel(trackCount == 1 ? "Liste mit 1 Strecke" : "Liste mit \(trackCount) Strecken")
            Menu {
                PeriodPicker(period: $period, years: years)
            } label: { pill("calendar", MapPeriod.label(period)) }
                .accessibilityLabel("Zeitraum: \(MapPeriod.label(period))")
            if loading { ProgressView().frame(width: 40, height: 40).glass(Circle()) }
        }
        .buttonStyle(.plain)
        .padding(.leading, 12).padding(.top, 8)
        .environment(\.colorScheme, heat ? .dark : scheme)
    }

    @ViewBuilder
    private var missingHint: some View {
        let missing = missing
        if missing > 0, !sync.running {
            Button { Task { await sync.loadNow() } } label: {
                HStack(spacing: 8) {
                    Text(missing == 1 ? "1 Strecke noch nicht geladen" : "\(missing) Strecken noch nicht geladen").foregroundStyle(LHTheme.ink)
                    Text("Jetzt laden").fontWeight(.bold).foregroundStyle(LHTheme.accent)
                }
                .font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 14).frame(height: 36)
                .contentShape(Capsule())
                .glass(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.leading, 12).padding(.trailing, 70)
            .accessibilityHint("Lädt einmalig auch über Mobilfunk.")
        }
    }

    private var tools: some View {
        VStack(spacing: 10) {
            tool("square.3.layers.3d", "Ebenen") { page = .layers }
            if !heat {
                tool("view.3d", "3D-Ansicht", on: tilted, action: tilt)
                if recording {
                    tool("location.north.line.fill", "Mitdrehen", on: turning) {
                        turning.toggle()
                        if turning { turn(along: live.lines) }
                    }
                }
                tool(camera.followsUserLocation ? "location.fill" : "location", "Mein Standort", on: camera.followsUserLocation) {
                    turning = false
                    if model.authStatus == .notDetermined { model.requestAlwaysPermission() }
                    withAnimation(still ? nil : .smooth) { camera = .userLocation(fallback: .automatic) }
                }
            }
            tool("arrow.down.right.and.arrow.up.left.rectangle", "Ganz zeigen") {
                heatFits += 1
                tilted = false
                turning = false
                withAnimation(still ? nil : .smooth) { camera = .automatic }
            }
            tool(full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", full ? "Vollbild beenden" : "Vollbild", on: full) {
                withAnimation(still ? nil : .smooth) { full.toggle() }
            }
            if !heat { MapCompass(scope: scope) }
        }
        .buttonStyle(.plain)
        .padding(.trailing, 12).padding(.top, 8)
        .environment(\.colorScheme, heat ? .dark : scheme)
    }

    private func pill(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 14).frame(height: 44)
            .foregroundStyle(LHTheme.ink)
            .contentShape(Capsule())
            .glass(Capsule())
    }

    private func tool(_ icon: String, _ name: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(on ? LHTheme.onAccent : LHTheme.ink)
                .contentShape(Circle())
                .glass(Circle(), on: on)
        }
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func turn(along lines: [[CLLocationCoordinate2D]]) {
        guard turning, !heat, let line = lines.last, let here = line.last else { return }
        let heading = Heading.last(line.suffix(200).map { (lat: $0.latitude, lon: $0.longitude) }) ?? view.camera?.heading ?? 0
        tilted = true
        // 600 metres away is about zoom level 16.5.
        withAnimation(still ? nil : .easeInOut(duration: 1.2)) {
            camera = .camera(MapCamera(centerCoordinate: here, distance: 600, heading: heading, pitch: 60))
        }
    }

    private func show(_ area: MKMapRect) {
        notices.place = nil
        page = nil
        heat = false
        turning = false
        tilted = false
        let size = max(area.width, area.height, 2000) * 0.15
        withAnimation(still ? nil : .smooth(duration: 0.8)) { camera = .rect(area.insetBy(dx: -size, dy: -size)) }
    }

    private func tilt() {
        tilted.toggle()
        turning = false
        guard let now = view.camera else { return }
        withAnimation(still ? nil : .easeInOut(duration: 0.8)) {
            camera = .camera(MapCamera(centerCoordinate: now.centerCoordinate, distance: now.distance, heading: now.heading, pitch: tilted ? 60 : 0))
        }
    }

    // MARK: Pages

    @ViewBuilder
    private func sheet(_ page: Page) -> some View {
        switch page {
        case .tracks:
            NavigationStack {
                TracksListView { id in detent = TrackDetailView.small; self.page = .track(id) }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { self.page = nil } } }
            }
        case .layers:
            MapLayersView(period: $period, heat: $heat, years: years, hidden: hidden)
                .presentationDetents([.medium, .large])
        case .track(let id):
            NavigationStack { TrackDetailView(trackID: id) }
                .presentationDetents([TrackDetailView.small, .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: TrackDetailView.small))
        case .local(let recording):
            NavigationStack {
                LocalRecordingView(recording: recording)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { self.page = nil } } }
            }
        case .photo(let photo):
            PhotoPage(photo: photo).presentationDetents([.medium, .large])
        }
    }

    private func choose(near place: CLLocationCoordinate2D, within metres: Double) {
        let here = MKMapPoint(place)
        var best: (line: Line, distance: Double)?
        for line in lines {
            for (a, b) in zip(line.coordinates, line.coordinates.dropFirst()) {
                let distance = here.distance(toLineFrom: MKMapPoint(a), to: MKMapPoint(b))
                if distance <= metres, distance < best?.distance ?? .infinity { best = (line, distance) }
            }
        }
        guard let line = best?.line else {
            if chosenID != nil { page = nil }
            return
        }
        if let day = line.day {
            notices.target = .day(Calendar.current.startOfDay(for: day))
        } else if line.local {
            let store = sync.store
            Task {
                let found = await Task.detached { store?.localRecordings().first { $0.id == line.track } }.value
                if let found { page = .local(found) }
            }
        } else {
            detent = TrackDetailView.small
            page = .track(line.track)
        }
    }

    private func loadChosen() async {
        guard case .track(let id)? = page, let store = sync.store else { chosenPieces = []; return }
        let found = await Task.detached(priority: .userInitiated) {
            TrackInsights.pieces(store.trackPoints(id)).map { piece in
                (id: piece.id, level: piece.level, coordinates: piece.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
            }
        }.value
        guard !Task.isCancelled, chosenID == id else { return }
        chosenPieces = found
        var rect = MKMapRect.null
        for place in found.flatMap(\.coordinates) { rect = rect.union(MKMapRect(origin: MKMapPoint(place), size: MKMapSize(width: 0, height: 0))) }
        guard !rect.isNull else { return }
        // Room below for the sheet with the values.
        let size = max(rect.width, rect.height, 2000)
        let framed = MKMapRect(x: rect.midX - size * 0.65, y: rect.midY - size * 0.65, width: size * 1.3, height: size * 1.9)
        tilted = false
        withAnimation(still ? nil : .smooth(duration: 0.8)) { camera = .rect(framed) }
    }

    // MARK: Lines

    private func reload() async {
        guard let store = sync.store else { return }
        loading = true
        defer { loading = false }
        let ids = chosen, wanted = period, running = model.recordingID
        let uploaded = Set(sync.state.tracks.values.filter(\.loaded).compactMap(\.client))
        // What is not in the Webkonto yet belongs on the map, too.
        let found = await Task.detached(priority: .userInitiated) { () -> ([LocalRecording], Set<Int>, Int) in
            let calendar = Calendar.current
            let own = store.localRecordings().filter { $0.id != running && !uploaded.contains($0.id) }
            let year = { (r: LocalRecording) in r.last.map { calendar.component(.year, from: $0) } }
            return (own.filter { wanted <= 0 || year($0) == wanted }, Set(own.compactMap(year)), own.count)
        }.value
        guard !Task.isCancelled else { return }
        localYears = found.1
        localCount = found.2
        let local = wanted == 0 ? Array(found.0.prefix(60)) : found.0
        let histories = Set(ids.filter { sync.state.tracks[$0]?.isHistory == true })
        if heat {
            let tracks = await Self.read(ids, histories: histories, year: wanted, local: local, from: store, total: 150_000, most: 400, limit: 20_000)
                .ways.map(\.coordinates)
            guard !Task.isCancelled else { return }
            hidden = 0
            // Everything on one screen would only show dots after a journey: begin with the newest ways.
            var rect = MKMapRect.null
            for point in tracks.prefix(30).joined() {
                rect = rect.union(MKMapRect(origin: MKMapPoint(point), size: MKMapSize(width: 0, height: 0)))
            }
            heatFocus = rect
            heatLayers = HeatmapView.build(tracks.map { [$0] })
            return
        }
        // One view per line: too many make the map slow or exhaust the memory.
        let result = await Self.read(ids, histories: histories, year: wanted, local: local, from: store, total: 24_000, most: 240, limit: 600)
        guard !Task.isCancelled else { return }
        hidden = result.all - result.ways.count
        lines = result.ways.enumerated().map { index, way in
            Line(id: "\(way.id)-\(way.day?.timeIntervalSince1970 ?? 0)-\(index)", track: way.id, local: way.local, day: way.day, coordinates: way.coordinates)
        }
        // A year far away would otherwise show an empty map.
        if wanted > 0, wanted != framed { withAnimation(still ? nil : .smooth) { camera = .automatic } }
        framed = wanted
    }

    private struct Thinned: Sendable { let id: UUID; let local: Bool; let day: Date?; let coordinates: [CLLocationCoordinate2D] }

    /// Ways of the tracks in the same order, thinned out to about `total` points together. If there are more than
    /// `limit`, the longest stay.
    nonisolated private static func read(_ ids: [UUID], histories: Set<UUID>, year: Int, local: [LocalRecording], from store: SyncStore,
                                         total: Int, most: Int, limit: Int) async -> (ways: [Thinned], all: Int) {
        let job = Task.detached(priority: .userInitiated) { () -> (ways: [Thinned], all: Int) in
            let calendar = Calendar.current
            var found: [(id: UUID, local: Bool, way: Way)] = []
            for recording in local { found += Way.make(recording.points, spacing: 0).map { (id: recording.id, local: true, way: $0) } }
            for id in ids {
                if Task.isCancelled { return ([], 0) }
                let history = histories.contains(id)
                var ways = store.ways(id)
                if history, year > 0 { ways = ways.filter { calendar.component(.year, from: $0.start) == year } }
                // The newest ways come first, also within a history.
                if history { ways.reverse() }
                found += ways.map { (id: id, local: false, way: $0) }
            }
            let all = found.count
            if all > limit {
                let least = found.map(\.way.metres).sorted(by: >)[limit - 1]
                found = Array(found.filter { $0.way.metres >= least }.prefix(limit))
            }
            let points = found.reduce(0) { $0 + $1.way.places.count / 2 }
            let share = min(1, Double(total) / Double(max(1, points)))
            let ways = found.compactMap { item -> Thinned? in
                let places = item.way.places
                let line = stride(from: 0, to: places.count - 1, by: 2)
                    .map { CLLocationCoordinate2D(latitude: Double(places[$0]), longitude: Double(places[$0 + 1])) }
                    .filter { CLLocationCoordinate2DIsValid($0) }
                guard line.count >= 2 else { return nil }
                let count = min(most, max(2, Int(Double(line.count) * share)))
                return Thinned(id: item.id, local: item.local, day: histories.contains(item.id) ? item.way.start : nil,
                               coordinates: downsample(line, maxCount: count))
            }
            return (ways, all)
        }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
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

private extension MKMapPoint {
    /// Metres to the nearest place between two points.
    func distance(toLineFrom a: MKMapPoint, to b: MKMapPoint) -> CLLocationDistance {
        let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
        let t = length > 0 ? min(1, max(0, ((x - a.x) * dx + (y - a.y) * dy) / length)) : 0
        return distance(to: MKMapPoint(x: a.x + t * dx, y: a.y + t * dy))
    }
}

// MARK: - Look of the map

enum MapLook: String, CaseIterable, Identifiable {
    case standard, imagery, hybrid
    var id: String { rawValue }
    var title: String { self == .standard ? "Standard" : self == .imagery ? "Satellit" : "Satellit mit Namen" }
    var icon: String { self == .standard ? "map" : self == .imagery ? "globe.europe.africa.fill" : "globe.desk" }
    var style: MapStyle {
        switch self {
        case .standard: return .standard(elevation: .realistic)
        case .imagery: return .imagery(elevation: .realistic)
        case .hybrid: return .hybrid(elevation: .realistic)
        }
    }
}

enum MapPeriod {
    static func label(_ period: Int) -> String { period == 0 ? "Neueste" : period == -1 ? "Alle Wege" : String(period) }
}

struct PeriodPicker: View {
    @Binding var period: Int
    let years: [Int]

    var body: some View {
        Picker("Zeitraum", selection: $period) {
            Text("Neueste").tag(0)
            ForEach(years, id: \.self) { Text(String($0)).tag($0) }
            Text("Alle Wege").tag(-1)
        }
    }
}

/// "Ebenen": everything one can change about the map, in three groups.
struct MapLayersView: View {
    @Binding var period: Int
    @Binding var heat: Bool
    let years: [Int]
    var hidden = 0
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lh2gpx_map_style") private var style = MapLook.standard.rawValue
    @AppStorage("lh2gpx_tempo_colors") private var tempo = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        ForEach(MapLook.allCases) { look in
                            Button { style = look.rawValue } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: look.icon).font(.title2).frame(height: 26)
                                    Text(look.title).font(.caption.weight(.semibold)).multilineTextAlignment(.center)
                                        .lineLimit(2, reservesSpace: true)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .foregroundStyle(chosen(look) ? LHTheme.onAccent : LHTheme.ink)
                                .background(chosen(look) ? LHTheme.accent : LHTheme.surface2, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityAddTraits(chosen(look) ? .isSelected : [])
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                } header: { Text("Kartenbild") }
                Section {
                    PeriodPicker(period: $period, years: years)
                    Picker("Darstellung", selection: $heat) {
                        Text("Linien").tag(false)
                        Text("Heatmap").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: $tempo) { Explained("Tempofarben", "Blau ist langsam, Rot ist schnell. Gilt für die gewählte Strecke.") }
                } header: { Text("Meine Wege") } footer: {
                    Text(heat ? "Je öfter du dort warst, desto heller." : hidden > 0 ? "Zeigt die längsten Wege, \(hidden.formatted()) kurze fehlen. Die Heatmap zeigt alle." : "Tippe auf der Karte auf einen Weg, um ihn zu öffnen.")
                }
                Section {
                    Toggle(isOn: $sync.showPhotos) { Explained("Fotos", "Dort, wo du sie aufgenommen hast.") }
                    Toggle(isOn: $sync.showZones) { Explained("Privatzonen", "Punkte in diesen Bereichen werden ausgeblendet.") }
                } header: { Text("Auf der Karte zeigen") }
            }
            .scrollContentBackground(.hidden)
            .background(LHTheme.bg)
            .navigationTitle("Ebenen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .sensoryFeedback(.selection, trigger: style)
    }

    private func chosen(_ look: MapLook) -> Bool { style == look.rawValue }
}

/// Time, way and tempo of the running recording on the map.
private struct MapLiveBar: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        if model.tracking {
            HStack(spacing: 14) {
                TimelineView(.periodic(from: .now, by: 1)) { value("Zeit", LHFormat.clock(model.elapsed(at: $0.date))) }
                value("Strecke", LHFormat.longDistance(model.sessionDistanceMetres, miles: sync.usesMiles))
                value("Tempo", model.pausedAt == nil ? model.currentSpeed.map { LHFormat.speed($0 * 3.6, miles: sync.usesMiles) } ?? "–" : "Pause")
                Button { if model.pausedAt == nil { model.pause() } else { model.resume() } } label: {
                    Image(systemName: model.pausedAt == nil ? "pause.fill" : "play.fill").font(.title3)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .accessibilityLabel(model.pausedAt == nil ? "Pause" : "Weiter")
            }
            .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 6)
            .glass(Capsule())
            .frame(maxWidth: 480)
            .padding(.horizontal, 12)
            .padding(.bottom, sync.activity == nil ? 12 : 92)
            .animation(.smooth, value: sync.activity == nil)
        }
    }

    private func value(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(text).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).counting(text)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct PhotoPage: View {
    let photo: SyncModel.GalleryPhoto
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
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
                            confirmDelete = true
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
                    Button("Fertig") { dismiss() }
                }
            }
            .confirmationDialog("Foto dauerhaft vom Server und allen Geräten löschen?",
                                isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    if let id = photo.serverID { sync.delete(photo: id) }
                    dismiss()
                }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }
}

