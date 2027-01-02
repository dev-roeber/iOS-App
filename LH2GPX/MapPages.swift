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

/// The calendar for a day, with whole months and years below it.
struct PeriodView: View {
    @Binding var span: MapSpan
    let book: MapBook
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var month: Date?
    private let calendar = Calendar.current

    private var table: DayTable { book.table }
    private var chosen: Date? { if case .day = span { return span.interval(calendar)?.start } else { return nil } }

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 10) {
                            choice("Neueste", "60 Strecken", .newest)
                            if let last = table.last {
                                choice(calendar.isDateInToday(last) ? "Heute" : calendar.isDateInYesterday(last) ? "Gestern" : "Letzter Tag",
                                       "\(last.formatted(.dateTime.day().month(.abbreviated))) · \(length(table.days[last] ?? 0))", MapSpan(day: last, calendar: calendar))
                            }
                            choice("Alle Wege", length(book.days.values.reduce(0) { $0 + $1.metres }), .all)
                        }
                        .id("top")
                        if let month {
                            DayCalendar(table: table, month: $month, chosen: chosen) { choose(MapSpan(day: $0, calendar: calendar)) }
                            whole(month)
                            jumps(month) { target in
                                self.month = target
                                withAnimation { page.scrollTo("top", anchor: .top) }
                            }
                        } else {
                            ContentUnavailableView("Noch keine Wege", systemImage: "map", description: Text("Nimm einen Weg auf oder lade deine Strecken."))
                        }
                    }
                    .frame(maxWidth: 620).frame(maxWidth: .infinity)
                    .padding()
                }
            }
            .background(LHTheme.bg)
            .navigationTitle("Zeitraum")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
        // The ways may arrive only after the page has opened.
        .onChange(of: table.months, initial: true) { _, months in
            if month.map({ !months.contains($0) }) ?? true { month = table.start(for: span, calendar: calendar) }
        }
    }

    private func length(_ metres: Double) -> String { LHFormat.distance(metres, miles: sync.usesMiles) }

    private func choose(_ value: MapSpan) {
        span = value
        dismiss()
    }

    private func whole(_ month: Date) -> some View {
        let year = calendar.component(.year, from: month)
        return HStack(spacing: 10) {
            choice("Ganzer Monat", length(table.byMonth[month]?.metres ?? 0), .month(year, calendar.component(.month, from: month)))
            choice("Ganzes Jahr \(String(year))", length(table.byYear[year]?.metres ?? 0), .year(year))
        }
    }

    /// Turns the calendar to another year or month without choosing anything.
    @ViewBuilder
    private func jumps(_ month: Date, turn: @escaping (Date) -> Void) -> some View {
        let year = calendar.component(.year, from: month)
        Text("Jahr").font(.headline)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(table.years, id: \.self) { item in
                tile(String(item), length(table.byYear[item]?.metres ?? 0), on: item == year) {
                    if let target = table.month(in: item, like: month, calendar: calendar) { turn(target) }
                }
            }
        }
        Text("Monat").font(.headline)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
            ForEach(1...12, id: \.self) { number in
                let item = calendar.date(from: DateComponents(year: year, month: number)) ?? month, sum = table.byMonth[item]
                tile(calendar.shortStandaloneMonthSymbols[number - 1], sum.map { length($0.metres) } ?? "–", on: item == month) { turn(item) }
                    .disabled(sum == nil).opacity(sum == nil ? 0.4 : 1)
            }
        }
    }

    private func choice(_ title: String, _ detail: String, _ value: MapSpan) -> some View {
        let on = span == value
        return Button { choose(value) } label: {
            label(title, detail).foregroundStyle(on ? LHTheme.onAccent : LHTheme.ink)
                .background(on ? LHTheme.accent : LHTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tile(_ title: String, _ detail: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label(title, detail).foregroundStyle(LHTheme.ink)
                .background(on ? LHTheme.accentSoft : LHTheme.surface, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint("Blättert den Kalender.")
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.caption2).monospacedDigit().opacity(0.8).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10).padding(.horizontal, 4)
    }
}

/// One month with the distance of every day. Swiping and the arrows go to the next month with ways.
struct DayCalendar: View {
    let table: DayTable
    @Binding var month: Date?
    var chosen: Date?
    let open: (Date) -> Void
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.accessibilityReduceMotion) private var still
    private let calendar = Calendar.current
    private let row: CGFloat = 46

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                arrow("chevron.left", "Früherer Monat mit Wegen", forward: false)
                VStack(spacing: 2) {
                    Text(month?.formatted(.dateTime.month(.wide).year()) ?? "").font(.headline)
                    Text(detail).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                arrow("chevron.right", "Späterer Monat mit Wegen", forward: true)
            }
            HStack(spacing: 5) {
                ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) {
                    Text($0).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(table.months, id: \.self) { item in
                        grid(item).containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding(get: { month }, set: { if let next = $0 { month = next } }))
            // Always room for six weeks, so that nothing below moves.
            .frame(height: row * 6 + 25)
        }
        .trackerCard()
        .sensoryFeedback(.selection, trigger: month)
    }

    private var detail: String {
        let sum = month.flatMap { table.byMonth[$0] } ?? .init()
        return "\(sum.days == 1 ? "1 Tag" : "\(sum.days) Tage") mit Wegen · \(LHFormat.distance(sum.metres, miles: sync.usesMiles))"
    }

    private func arrow(_ icon: String, _ name: String, forward: Bool) -> some View {
        let next = month.flatMap { table.neighbour(of: $0, forward: forward) }
        return Button { withAnimation(still ? nil : .snappy) { month = next } } label: {
            Image(systemName: icon).font(.headline).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .disabled(next == nil)
        .accessibilityLabel(name)
    }

    private func grid(_ month: Date) -> some View {
        VStack(spacing: 5) {
            ForEach(Array(DayLevel.weeks(of: month, calendar: calendar).enumerated()), id: \.offset) { _, week in
                HStack(spacing: 5) { ForEach(0..<7, id: \.self) { cell(week[$0]) } }
            }
        }
    }

    @ViewBuilder
    private func cell(_ day: Date?) -> some View {
        if let day {
            let number = calendar.component(.day, from: day), today = calendar.isDateInToday(day)
            if let metres = table.days[day] {
                let level = DayLevel.of(metres), on = day == chosen
                Button { open(day) } label: {
                    VStack(spacing: 0) {
                        Text("\(number)").font(.subheadline.weight(.semibold))
                        Text(DayTable.short(metres, miles: sync.usesMiles)).font(.caption2).opacity(0.85)
                    }
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity).frame(height: row)
                    .foregroundStyle(on ? LHTheme.bg : level >= 3 ? LHTheme.onAccent : LHTheme.ink)
                    .background(on ? LHTheme.ink : DaysView.color(level), in: RoundedRectangle(cornerRadius: 11))
                    .overlay { ring(today) }
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel("\(day.formatted(date: .long, time: .omitted)), \(LHFormat.distance(metres, miles: sync.usesMiles))")
                .accessibilityAddTraits(on ? .isSelected : [])
            } else {
                Text("\(number)").font(.subheadline).monospacedDigit().foregroundStyle(LHTheme.ink2).opacity(0.45)
                    .frame(maxWidth: .infinity).frame(height: row)
                    .overlay { ring(today) }
                    .accessibilityHidden(true)
            }
        } else { Color.clear.frame(maxWidth: .infinity).frame(height: row) }
    }

    @ViewBuilder
    private func ring(_ today: Bool) -> some View {
        if today { RoundedRectangle(cornerRadius: 11).strokeBorder(LHTheme.ink, lineWidth: 1.5) }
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
