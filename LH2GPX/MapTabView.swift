import Charts
import CoreLocation
import MapKit
import SwiftUI

/// Tab 2: the map fills the screen. Top left what is shown, on the right how it is shown, at the bottom the tool and the recording.
@MainActor
struct MapTabView: View {
    /// Not observed: otherwise every new position would draw the whole map again.
    let model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    @EnvironmentObject private var notices: NoticeCenter

    enum Page: Identifiable {
        case tracks, layers, period, search, library, track(UUID), local(LocalRecording), photos([SyncModel.GalleryPhoto]), here(MapPlace)
        var id: String {
            switch self {
            case .tracks: return "tracks"
            case .layers: return "layers"
            case .period: return "period"
            case .search: return "search"
            case .library: return "library"
            case .track(let id): return id.uuidString
            case .local(let recording): return recording.id.uuidString
            case .photos(let list): return "photos \(list.first?.id.uuidString ?? "")"
            case .here(let place): return "here \(place.lat) \(place.lon)"
            }
        }
    }
    private enum Tool: String { case replay, measure }

    @AppStorage("lh2gpx_map_style") private var look = MapLook.standard.rawValue
    @AppStorage("lh2gpx_tempo_colors") private var tempo = true
    @AppStorage("lh2gpx_map_ways") private var style = WayStyle.lines
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var pilot = MapPilot()
    @StateObject private var radar = RadarModel()
    @StateObject private var live = LiveRoute()
    @State private var page: Page?
    @State private var detent: PresentationDetent = TrackDetailView.small
    @State private var book = MapBook()
    @State private var span = MapSpan.newest
    @State private var shown: [MapWay] = []
    @State private var drawn: MapSpan?
    @State private var tool: Tool?
    @State private var replay: Replay?
    @State private var measured: [CLLocationCoordinate2D] = []
    @State private var rain = false
    @State private var recording = false
    @State private var loading = false
    @State private var full = false
    /// The camera follows the recording and turns with the direction of travel.
    @State private var turning = false
    @State private var following = false
    /// Requests to show the followed way that were answered.
    @State private var answered = 0

    private var heat: Bool { style == .heat }

    private var chosenID: UUID? { if case .track(let id)? = page { return id } else { return nil } }

    private var missing: Int {
        let range = span.interval(.current)
        return sync.state.tracks.values.filter { track in
            guard !track.loaded, track.points > 0 else { return false }
            guard let range, let first = track.first, let last = track.last else { return true }
            return first < range.end && last >= range.start
        }.count
    }

    var body: some View {
        NavigationStack {
            PilotMap(pilot: pilot)
                .ignoresSafeArea()
                .overlay(alignment: .topLeading) { top }
                .overlay(alignment: .topTrailing) { tools }
                .overlay(alignment: .bottom) { bottom }
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(full ? .hidden : .automatic, for: .tabBar)
                .navigationTitle("Karte")
        }
        .following(live, of: model)
        .onAppear(perform: connect)
        .onReceive(model.$tracking.removeDuplicates()) { now in
            recording = now
            if !now { turning = false }
        }
        .onReceive(live.$lines) { lines in
            pilot.setLive(lines)
            turn(along: lines)
        }
        .onReceive(FollowModel.shared.$guide.removeDuplicates { $0?.route.id == $1?.route.id && $0?.reversed == $1?.reversed }) { guide in
            following = guide != nil
            pilot.setGuide(guide.map { guide in
                let places = guide.route.places
                return guide.reversed ? stride(from: places.count - 2, through: 0, by: -2).flatMap { [places[$0], places[$0 + 1]] } : places
            } ?? [])
        }
        .onReceive(FollowModel.shared.$shown) { count in
            guard count != answered else { return }
            Task {
                answered = count
                page = nil
                tool = nil
                rain = false
                turning = false
                pilot.fitGuide()
            }
        }
        .onReceive(notices.$place) { area in
            guard let area else { return }
            Task {
                notices.place = nil
                page = nil
                turning = false
                pilot.fit(area)
            }
        }
        .task(id: sync.dataKey) { await load() }
        .task(id: "\(span) \(style)") { await draw() }
        .task(id: "\(chosenID?.uuidString ?? "") \(tempo)") { await loadChosen() }
        .task(id: "\(sync.showPhotos) \(sync.showZones) \(sync.revision)") { showPlaces() }
        .onChange(of: "\(look) \(heat)", initial: true) { _, _ in pilot.setLook(MapLook(rawValue: look) ?? .standard, dark: heat) }
        .onChange(of: "\(recording) \(tool?.rawValue ?? "") \(rain) \(full) \(following)", initial: true) { _, _ in
            pilot.setRoom(top: span.interval(.current) == nil ? 70 : 112, bottom: 8 + (recording ? 76 : 0) + (tool != nil || rain || following ? 104 : 0))
        }
        .onChange(of: rain) { _, on in
            pilot.setRadar(on: on)
            if on { tool = nil; radar.start() } else { radar.stop() }
        }
        .onChange(of: tool) { _, now in
            if now != nil { rain = false }
            if now != .measure { measured = []; pilot.setMeasured([]) }
            if now != .replay { replay = nil; pilot.stopReplay() }
        }
        .sheet(item: $page, onDismiss: { pilot.setPin(nil) }) { sheet($0) }
        .sensoryFeedback(.selection, trigger: page?.id)
        .sensoryFeedback(.impact(weight: .light), trigger: measured.count)
    }

    private func connect() {
        pilot.onTap = tapped
        pilot.onHold = { place in
            guard tool == nil else { return }
            pilot.setPin(place)
            page = .here(MapPlace(name: nil, lat: place.latitude, lon: place.longitude, reach: 150))
        }
        pilot.onPhotos = { page = .photos($0) }
        pilot.onPlace = { if !model.tracking { FollowModel.shared.add($0) } }
        // Touching the map takes over.
        pilot.onTouch = { turning = false }
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "mapTool") {
        case "radar": rain = true
        case "measure":
            tool = .measure
            measured = [(47.4694, 11.0064), (47.4805, 11.0493), (47.4921, 11.0894)].map { CLLocationCoordinate2D(latitude: $0.0, longitude: $0.1) }
            pilot.setMeasured(measured)
        case "period": page = .period
        case "day": Task { try? await Task.sleep(for: .seconds(4)); if !book.order.isEmpty { span = MapSpan(day: book.order[book.order.count / 2], calendar: .current); page = .period } }
        case "follow":
            Task {
                try? await Task.sleep(for: .seconds(4))
                if let way = shown.last?.way, let route = FollowRoute(name: "Runde am See", places: stride(from: 0, to: way.places.count - 1, by: 2).map { (Double(way.places[$0]), Double(way.places[$0 + 1])) }) {
                    FollowModel.shared.start(route)
                }
            }
        case "here": page = .here(MapPlace(name: nil, lat: 47.4805, lon: 11.0493, reach: 150))
        case "replay": Task { try? await Task.sleep(for: .seconds(4)); startReplay() }
        default: break
        }
        #endif
    }

    // MARK: Controls

    private var top: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { page = .tracks } label: { pill("list.bullet", "Strecken") }
                Button { page = .period } label: { pill("calendar", span.label) }
                    .accessibilityLabel("Zeitraum: \(span.label)")
                if loading { ProgressView().frame(width: 40, height: 40).glass(Circle()) }
            }
            if span.interval(.current) != nil {
                HStack(spacing: 0) {
                    arrow("chevron.left", "Vorheriger Zeitraum", span.neighbour(false, days: book.order, calendar: .current))
                    Text(summary).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(LHTheme.ink).counting(summary)
                    arrow("chevron.right", "Nächster Zeitraum", span.neighbour(true, days: book.order, calendar: .current))
                }
                .glass(Capsule())
            }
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
                .padding(.trailing, 70)
                .accessibilityHint("Lädt einmalig auch über Mobilfunk.")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, 12).padding(.top, 8)
        .environment(\.colorScheme, heat ? .dark : scheme)
    }

    private var summary: String {
        "\(shown.count == 1 ? "1 Weg" : "\(shown.count.formatted()) Wege") · \(LHFormat.distance(shown.reduce(0) { $0 + $1.way.metres }, miles: sync.usesMiles))"
    }

    private func arrow(_ icon: String, _ name: String, _ next: MapSpan?) -> some View {
        Button { if let next { span = next } } label: {
            Image(systemName: icon).font(.subheadline.weight(.bold)).frame(width: 44, height: 40).contentShape(Rectangle())
                .foregroundStyle(next == nil ? LHTheme.ink2.opacity(0.35) : LHTheme.ink)
        }
        .disabled(next == nil)
        .accessibilityLabel(name)
    }

    private var tools: some View {
        // Two columns where the height is not enough, for example in landscape.
        ViewThatFits(in: .vertical) {
            VStack(spacing: 10) { firstTools; moreTools }
            HStack(alignment: .top, spacing: 10) { VStack(spacing: 10) { moreTools }; VStack(spacing: 10) { firstTools } }
        }
        .buttonStyle(.plain)
        .padding(.trailing, 12).padding(.top, 8).padding(.bottom, recording || tool != nil || rain || following ? 180 : 20)
        .environment(\.colorScheme, heat ? .dark : scheme)
    }

    @ViewBuilder
    private var firstTools: some View {
        button("square.3.layers.3d", "Ebenen") { page = .layers }
        Menu {
            Button("Abspielen", systemImage: "play.circle", action: startReplay).disabled(shown.isEmpty)
            Button("Messen", systemImage: "ruler") { tool = .measure }
            Button("Ort suchen", systemImage: "magnifyingglass") { page = .search }
            Button("Fotos aus Mediathek", systemImage: "photo.badge.plus") { page = .library }
            Toggle(isOn: $rain) { Label("Regenradar", systemImage: "cloud.rain") }
            Section("Lange auf die Karte drücken: „Wann war ich hier?“") {}
        } label: { symbol("wrench.and.screwdriver", on: tool != nil || rain) }
            .accessibilityLabel("Werkzeuge")
        button("view.3d", "3D-Ansicht", on: pilot.tilted) { turning = false; pilot.tilt() }
    }

    @ViewBuilder
    private var moreTools: some View {
        if recording {
            button("location.north.line.fill", "Mitdrehen", on: turning) {
                turning.toggle()
                if turning { turn(along: live.lines) }
            }
        }
        button(pilot.locating ? "location.fill" : "location", "Mein Standort", on: pilot.locating) {
            turning = false
            if model.authStatus == .notDetermined { model.requestAlwaysPermission() }
            pilot.locate()
        }
        button("arrow.down.right.and.arrow.up.left.rectangle", "Ganz zeigen") { turning = false; pilot.fit() }
        button(full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", full ? "Vollbild beenden" : "Vollbild", on: full) {
            withAnimation(still ? nil : .smooth) { full.toggle() }
        }
        PilotCompass(pilot: pilot).frame(width: 44, height: 44)
    }

    @ViewBuilder
    private var bottom: some View {
        VStack(spacing: 10) {
            if rain { RadarPanel(radar: radar, pilot: pilot) { rain = false } }
            if tool == .replay, let replay { ReplayPanel(replay: replay, pilot: pilot, miles: sync.usesMiles) { tool = nil } }
            if tool == .measure { measurePanel }
            if following, tool == nil, !rain { FollowPanel(follow: .shared, recording: recording, miles: sync.usesMiles) }
            MapLiveBar(model: model)
        }
        .padding(.bottom, sync.activity == nil ? 12 : 92)
        .animation(still ? nil : .smooth, value: sync.activity == nil)
    }

    private var measurePanel: some View {
        let metres = zip(measured, measured.dropFirst()).reduce(0) { $0 + MKMapPoint($1.0).distance(to: MKMapPoint($1.1)) }
        return MapPanel(title: "Messen", close: { tool = nil }) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LHFormat.distance(metres, miles: sync.usesMiles)).font(.title3.bold()).monospacedDigit().counting(metres)
                    Text(measured.isEmpty ? "Tippe auf die Karte, um zu beginnen." : "Luftlinie über \(measured.count) \(measured.count == 1 ? "Punkt" : "Punkte")").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Group {
                    Button("Zurück", systemImage: "arrow.uturn.backward") { measured.removeLast(); pilot.setMeasured(measured) }
                    Button("Löschen", systemImage: "trash") { measured = []; pilot.setMeasured([]) }
                }
                .labelStyle(.iconOnly).buttonStyle(.bordered).disabled(measured.isEmpty)
            }
        }
    }

    private func pill(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.semibold)).lineLimit(1)
            .padding(.horizontal, 14).frame(height: 44)
            .foregroundStyle(LHTheme.ink)
            .contentShape(Capsule())
            .glass(Capsule())
    }

    private func symbol(_ icon: String, on: Bool = false) -> some View {
        Image(systemName: icon).font(.body.weight(.semibold))
            .frame(width: 44, height: 44)
            .foregroundStyle(on ? LHTheme.onAccent : LHTheme.ink)
            .contentShape(Circle())
            .glass(Circle(), on: on)
    }

    private func button(_ icon: String, _ name: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { symbol(icon, on: on) }
            .accessibilityLabel(name)
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func turn(along lines: [[CLLocationCoordinate2D]]) {
        guard turning, let line = lines.last, let here = line.last else { return }
        pilot.follow(here, heading: Heading.last(line.suffix(200).map { (lat: $0.latitude, lon: $0.longitude) }))
    }

    private func startReplay() {
        guard !shown.isEmpty else { return }
        turning = false
        let fresh = Replay(shown)
        tool = .replay
        replay = fresh
        pilot.fit()
        pilot.startReplay(fresh)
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
            MapLayersView(ways: $style, rain: $rain).presentationDetents([.medium, .large])
        case .period:
            PeriodView(span: $span, book: book).presentationDetents([.large])
        case .search:
            PlaceSearchView(around: pilot.map.region) { place in
                pilot.setPin(CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon))
                let point = MKMapPoint(CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon)), half = place.reach * 1.3 * MKMapPointsPerMeterAtLatitude(place.lat)
                pilot.fit(MKMapRect(x: point.x - half, y: point.y - half, width: 2 * half, height: 2 * half))
                self.page = .here(place)
            }
        case .library:
            NavigationStack {
                PhotoImportView(span: span)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { self.page = nil } } }
            }
        case .here(let place):
            HereView(place: place, book: book, loading: loading) { day in
                span = MapSpan(day: day, calendar: .current)
                self.page = nil
            }
            .presentationDetents([.medium, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        case .track(let id):
            NavigationStack { TrackDetailView(trackID: id) }
                .presentationDetents([TrackDetailView.small, .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: TrackDetailView.small))
        case .local(let recording):
            NavigationStack {
                LocalRecordingView(recording: recording)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { self.page = nil } } }
            }
        case .photos(let list):
            if list.count == 1 { PhotoPage(photo: list[0]).presentationDetents([.medium, .large]) } else {
                TabView { ForEach(list) { PhotoPage(photo: $0) } }.tabViewStyle(.page).presentationDetents([.large])
            }
        }
    }

    private func tapped(_ place: CLLocationCoordinate2D, within metres: Double) {
        if tool == .measure {
            measured.append(place)
            pilot.setMeasured(measured)
            return
        }
        guard tool == nil else { return }
        var best: (item: MapWay, distance: Double)?
        for item in shown {
            if let distance = item.distance(lat: place.latitude, lon: place.longitude, within: best?.distance ?? metres) { best = (item, distance) }
        }
        guard let item = best?.item else {
            if chosenID != nil { page = nil }
            return
        }
        if item.history {
            notices.target = .day(Calendar.current.startOfDay(for: item.way.start))
        } else if item.local {
            let store = sync.store
            Task {
                let found = await Task.detached { store?.localRecordings().first { $0.id == item.track } }.value
                if let found { page = .local(found) }
            }
        } else {
            detent = TrackDetailView.small
            page = .track(item.track)
        }
    }

    // MARK: Data

    private func load() async {
        loading = true
        defer { loading = false }
        let found = await sync.mapBook()
        guard !Task.isCancelled else { return }
        book = found
        await draw()
    }

    private func draw() async {
        let book = book, span = span, style = style
        let job = Task.detached(priority: .userInitiated) { () -> ([MapWay], MapPilot.Drawing) in
            let list = book.ways(in: span, calendar: .current)
            return (list, MapPilot.draw(list, style: style, calendar: .current))
        }
        let found = await job.value
        guard !Task.isCancelled, span == self.span, style == self.style else { return }
        if tool == .replay { tool = nil }
        shown = found.0
        pilot.show(found.1)
        // Another period may lie far away. A new track alone does not move the map.
        if drawn != span, !shown.isEmpty, !turning {
            if following, drawn == nil { pilot.fitGuide(animated: false) }
            else if span.interval(.current) == nil { pilot.focus(found.1, animated: drawn != nil) } else { pilot.fit(animated: drawn != nil) }
            drawn = span
        }
    }

    private func loadChosen() async {
        guard let id = chosenID, let store = sync.store else { pilot.choose([]); return }
        let found = await Task.detached(priority: .userInitiated) {
            TrackInsights.pieces(store.trackPoints(id)).map { piece in
                (level: piece.level, coordinates: piece.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
            }
        }.value
        guard !Task.isCancelled, chosenID == id else { return }
        pilot.choose(found.map { (color: tempo ? UIColor(TempoColor.all[$0.level]) : .systemOrange, coordinates: $0.coordinates) })
        var rect = MKMapRect.null
        for place in found.flatMap(\.coordinates) { rect = rect.union(MKMapRect(origin: MKMapPoint(place), size: MKMapSize(width: 0, height: 0))) }
        guard !rect.isNull else { return }
        // Room below for the sheet with the values.
        let size = max(rect.width, rect.height, 2000)
        pilot.fit(MKMapRect(x: rect.midX - size * 0.6, y: rect.midY - size * 0.6, width: size * 1.2, height: size * 1.7))
    }

    private func showPlaces() {
        pilot.setZones(!sync.showZones ? [] : sync.state.zones.values.compactMap { zone in
            let center = CLLocationCoordinate2D(latitude: zone.lat, longitude: zone.lon), radius = CLLocationDistance(zone.radius)
            return CLLocationCoordinate2DIsValid(center) && radius.isFinite && radius > 0 ? MKCircle(center: center, radius: radius) : nil
        })
        pilot.setPhotos(!sync.showPhotos ? [] : sync.mapPhotos.compactMap { photo in
            guard let lat = photo.lat, let lon = photo.lon else { return nil }
            let place = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            return CLLocationCoordinate2DIsValid(place) ? (photo, place) : nil
        })
    }
}

// MARK: - Look of the map

enum MapLook: String, CaseIterable, Identifiable {
    case standard, imagery, hybrid
    var id: String { rawValue }
    var title: String { self == .standard ? "Standard" : self == .imagery ? "Satellit" : "Satellit mit Namen" }
    var icon: String { self == .standard ? "map" : self == .imagery ? "globe.europe.africa.fill" : "globe.desk" }
}

/// "Ebenen": how the map looks and what it shows, in three groups.
struct MapLayersView: View {
    @Binding var ways: WayStyle
    @Binding var rain: Bool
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
                    Picker("Darstellung", selection: $ways) {
                        Text("Linien").tag(WayStyle.lines)
                        Text("Farbe je Jahr").tag(WayStyle.years)
                        Text("Heatmap").tag(WayStyle.heat)
                    }
                    .pickerStyle(.segmented)
                    Toggle(isOn: $tempo) { Explained("Tempofarben", "Blau ist langsam, Rot ist schnell. Gilt für die gewählte Strecke.") }
                } header: { Text("Meine Wege") } footer: {
Text(ways == .heat ? "Je öfter du dort warst, desto heller." : "Tippe auf der Karte auf einen Weg, um ihn zu öffnen.")
                }
                Section {
                    Toggle(isOn: $sync.showPhotos) { Explained("Fotos", "Dort, wo du sie aufgenommen hast.") }
                    Toggle(isOn: $rain) { Explained("Regenradar", "Deutschland, 1 Stunde zurück bis 2 Stunden voraus.") }
                    Toggle(isOn: $sync.showZones) { Explained("Privatzonen", "Punkte in diesen Bereichen werden ausgeblendet.") }
                } header: { Text("Auf der Karte zeigen") } footer: { Text("Regenradar: Deutscher Wetterdienst") }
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

