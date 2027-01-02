import Charts
import MapKit
import SwiftUI
import UIKit

// Following a way, planned tours, the same way again, shortening a recording and "Dein Jahr".

// MARK: - Following

/// The route one follows. Gets positions from the recording, otherwise from the map while it is open.
@MainActor
final class FollowModel: ObservableObject {
    static let shared = FollowModel()
    @Published private(set) var guide: RouteGuide?
    /// Counts up when the map shall come to the front.
    @Published private(set) var shown = 0
    /// Title and detail for the Live Activity while the app is in the background.
    var announce: ((String, String) -> Void)?
    var usesMiles: (() -> Bool)?

    private struct Saved: Codable {
        var route: FollowRoute
        var reversed: Bool
        var progress, covered: Double
        var joined, arrived: Bool
        var time: Date
    }
    private let file = URL.applicationSupportDirectory.appendingPathComponent("FollowV1.json")
    private var saved = Date.distantPast
    private var loaded = false

    private init() { load() }

    /// Before the first unlock after a restart the file cannot be read; then the next position tries again.
    private func load() {
        guard !loaded else { return }
        guard FileManager.default.fileExists(atPath: file.path) else { loaded = true; return }
        guard let data = try? Data(contentsOf: file) else { return }
        loaded = true
        guard let old = try? JSONDecoder().decode(Saved.self, from: data), Date().timeIntervalSince(old.time) < 86400 else { return }
        var fresh = RouteGuide(old.route, reversed: old.reversed)
        fresh.restore(progress: old.progress, covered: old.covered, joined: old.joined, arrived: old.arrived)
        guide = fresh
    }

    private func save() {
        saved = Date()
        guard let guide else { try? FileManager.default.removeItem(at: file); return }
        let now = Saved(route: guide.route, reversed: guide.reversed, progress: guide.progress, covered: guide.covered, joined: guide.joined, arrived: guide.arrived, time: saved)
        try? JSONEncoder().encode(now).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func start(_ route: FollowRoute) {
        loaded = true
        guide = RouteGuide(route)
        save()
        shown += 1
    }

    func turnRound() {
        guard let guide else { return }
        self.guide = RouteGuide(guide.route, reversed: !guide.reversed)
        save()
    }

    func stop() {
        guide = nil
        save()
    }

    func add(_ place: CLLocation) {
        load()
        guard var next = guide, abs(place.timestamp.timeIntervalSinceNow) < 60 else { return }
        let event = next.add(lat: place.coordinate.latitude, lon: place.coordinate.longitude, accuracy: place.horizontalAccuracy)
        guard next != guide else { return }
        guide = next
        if event != nil || Date().timeIntervalSince(saved) > 20 { save() }
        let miles = usesMiles?() ?? false, rest = "Noch \(LHFormat.distance(next.remaining, miles: miles))"
        let active = UIApplication.shared.applicationState == .active
        switch event {
        case .left(let metres):
            if active { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
            else { announce?("\(LHFormat.distance(metres, miles: miles)) neben dem Weg", rest) }
        case .arrived:
            if active { UINotificationFeedbackGenerator().notificationOccurred(.success) } else { announce?("Ziel erreicht", next.route.name) }
        case .back: if active { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        case nil: break
        }
    }
}

/// Planned tours from files without times. They stay on this phone.
@MainActor
final class TourShelf: ObservableObject {
    static let shared = TourShelf()
    @Published private(set) var tours: [FollowRoute] = []
    /// Just opened from another app: asks whether to follow.
    @Published var offered: FollowRoute?
    private let file = URL.applicationSupportDirectory.appendingPathComponent("ToursV1.json")

    private init() {
        tours = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([FollowRoute].self, from: $0) } ?? []
    }

    /// The same tour again replaces the old one.
    func add(_ list: [FollowRoute]) {
        tours = list + tours.filter { old in !list.contains { $0.places == old.places } }
        save()
    }

    func remove(_ id: UUID) {
        tours.removeAll { $0.id == id }
        save()
    }

    private func save() { try? JSONEncoder().encode(tours).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
}

/// At the lower edge of the map while following.
struct FollowPanel: View {
    @ObservedObject var follow: FollowModel
    let recording: Bool
    let miles: Bool

    var body: some View {
        if let guide = follow.guide {
            MapPanel(title: guide.route.name.isEmpty ? "Folgen" : "Folgen · \(guide.route.name)", close: follow.stop) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(guide.arrived ? "Ziel erreicht" : "Noch \(LHFormat.distance(guide.remaining, miles: miles))")
                            .font(.title3.bold()).monospacedDigit().counting(guide.remaining)
                        if let beside = guide.beside {
                            Label("\(LHFormat.distance(beside, miles: miles)) neben dem Weg", systemImage: "arrow.triangle.branch")
                                .font(.caption.weight(.semibold)).foregroundStyle(.orange)
                        } else {
                            Text(guide.arrived ? "Gut gemacht." : recording ? "Auf dem Weg. Geht auch gesperrt weiter." : "Mit einer Aufnahme geht es auch gesperrt weiter.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    Button("Richtung umkehren", systemImage: "arrow.left.arrow.right", action: follow.turnRound)
                        .labelStyle(.iconOnly).buttonStyle(.bordered)
                }
                ProgressView(value: min(1, max(0, guide.progress / max(1, guide.metres)))).tint(.orange).accessibilityHidden(true)
            }
        }
    }
}

// MARK: - The same way again

@MainActor
struct SameWayCard: View {
    let track: UUID
    @EnvironmentObject private var sync: SyncModel
    @State private var found: SameWay.Result?
    @State private var all = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let found, let best = found.best {
                Text("Diesen Weg bist du \(found.trips.count)-mal gegangen").font(.headline)
                HStack {
                    value("Bestzeit", LHFormat.duration(best.seconds))
                    value("Schnitt", LHFormat.duration(found.mean))
                    if let own = found.trips.first(where: { $0.id == track }) { value("Diesmal", LHFormat.duration(own.seconds)) }
                }
                ForEach(all ? found.trips[...] : found.trips.prefix(5)) { trip in
                    HStack {
                        Image(systemName: trip.id == best.id ? "trophy.fill" : "circle.fill")
                            .font(trip.id == best.id ? .caption : .system(size: 5)).frame(width: 20)
                            .foregroundStyle(trip.id == best.id ? .orange : .secondary)
                        Text(trip.start.formatted(date: .abbreviated, time: .shortened)).fontWeight(trip.id == track ? .bold : .regular)
                        Spacer()
                        Text(LHFormat.duration(trip.seconds)).monospacedDigit()
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
                if found.trips.count > 5 { Button(all ? "Weniger anzeigen" : "Alle \(found.trips.count) anzeigen") { all.toggle() }.font(.subheadline) }
                Text("Verglichen wird die Zeit in Bewegung, gleiche Richtung.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(CardIf(shown: found != nil))
        .task(id: sync.dataKey) {
            let result = await sync.sameWay(as: track)
            if !Task.isCancelled { found = result }
        }
    }

    private func value(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// No empty frame while there is nothing to show.
private struct CardIf: ViewModifier {
    let shown: Bool
    func body(content: Content) -> some View { if shown { content.trackerCard() } else { content } }
}

// MARK: - Shortening

@MainActor
struct TrimView: View {
    let recording: LocalRecording
    let done: () -> Void
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var from = 0.0
    @State private var to: Double
    @State private var marks: [Double] = []
    @State private var asks = false
    @State private var failed = false

    init(recording: LocalRecording, done: @escaping () -> Void) {
        self.recording = recording
        self.done = done
        _to = State(initialValue: Double(max(1, recording.points.count - 1)))
    }

    private var last: Int { recording.points.count - 1 }
    private var first: Int { min(last, max(0, Int(from.rounded()))) }
    private var end: Int { min(last, max(0, Int(to.rounded()))) }
    private var changed: Bool { first > 0 || end < last }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Map {
                    MapPolyline(coordinates: line(0, last)).stroke(.gray.opacity(0.7), lineWidth: 4)
                    if end > first { MapPolyline(coordinates: line(first, end)).stroke(.orange, lineWidth: 5) }
                    Annotation("", coordinate: spot(first)) { dot(.green) }
                    Annotation("", coordinate: spot(end)) { dot(.red) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .accessibilityLabel("Karte mit dem Teil, der bleibt")
                VStack(alignment: .leading, spacing: 12) {
                    Text("Es bleiben \(LHFormat.distance(metres(first, end), miles: sync.usesMiles))").font(.headline).monospacedDigit()
                    slider("Anfang", first, Binding(get: { from }, set: { from = min($0, to - 1) }))
                    slider("Ende", end, Binding(get: { to }, set: { to = max($0, from + 1) }))
                }
                .trackerCard()
                Button { asks = true } label: { Text("Kürzen").font(.headline).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).foregroundStyle(LHTheme.onAccent)
                    .disabled(!changed || sync.running)
            }
            .pageWidth()
            .padding()
            .background(LHTheme.bg)
            .navigationTitle("Anfang und Ende kürzen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
            .confirmationDialog("Die grauen Teile endgültig entfernen?", isPresented: $asks, titleVisibility: .visible) {
                Button("Kürzen", role: .destructive) {
                    if sync.trim(recording, from: recording.points[first].time, to: recording.points[end].time) { dismiss(); done() } else { failed = true }
                }
                Button("Abbrechen", role: .cancel) {}
            }
            .alert("Nicht mehr möglich", isPresented: $failed) { Button("OK", role: .cancel) {} } message: { Text("Ein Teil der Strecke ist schon im Webkonto.") }
            .task {
                let points = recording.points
                marks = await Task.detached(priority: .userInitiated) {
                    zip(points, points.dropFirst()).reduce(into: [0]) { sum, step in
                        sum.append(sum.last! + (step.1.follows(step.0) ? TrackAnalytics.haversine(lat1: step.0.lat, lon1: step.0.lon, lat2: step.1.lat, lon2: step.1.lon) : 0))
                    }
                }.value
            }
        }
    }

    private func metres(_ a: Int, _ b: Int) -> Double { marks.count > b ? max(0, marks[b] - marks[a]) : 0 }
    private func spot(_ index: Int) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: recording.points[index].lat, longitude: recording.points[index].lon) }
    private func line(_ a: Int, _ b: Int) -> [CLLocationCoordinate2D] { MapTabView.downsample((a...b).map(spot), maxCount: 1500) }
    private func dot(_ color: Color) -> some View { Circle().fill(color).stroke(.white, lineWidth: 3).frame(width: 18, height: 18) }

    private func slider(_ title: String, _ index: Int, _ value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(recording.points[index].time.formatted(date: .omitted, time: .standard)).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.subheadline)
            Slider(value: value, in: 0...Double(max(1, last))).accessibilityLabel(title)
        }
    }
}

// MARK: - A year

/// Also the picture to share: no map and no places.
private struct YearPoster: View {
    let story: YearStory
    let miles: Bool
    static let size = CGSize(width: 360, height: 450)
    private let mint = Color(red: 0.56, green: 0.88, blue: 0.66)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mein Jahr \(String(story.year))").font(.system(size: 17, weight: .semibold)).opacity(0.9)
            Text(LHFormat.distance(story.metres, miles: miles)).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Chart {
                ForEach(story.before) { LineMark(x: .value("Tag", $0.id), y: .value("Strecke", $0.metres), series: .value("Jahr", "davor")) }
                    .foregroundStyle(.white.opacity(0.45)).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                ForEach(story.line) { LineMark(x: .value("Tag", $0.id), y: .value("Strecke", $0.metres), series: .value("Jahr", "dieses")) }
                    .foregroundStyle(mint).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                if let now = story.line.last { PointMark(x: .value("Tag", now.id), y: .value("Strecke", now.metres)).foregroundStyle(mint).symbolSize(50) }
            }
            .chartXScale(domain: 1...366)
            .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
            .frame(maxHeight: .infinity)
            .accessibilityLabel("Verlauf der Strecke über das Jahr")
            HStack {
                Text("Jan"); Spacer()
                if !story.before.isEmpty {
                    Capsule().fill(mint).frame(width: 14, height: 3); Text(String(story.year))
                    Capsule().fill(.white.opacity(0.45)).frame(width: 14, height: 2); Text(String(story.year - 1))
                    Spacer()
                }
                Text("Dez")
            }
            .font(.system(size: 11, weight: .medium)).opacity(0.85)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    value("Aktive Tage", "\(story.activeDays)")
                    value("Längster Tag", LHFormat.distance(story.longestMetres, miles: miles))
                }
                GridRow {
                    value("Stärkster Monat", story.bestMonth.map { Calendar.current.standaloneMonthSymbols[$0 - 1] } ?? "–")
                    value("Aufstieg", LHFormat.altitude(story.climb, miles: miles))
                }
            }
            Text("LH2GPX").font(.system(size: 11, weight: .semibold)).opacity(0.7)
        }
        .padding(22)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [Color(red: 0.05, green: 0.19, blue: 0.16), Color(red: 0.13, green: 0.41, blue: 0.29)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private func value(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(text).font(.system(size: 18, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.system(size: 11)).opacity(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

@MainActor
struct YearStoryView: View {
    /// 0: the newest year with ways.
    @State var year: Int
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel
    @State private var result: DayBook.Result?
    @State private var years: [Int] = []
    @State private var story: YearStory?
    @State private var file: URL?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let story {
                    YearPoster(story: story, miles: sync.usesMiles)
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                        .environment(\.dynamicTypeSize, .large)
                    if story.beforeMetres > 0 { compare(story) }
                    if let day = story.longestDay {
                        NavigationLink { LookBackDayView(day: day) } label: {
                            HStack {
                                Label("Längster Tag: \(day.formatted(date: .long, time: .omitted))", systemImage: "trophy.fill").font(.subheadline.weight(.medium))
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                            .trackerCard()
                        }
                        .buttonStyle(PressableStyle())
                    }
                    if let file {
                        ShareLink(item: file) { Label("Bild teilen", systemImage: "square.and.arrow.up").font(.headline).frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).controlSize(.large).foregroundStyle(LHTheme.onAccent)
                        Text("Das Bild zeigt Zahlen, keine Orte.").font(.caption).foregroundStyle(.secondary)
                    }
                    if let missing = result?.missing, missing > 0 {
                        Text("\(missing == 1 ? "1 Strecke ist" : "\(missing) Strecken sind") noch nicht auf diesem iPhone und \(missing == 1 ? "fehlt" : "fehlen") hier.").font(.caption).foregroundStyle(.secondary)
                    }
                } else if result == nil {
                    ProgressView("Tage werden gelesen …").padding(.top, 80)
                } else {
                    ContentUnavailableView("Noch keine Wege", systemImage: "chart.line.uptrend.xyaxis", description: Text("Nach der ersten Aufnahme beginnt hier dein Jahr."))
                }
            }
            .pageWidth()
            .padding()
            .padding(.bottom, 72)
        }
        .background(LHTheme.bg)
        .navigationTitle("Dein Jahr")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if years.count > 1 {
                Menu(String(year)) { Picker("Jahr", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } } }
            }
        }
        .task(id: sync.dataKey) {
            let all = await notices.days(in: DateInterval(start: .distantPast, end: .distantFuture))
            guard !Task.isCancelled else { return }
            years = YearRelief.years(all.days, calendar: .current)
            if !years.contains(year), let newest = years.first { year = newest }
            result = all
            fill()
        }
        .onChange(of: year) { fill() }
    }

    private func compare(_ story: YearStory) -> some View {
        let gap = story.metres - story.beforeMetres
        let day = Calendar.current.date(byAdding: .day, value: story.before.isEmpty ? 0 : min(story.before.count, story.line.count) - 1,
                                        to: Calendar.current.date(from: DateComponents(year: story.year - 1)) ?? Date())
        let whole = story.line.count >= 365
        return Label {
            Text("\(LHFormat.distance(abs(gap), miles: sync.usesMiles)) \(gap >= 0 ? "mehr" : "weniger") als \(whole ? String(story.year - 1) : "bis zum \(day?.formatted(date: .long, time: .omitted) ?? "")").")
        } icon: { Image(systemName: gap >= 0 ? "arrow.up.right" : "arrow.down.right").foregroundStyle(gap >= 0 ? .green : .orange) }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .trackerCard()
    }

    private func fill() {
        file = nil
        story = result.flatMap { YearStory.make($0.days, year: year, today: Date(), calendar: .current) }
        guard let story else { return }
        let renderer = ImageRenderer(content: YearPoster(story: story, miles: sync.usesMiles).environment(\.locale, .current))
        renderer.scale = 3
        renderer.isOpaque = true
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lh2gpx-jahr-\(story.year).png")
        if let data = renderer.uiImage?.pngData(), (try? data.write(to: url, options: .atomic)) != nil { file = url }
    }
}
