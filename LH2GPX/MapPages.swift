import MapKit
import SwiftUI

// Panels and pages of the map: period, playing, rain radar, search, "Wann war ich hier?".

extension MapSpan {
    var label: String {
        switch self {
        case .newest: return "Neueste"
        case .all: return "Alle Wege"
        case .year(let year): return String(year)
        case .month: return interval(.current)?.start.formatted(.dateTime.month(.abbreviated).year()) ?? ""
        case .day: return interval(.current)?.start.formatted(date: .abbreviated, time: .omitted) ?? ""
        }
    }
}

struct MapPlace: Equatable {
    var name: String?
    var lat, lon: Double
    /// Metres around the place that count as "here".
    var reach: Double
}

/// Frame of a tool at the lower edge of the map.
struct MapPanel<Content: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button("Schließen", systemImage: "xmark", action: close).labelStyle(.iconOnly).font(.caption.weight(.bold))
                    .frame(width: 36, height: 28).contentShape(Rectangle()).buttonStyle(.plain)
            }
            content()
        }
        .padding(.leading, 18).padding(.trailing, 12).padding(.top, 8).padding(.bottom, 12)
        .glass(RoundedRectangle(cornerRadius: 24))
        .frame(maxWidth: 480)
        .padding(.horizontal, 12)
    }
}

// MARK: - Playing

struct ReplayPanel: View {
    let replay: Replay
    let pilot: MapPilot
    let miles: Bool
    let close: () -> Void
    @State private var progress = 0.0
    @State private var running = true
    @State private var speed = 1.0
    @Environment(\.scenePhase) private var phase

    private var spot: Replay.Spot? { replay.spot(progress) }

    var body: some View {
        let spot = spot
        MapPanel(title: "Abspielen", close: close) {
            HStack {
                Text(spot.map { replay.ways[$0.index].way.start.formatted(date: .abbreviated, time: .omitted) } ?? "").font(.headline)
                Spacer()
                Text(LHFormat.distance(spot?.metres ?? 0, miles: miles)).font(.headline).monospacedDigit()
            }
            HStack(spacing: 10) {
                Button {
                    if progress >= 1 { progress = 0; show() }
                    running.toggle()
                } label: {
                    Image(systemName: running ? "pause.fill" : "play.fill").font(.title3).frame(width: 40, height: 40).contentShape(Circle())
                }
                .buttonStyle(.plain).foregroundStyle(.orange)
                .accessibilityLabel(running ? "Anhalten" : "Abspielen")
                Slider(value: Binding(get: { progress }, set: { progress = $0; running = false; show() })).tint(.orange)
                    .accessibilityLabel("Stelle")
                Button("\(Int(speed))×") { speed = speed == 4 ? 1 : speed * 2 }
                    .font(.subheadline.weight(.bold)).buttonStyle(.bordered).accessibilityLabel("Geschwindigkeit \(Int(speed))-fach")
            }
        }
        .onAppear(perform: show)
        .task(id: "\(running) \(phase == .active)") {
            guard running, phase == .active else { return }
            var last = ContinuousClock.now
            while !Task.isCancelled, progress < 1 {
                try? await Task.sleep(for: .milliseconds(50))
                let now = ContinuousClock.now, gap = last.duration(to: now)
                last = now
                let seconds = Double(gap.components.seconds) + Double(gap.components.attoseconds) / 1e18
                progress = min(1, progress + min(0.25, seconds) * speed / replay.seconds)
                show()
            }
            if progress >= 1 { running = false }
        }
    }

    private func show() { if let spot { pilot.play(spot) } }
}

// MARK: - Rain radar

struct RadarPanel: View {
    @ObservedObject var radar: RadarModel
    let pilot: MapPilot
    let close: () -> Void
    @State private var index = 4
    @State private var running = false

    var body: some View {
        MapPanel(title: "Regenradar · Deutscher Wetterdienst", close: close) {
            if radar.failed {
                HStack {
                    Text("Gerade nicht erreichbar.").font(.subheadline)
                    Spacer()
                    Button("Erneut versuchen") { radar.start() }.buttonStyle(.bordered)
                }
            } else {
                HStack {
                    Text(title).font(.headline).monospacedDigit()
                    Spacer()
                    if radar.loaded.count < radar.times.count { ProgressView() }
                }
                HStack(spacing: 10) {
                    Button { running.toggle() } label: {
                        Image(systemName: running ? "pause.fill" : "play.fill").font(.title3).frame(width: 40, height: 40).contentShape(Circle())
                    }
                    .buttonStyle(.plain).foregroundStyle(LHTheme.accent)
                    .accessibilityLabel(running ? "Anhalten" : "Abspielen")
                    Slider(value: Binding(get: { Double(index) }, set: { index = Int($0.rounded()); running = false }), in: 0...11, step: 1).tint(LHTheme.accent)
                        .accessibilityValue(title)
                }
            }
        }
        .onChange(of: index) { _, _ in show() }
        .onChange(of: radar.loaded.count, initial: true) { _, _ in show() }
        .task(id: running) {
            while running, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(index == 11 ? 1400 : 550))
                if !Task.isCancelled { index = (index + 1) % 12 }
            }
        }
    }

    private var title: String {
        guard radar.times.indices.contains(index) else { return "Lädt …" }
        let minutes = (index - 4) * 15
        let time = radar.times[index].formatted(date: .omitted, time: .shortened)
        return minutes == 0 ? "\(time) · jetzt" : minutes < 0 ? "\(time) · vor \(-minutes) Min." : "\(time) · Vorhersage"
    }

    /// Until the picture is there the last one stays.
    private func show() {
        guard radar.times.indices.contains(index), let image = radar.loaded[radar.times[index]] else { return }
        pilot.showRadar(image)
    }
}

// MARK: - Period

/// Year, month and day on one page; every tap shows that period.
struct PeriodView: View {
    @Binding var span: MapSpan
    let book: MapBook
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var year = 0
    @State private var month: Int?
    private let calendar = Calendar.current

    private func sum(_ span: MapSpan) -> MapBook.Day {
        guard let range = span.interval(calendar) else { return .init() }
        return book.days.reduce(into: .init()) { if $1.key >= range.start, $1.key < range.end { $0.metres += $1.value.metres; $0.ways += $1.value.ways } }
    }

    private var years: [Int] { Set(book.order.map { calendar.component(.year, from: $0) }).sorted(by: >) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 10) {
                        chip("Neueste", "60 Strecken", .newest)
                        chip("Alle Wege", LHFormat.distance(book.days.values.reduce(0) { $0 + $1.metres }, miles: sync.usesMiles), .all)
                    }
                    if years.isEmpty {
                        ContentUnavailableView("Noch keine Wege", systemImage: "map", description: Text("Nimm einen Weg auf oder lade deine Strecken."))
                    } else {
                        Text("Jahr").font(.headline)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(years, id: \.self) { item in
                                let value = MapSpan.year(item)
                                chip(String(item), LHFormat.distance(sum(value).metres, miles: sync.usesMiles), value) { year = item; month = nil }
                            }
                        }
                        Text("Monate \(String(year))").font(.headline)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(1...12, id: \.self) { item in
                                let value = MapSpan.month(year, item), total = sum(value)
                                chip(calendar.shortMonthSymbols[item - 1], total.ways == 0 ? "–" : LHFormat.distance(total.metres, miles: sync.usesMiles), value) { month = item }
                                    .disabled(total.ways == 0).opacity(total.ways == 0 ? 0.4 : 1)
                            }
                        }
                        if let month { days(month) }
                    }
                }
                .frame(maxWidth: 620).frame(maxWidth: .infinity)
                .padding()
            }
            .background(LHTheme.bg)
            .navigationTitle("Zeitraum")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        .sensoryFeedback(.selection, trigger: span)
        .onAppear {
            switch span {
            case .year(let y): year = y
            case .month(let y, let m), .day(let y, let m, _): year = y; month = m
            default: year = years.first ?? calendar.component(.year, from: Date())
            }
        }
        // The ways may arrive only after the page has opened.
        .onChange(of: years.first) { _, newest in
            if let newest, !years.contains(year) { year = newest; month = nil }
        }
    }

    @ViewBuilder
    private func days(_ month: Int) -> some View {
        if let range = MapSpan.month(year, month).interval(calendar) {
            let blank = (calendar.component(.weekday, from: range.start) - calendar.firstWeekday + 7) % 7
            let count = calendar.range(of: .day, in: .month, for: range.start)?.count ?? 30
            let symbols = calendar.veryShortStandaloneWeekdaySymbols
            Text("Tage im \(range.start.formatted(.dateTime.month(.wide)))").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(0..<7, id: \.self) { Text(symbols[($0 + calendar.firstWeekday - 1) % 7]).font(.caption2).foregroundStyle(.secondary) }
                ForEach(0..<(blank + count), id: \.self) { cell in
                    if cell < blank { Color.clear.frame(height: 42) } else { day(month, cell - blank + 1) }
                }
            }
        }
    }

    private func day(_ month: Int, _ number: Int) -> some View {
        let value = MapSpan.day(year, month, number), total = sum(value), on = span == value
        return Button { span = value } label: {
            Text("\(number)").font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(maxWidth: .infinity).frame(height: 42)
                .foregroundStyle(on ? LHTheme.onAccent : LHTheme.ink)
                .background(on ? LHTheme.accent : total.ways > 0 ? LHTheme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(PressableStyle())
        .disabled(total.ways == 0).opacity(total.ways == 0 ? 0.35 : 1)
        .accessibilityLabel("\(number). \(calendar.monthSymbols[month - 1]), \(LHFormat.distance(total.metres, miles: sync.usesMiles))")
    }

    private func chip(_ title: String, _ detail: String, _ value: MapSpan, then: @escaping () -> Void = {}) -> some View {
        let on = span == value
        return Button { span = value; then() } label: {
            VStack(spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.caption2).monospacedDigit().opacity(0.8).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10).padding(.horizontal, 4)
            .foregroundStyle(on ? LHTheme.onAccent : LHTheme.ink)
            .background(on ? LHTheme.accent : LHTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Places

/// Days on which a way passed a place.
struct HereView: View {
    let place: MapPlace
    let book: MapBook
    let loading: Bool
    let open: (Date) -> Void
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var days: [Date]?

    var body: some View {
        NavigationStack {
            List {
                if let days, !days.isEmpty {
                    Section {
                        ForEach(days, id: \.self) { day in
                            Button { open(day) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(day.formatted(date: .long, time: .omitted)).foregroundStyle(LHTheme.ink)
                                        Text(day.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(LHFormat.distance(book.days[day]?.metres ?? 0, miles: sync.usesMiles)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(LHTheme.ink)
                                }
                            }
                        }
                    } header: {
                        Text(days.count == 1 ? "An 1 Tag" : "An \(days.count.formatted()) Tagen")
                    } footer: {
                        Text("Wege im Umkreis von \(LHFormat.distance(place.reach, miles: sync.usesMiles)). Ein Tipp zeigt den Tag auf der Karte.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LHTheme.bg)
            .overlay {
                if days == nil || loading && days?.isEmpty == true { ProgressView() } else if days?.isEmpty == true {
                    ContentUnavailableView("Kein Weg gefunden", systemImage: "mappin.slash",
                                           description: Text("Im Umkreis von \(LHFormat.distance(place.reach, miles: sync.usesMiles)) ist auf diesem Gerät kein Weg."))
                }
            }
            .navigationTitle(place.name.map { "Wann war ich hier? \($0)" } ?? "Wann war ich hier?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
        }
        // Again when the ways arrive only after the page has opened.
        .task(id: book.ways.count) {
            let book = book, place = place
            days = await Task.detached(priority: .userInitiated) { book.visits(lat: place.lat, lon: place.lon, within: place.reach) }.value
        }
    }
}

@MainActor
private final class PlaceSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    @Published var failed = false
    private let completer = MKLocalSearchCompleter()

    func begin(_ region: MKCoordinateRegion) {
        completer.delegate = self
        completer.region = region
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func ask(_ text: String) {
        failed = false
        if text.trimmingCharacters(in: .whitespaces).isEmpty { completer.cancel(); results = [] } else { completer.queryFragment = text }
    }

    func place(_ found: MKLocalSearchCompletion) async -> MapPlace? {
        guard let answer = try? await MKLocalSearch(request: .init(completion: found)).start(), let item = answer.mapItems.first else { failed = true; return nil }
        let center = item.placemark.coordinate
        // A town is larger than a house.
        let reach = min(25_000, max(150, answer.boundingRegion.span.latitudeDelta * 111_195 / 2))
        return MapPlace(name: found.title, lat: center.latitude, lon: center.longitude, reach: item.pointOfInterestCategory == nil ? (reach / 50).rounded() * 50 : 150)
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) { MainActor.assumeIsolated { results = self.completer.results } }
    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) { MainActor.assumeIsolated { failed = true } }
}

struct PlaceSearchView: View {
    let around: MKCoordinateRegion
    let choose: (MapPlace) -> Void
    @StateObject private var search = PlaceSearch()
    @State private var text = ""
    @State private var working = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(search.results.enumerated()), id: \.offset) { _, item in
                    Button {
                        working = true
                        Task {
                            let place = await search.place(item)
                            working = false
                            if let place { choose(place) }
                        }
                    } label: { Explained(item.title, item.subtitle).foregroundStyle(LHTheme.ink) }
                }
                if search.failed { Text("Suche gerade nicht möglich. Prüfe die Internetverbindung.").font(.caption).foregroundStyle(.secondary) }
            }
            .scrollContentBackground(.hidden)
            .background(LHTheme.bg)
            .disabled(working)
            .overlay {
                if text.isEmpty {
                    ContentUnavailableView("Ort suchen", systemImage: "magnifyingglass", description: Text("Zeigt den Ort und die Tage, an denen du dort warst."))
                }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Stadt, Straße oder Ort")
            .onChange(of: text) { _, now in search.ask(now) }
            .navigationTitle("Ort suchen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
        }
        .onAppear { search.begin(around) }
    }
}
