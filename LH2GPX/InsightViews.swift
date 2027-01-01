import Charts
import MapKit
import SwiftUI

// Splits, tempo colours, picture to share, calendar and goals.

/// Everything about one track that takes time to work out.
struct TrackInsightData: Sendable {
    let metrics: TrackMetrics
    let sections: [[TrackPoint]]
    let pieces: [TrackInsights.Piece]
    let insights: TrackInsights.Result
    let flight: FlightPath?
    let relief: TrackRelief?

    static func make(_ points: [TrackPoint], miles: Bool) async -> TrackInsightData {
        await Task.detached(priority: .userInitiated) {
            let sections = TrackPoint.sections(points).filter { $0.count >= 2 }
            let pieces = TrackInsights.pieces(points), insights = TrackInsights.make(points, unit: miles ? 1609.344 : 1000)
            return TrackInsightData(metrics: TrackAnalytics.summarize(points), sections: sections, pieces: pieces, insights: insights,
                                    flight: FlightPath(sections, speeds: insights.speeds), relief: TrackRelief(pieces))
        }.value
    }
}

enum TempoColor {
    /// Slow to fast, the same as in the Android app.
    static let all: [Color] = [
        Color(red: 0x25 / 255, green: 0x63 / 255, blue: 0xEB / 255), Color(red: 0x08 / 255, green: 0x91 / 255, blue: 0xB2 / 255),
        Color(red: 0x16 / 255, green: 0xA3 / 255, blue: 0x4A / 255), Color(red: 0xF5 / 255, green: 0x9E / 255, blue: 0x0B / 255),
        Color(red: 0xDC / 255, green: 0x26 / 255, blue: 0x26 / 255)
    ]
}

private extension Array where Element == TrackPoint {
    var coordinates: [CLLocationCoordinate2D] { map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } }
}

/// Map of one track, on request coloured by tempo.
struct TrackMap: View {
    let data: TrackInsightData
    var photos: [SyncModel.GalleryPhoto] = []
    /// Place touched in one of the profiles, in metres from the start.
    var spot: Double?
    @Environment(\.horizontalSizeClass) private var width
    @AppStorage("lh2gpx_tempo_colors") private var tempo = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Map {
                if tempo {
                    ForEach(data.pieces) { piece in
                        MapPolyline(coordinates: piece.points.coordinates).stroke(TempoColor.all[piece.level], lineWidth: 4)
                    }
                } else {
                    ForEach(Array(data.sections.prefix(80).enumerated()), id: \.offset) { _, section in
                        MapPolyline(coordinates: MapTabView.downsample(section.coordinates, maxCount: 1000)).stroke(LHTheme.trackLine, lineWidth: 4)
                    }
                }
                ForEach(photos) { photo in
                    if let lat = photo.lat, let lon = photo.lon {
                        Annotation("", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)) {
                            AsyncThumbnail(file: photo.file, size: 34, bordered: true)
                        }
                    }
                }
                if let spot, let place = data.flight?.spot(metres: spot) {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon)) {
                        Circle().fill(.orange).stroke(.white, lineWidth: 3).frame(width: 18, height: 18)
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .frame(height: width == .regular ? 400 : 280)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            HStack(spacing: 8) {
                Toggle("Tempofarben", isOn: $tempo).toggleStyle(.button).controlSize(.small)
                Spacer()
                if tempo { TempoLegend() }
            }
        }
    }
}

struct TempoLegend: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("langsam").font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 2) { ForEach(0..<5, id: \.self) { TempoColor.all[$0].frame(width: 16, height: 6) } }
                .clipShape(Capsule()).accessibilityHidden(true)
            Text("schnell").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Altitude along the way. Dragging shows the value there and the place on the map.
struct ElevationCard: View {
    let metrics: TrackMetrics
    let miles: Bool
    @Binding var spot: Double?

    private var unit: Double { miles ? 1609.344 : 1000 }
    private var altitudes: (low: Double, high: Double) {
        let all = metrics.elevationProfile.map(\.altitudeMetres)
        return (all.min() ?? 0, all.max() ?? 0)
    }
    private func shown(_ metres: Double) -> Double { miles ? metres * 3.28084 : metres }
    private var touched: ElevationSample? {
        spot.flatMap { at in metrics.elevationProfile.min { abs($0.distanceMetres - at) < abs($1.distanceMetres - at) } }
    }

    var body: some View {
        if metrics.elevationProfile.count >= 2 {
            let range = altitudes, room = max(5, (range.high - range.low) * 0.12)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Höhenprofil").font(.headline)
                    Spacer()
                    Text(touched.map { "\(LHFormat.altitude($0.altitudeMetres, miles: miles)) bei \(LHFormat.distance($0.distanceMetres, miles: miles))" }
                         ?? "\(LHFormat.altitude(range.low, miles: miles)) bis \(LHFormat.altitude(range.high, miles: miles))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Chart {
                    ForEach(metrics.elevationProfile) { sample in
                        AreaMark(x: .value("Strecke", sample.distanceMetres / unit),
                                 yStart: .value("Grund", shown(range.low - room)), yEnd: .value("Höhe", shown(sample.altitudeMetres)))
                            .foregroundStyle(.linearGradient(colors: [LHTheme.accent.opacity(0.45), LHTheme.accent.opacity(0.04)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Strecke", sample.distanceMetres / unit), y: .value("Höhe", shown(sample.altitudeMetres)))
                            .foregroundStyle(LHTheme.accent)
                    }
                    if let touched {
                        RuleMark(x: .value("Stelle", touched.distanceMetres / unit)).foregroundStyle(.orange)
                        PointMark(x: .value("Stelle", touched.distanceMetres / unit), y: .value("Höhe", shown(touched.altitudeMetres))).foregroundStyle(.orange)
                    }
                }
                .chartYScale(domain: shown(range.low - room)...shown(range.high + room))
                .chartXSelection(value: spotBinding(unit, $spot))
                .frame(height: 170)
            }
            .trackerCard()
        }
    }
}

/// Charts count in kilometres or miles.
@MainActor
private func spotBinding(_ unit: Double, _ spot: Binding<Double?>) -> Binding<Double?> {
    Binding(get: { spot.wrappedValue.map { $0 / unit } }, set: { spot.wrappedValue = $0.map { $0 * unit } })
}

struct SplitsCard: View {
    let insights: TrackInsights.Result
    let miles: Bool
    @Binding var spot: Double?
    @State private var all = false

    private var touched: TrackInsights.SpeedSample? {
        spot.flatMap { at in insights.speeds.min { abs($0.metres - at) < abs($1.metres - at) } }
    }

    private var unit: Double { miles ? 1609.344 : 1000 }
    private var fastest: Int? {
        let whole = insights.splits.filter { $0.metres >= unit * 0.999 && $0.speed > 0 }
        return whole.count > 1 ? whole.max { $0.speed < $1.speed }?.id : nil
    }

    var body: some View {
        if insights.speeds.count >= 2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Tempoprofil").font(.headline)
                    Spacer()
                    if let touched {
                        Text("\(LHFormat.speed(touched.speed * 3.6, miles: miles)) bei \(LHFormat.distance(touched.metres, miles: miles))")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                Chart {
                    ForEach(insights.speeds) { sample in
                        LineMark(x: .value(miles ? "mi" : "km", sample.metres / unit),
                                 y: .value(miles ? "mph" : "km/h", sample.speed * 3600 / unit))
                            .interpolationMethod(.monotone).foregroundStyle(LHTheme.accent)
                    }
                    if let touched { RuleMark(x: .value("Stelle", touched.metres / unit)).foregroundStyle(.orange) }
                }
                .chartXSelection(value: spotBinding(unit, $spot))
                .chartYAxisLabel(miles ? "mph" : "km/h")
                .chartXAxisLabel(miles ? "mi" : "km")
                .frame(height: 150)
            }
            .trackerCard()
        }
        if !insights.splits.isEmpty {
            let top = insights.splits.map(\.speed).max() ?? 0
            VStack(alignment: .leading, spacing: 10) {
                Text("Abschnitte").font(.headline)
                ForEach(all ? insights.splits[...] : insights.splits.prefix(10)) { split in
                    VStack(spacing: 4) {
                        HStack {
                            Text(split.metres >= unit * 0.999 ? "\(split.id)" : LHFormat.distance(split.metres, miles: miles))
                                .frame(width: 66, alignment: .leading)
                            Text(LHFormat.duration(split.seconds)).frame(maxWidth: .infinity, alignment: .leading)
                            Text(LHFormat.speed(split.speed * 3.6, miles: miles)).fontWeight(split.id == fastest ? .bold : .regular)
                            Text("↑ \(LHFormat.altitude(split.ascent, miles: miles))").foregroundStyle(.secondary).frame(width: 64, alignment: .trailing)
                        }
                        .font(.subheadline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.8)
                        GeometryReader { proxy in
                            Capsule().fill(split.id == fastest ? LHTheme.accent : LHTheme.accent.opacity(0.4))
                                .frame(width: proxy.size.width * (top > 0 ? split.speed / top : 0))
                        }
                        .frame(height: 4).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
                if insights.splits.count > 10 {
                    Button(all ? "Weniger anzeigen" : "Alle \(insights.splits.count) Abschnitte") { all.toggle() }.font(.subheadline)
                }
                Text("Zeit in Bewegung je \(miles ? "Meile" : "Kilometer"), ohne Pausen.").font(.caption).foregroundStyle(.secondary)
            }
            .trackerCard()
        }
    }
}

// MARK: - Picture to share

enum TrackPicture {
    static let size = CGSize(width: 1080, height: 1350)

    /// nil if nothing is left of the line or the map cannot be loaded.
    @MainActor
    static func make(_ sections: [[TrackPoint]], title: String, values: [(String, String)], map: Bool) async -> UIImage? {
        let lines = sections.map { MapTabView.downsample($0.coordinates, maxCount: 1500) }
        var rect = MKMapRect.null
        for point in lines.joined() { rect = rect.union(MKMapRect(origin: MKMapPoint(point), size: MKMapSize(width: 0, height: 0))) }
        guard !rect.isNull else { return nil }
        // Room at the edges, more at the bottom for the values; at least about 300 metres.
        let least = 300 * MKMapPointsPerMeterAtLatitude(MKMapPoint(x: rect.midX, y: rect.midY).coordinate.latitude)
        let scale = max(rect.width / 900, rect.height / 860, least / 900)
        let visible = MKMapRect(x: rect.midX - 540 * scale, y: rect.midY - 520 * scale, width: 1080 * scale, height: 1350 * scale)

        let options = MKMapSnapshotter.Options()
        options.mapRect = visible
        options.size = size
        options.traitCollection = UITraitCollection { $0.userInterfaceStyle = .dark; $0.displayScale = 1 }
        let quiet = MKStandardMapConfiguration(emphasisStyle: .muted)
        quiet.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = quiet
        let snapshot = map ? try? await MKMapSnapshotter(options: options).start() : nil
        if map, snapshot == nil { return nil }

        func place(_ coordinate: CLLocationCoordinate2D) -> CGPoint {
            if let snapshot { return snapshot.point(for: coordinate) }
            let p = MKMapPoint(coordinate)
            return CGPoint(x: (p.x - visible.minX) / scale, y: (p.y - visible.minY) / scale)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            UIColor(red: 0.04, green: 0.13, blue: 0.10, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            snapshot?.image.draw(in: CGRect(origin: .zero, size: size))
            for (width, color) in [(18.0, UIColor.black.withAlphaComponent(0.45)), (10.0, UIColor(red: 0.24, green: 0.86, blue: 0.59, alpha: 1))] {
                for line in lines {
                    let path = UIBezierPath()
                    for (index, point) in line.enumerated() { if index == 0 { path.move(to: place(point)) } else { path.addLine(to: place(point)) } }
                    path.lineWidth = width
                    path.lineCapStyle = .round
                    path.lineJoinStyle = .round
                    color.setStroke()
                    path.stroke()
                }
            }
            let shade = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.85).cgColor]
            if let gradient = CGGradient(colorsSpace: nil, colors: shade as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 900), end: CGPoint(x: 0, y: 1120), options: .drawsAfterEndLocation)
            }
            func write(_ text: String, _ box: CGRect, _ points: CGFloat, _ weight: UIFont.Weight, alpha: CGFloat = 1) {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                (text as NSString).draw(in: box, withAttributes: [.font: UIFont.systemFont(ofSize: points, weight: weight),
                    .foregroundColor: UIColor.white.withAlphaComponent(alpha), .paragraphStyle: style])
            }
            write(title, CGRect(x: 60, y: 1030, width: 960, height: 70), 52, .bold)
            for (index, value) in values.prefix(4).enumerated() {
                let x = 60 + CGFloat(index) * 245
                write(value.1, CGRect(x: x, y: 1130, width: 235, height: 56), 38, .semibold)
                write(value.0, CGRect(x: x, y: 1184, width: 235, height: 40), 27, .regular, alpha: 0.75)
            }
            // Apple asks for its name to stay visible with the map.
            write("LH2GPX", CGRect(x: 60, y: 1268, width: 300, height: 44), 30, .semibold, alpha: 0.75)
            if map {
                write("Karte: Apple Maps", CGRect(x: 740, y: 1274, width: 300, height: 40), 25, .regular, alpha: 0.7)
            }
        }
    }
}

@MainActor
struct SharePictureView: View {
    let data: TrackInsightData
    let title: String
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var hidesEnds = true
    @State private var showsMap = true
    @State private var image: UIImage?
    @State private var file: URL?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Group {
                        if let image { Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Vorschau des Bildes") }
                        else if let problem { ContentUnavailableView("Kein Bild", systemImage: "photo", description: Text(problem)) }
                        else { ProgressView("Bild wird erstellt …").frame(maxWidth: .infinity, minHeight: 320) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Start und Ziel ausblenden", isOn: $hidesEnds)
                        Text("Lässt je 200 m weg. Deine Privatzonen fehlen im Bild immer.").font(.caption).foregroundStyle(.secondary)
                        Toggle("Karte zeigen", isOn: $showsMap)
                    }
                    .trackerCard()
                    if let file {
                        ShareLink(item: file) { Label("Bild teilen", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding()
            }
            .background(LHTheme.bg)
            .navigationTitle("Bild teilen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .task(id: "\(hidesEnds)\(showsMap)") { await draw() }
        }
    }

    private func draw() async {
        image = nil; file = nil; problem = nil
        let zones = sync.state.zones.values.map { (lat: $0.lat, lon: $0.lon, radius: Double($0.radius)) }
        let all = data.sections, hides = hidesEnds, miles = sync.usesMiles, m = data.metrics
        let sections = await Task.detached(priority: .userInitiated) {
            TrackInsights.hidingZones(hides ? TrackInsights.hidingEnds(all) : all, zones: zones)
        }.value
        guard !sections.isEmpty else {
            problem = hides ? "Die Strecke ist zu kurz, um Start und Ziel auszublenden." : "Die ganze Strecke liegt in einer Privatzone."
            return
        }
        let result = await TrackPicture.make(sections, title: title, values: [
            ("Strecke", LHFormat.distance(m.distanceMetres, miles: miles)), ("In Bewegung", LHFormat.duration(m.movingSeconds)),
            ("Ø Tempo", LHFormat.speed(m.averageSpeedKmh, miles: miles)), ("Aufstieg", LHFormat.altitude(m.ascentMetres, miles: miles))
        ], map: showsMap)
        guard !Task.isCancelled else { return }
        guard let result, let data = result.jpegData(compressionQuality: 0.92) else {
            problem = "Die Karte konnte nicht geladen werden. Prüfe die Verbindung oder schalte die Karte aus."
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lh2gpx-bild.jpg")
        do { try data.write(to: url, options: .atomic) } catch { problem = "Zu wenig Speicher auf dem iPhone."; return }
        image = result
        file = url
    }
}

// MARK: - Calendar

@MainActor
struct DaysView: View {
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel
    @State private var month = Date()
    @State private var result = DayBook.Result()
    private let calendar = Calendar.current

    private var total: Double { result.days.values.reduce(0) { $0 + $1.metres } }
    private var active: Int { result.days.values.filter { $0.metres > 0 }.count }
    private var isCurrent: Bool { calendar.isDate(month, equalTo: Date(), toGranularity: .month) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .accessibilityLabel("Vorheriger Monat")
                    Spacer()
                    VStack(spacing: 2) {
                        Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                        Text("\(LHFormat.distance(total, miles: sync.usesMiles)) an \(active) \(active == 1 ? "Tag" : "Tagen")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .accessibilityLabel("Nächster Monat").disabled(isCurrent)
                }
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) {
                            Text($0).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(Array(DayLevel.weeks(of: month, calendar: calendar).enumerated()), id: \.offset) { _, week in
                        GridRow { ForEach(0..<7, id: \.self) { cell(week[$0]) } }
                    }
                }
                .trackerCard()
                HStack(spacing: 10) {
                    ForEach(1..<5, id: \.self) { level in
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 3).fill(Self.color(level)).frame(width: 14, height: 14)
                            Text(legend(level)).font(.caption2)
                        }
                    }
                }
                .foregroundStyle(.secondary)
                NavigationLink { YearReliefView() } label: {
                    HStack {
                        Label("Jahresgebirge in 3D", systemImage: "mountain.2.fill").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle()).trackerCard()
                }
                .buttonStyle(PressableStyle())
                if result.missing > 0 {
                    Text("\(result.missing) Strecken sind noch nicht auf diesem iPhone. Gleiche im WLAN ab.").font(.caption).foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding()
            .padding(.bottom, 72)
        }
        .background(LHTheme.bg)
        .navigationTitle("Tage")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(month.timeIntervalSince1970) \(sync.revision)") {
            guard let range = calendar.dateInterval(of: .month, for: month) else { return }
            let next = await notices.days(in: range)
            if !Task.isCancelled { result = next }
        }
    }

    private static func color(_ level: Int) -> Color { level == 0 ? LHTheme.surface : LHTheme.accent.opacity([0, 0.25, 0.5, 0.75, 1][level]) }

    private func legend(_ level: Int) -> String {
        if sync.usesMiles { return ["", "bis 3 mi", "ab 3 mi", "ab 9 mi", "ab 25 mi"][level] }
        return ["", "bis 5 km", "ab 5 km", "ab 15 km", "ab 40 km"][level]
    }

    private func move(_ months: Int) {
        month = calendar.date(byAdding: .month, value: months, to: month) ?? month
        result = DayBook.Result()
    }

    @ViewBuilder
    private func cell(_ day: Date?) -> some View {
        if let day {
            let metres = result.days[day]?.metres ?? 0, level = DayLevel.of(metres)
            let box = Text("\(calendar.component(.day, from: day))").font(.subheadline.weight(calendar.isDateInToday(day) ? .bold : .regular))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(level >= 3 ? LHTheme.onAccent : LHTheme.ink)
                .background(Self.color(level), in: RoundedRectangle(cornerRadius: 9))
                .overlay { if calendar.isDateInToday(day) { RoundedRectangle(cornerRadius: 9).stroke(LHTheme.ink, lineWidth: 1.5) } }
            if metres > 0 {
                NavigationLink { LookBackDayView(day: day) } label: { box }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(day.formatted(date: .long, time: .omitted)), \(LHFormat.distance(metres, miles: sync.usesMiles))")
            } else { box.opacity(0.6) }
        } else { Color.clear.frame(maxWidth: .infinity, minHeight: 44) }
    }
}

// MARK: - Goals

@MainActor
struct GoalsCard: View {
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel
    @State private var sums = (week: 0.0, month: 0.0)
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Ziele", systemImage: "target").font(.headline)
                Spacer()
                Button(sync.goal(Goals.week) == nil && sync.goal(Goals.month) == nil ? "Ziel setzen" : "Ändern") { editing = true }
                    .font(.subheadline)
            }
            row("Diese Woche", sums.week, sync.goal(Goals.week))
            row("Dieser Monat", sums.month, sync.goal(Goals.month))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
        .task(id: sync.revision) { sums = await notices.goalSums() }
        .sheet(isPresented: $editing) { GoalsEditor().presentationDetents([.medium]) }
    }

    private func row(_ title: String, _ metres: Double, _ goal: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.subheadline)
                if let goal, metres >= goal { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green).accessibilityLabel("erreicht") }
                Spacer()
                Text(LHFormat.distance(metres, miles: sync.usesMiles) + (goal.map { " von " + LHFormat.distance($0, miles: sync.usesMiles) } ?? ""))
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            if let goal { ProgressView(value: min(1, metres / goal)).tint(LHTheme.accent).accessibilityHidden(true) }
        }
    }
}

@MainActor
private struct GoalsEditor: View {
    @EnvironmentObject private var sync: SyncModel
    @Environment(\.dismiss) private var dismiss
    @State private var week = ""
    @State private var month = ""

    private var unit: Double { sync.usesMiles ? 1609.344 : 1000 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    field("Pro Woche", $week)
                    field("Pro Monat", $month)
                } footer: {
                    Text("Leer lassen, um ein Ziel auszuschalten. Die Woche beginnt am Montag. " +
                         (sync.paired ? "Gilt auf allen Geräten." : "Ohne Webkonto nur auf diesem iPhone."))
                }
            }
            .navigationTitle("Ziele")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        sync.setGoal(Goals.week, metres(week))
                        sync.setGoal(Goals.month, metres(month))
                        dismiss()
                    }
                }
            }
            .onAppear { week = text(sync.goal(Goals.week)); month = text(sync.goal(Goals.month)) }
        }
    }

    private func field(_ title: String, _ value: Binding<String>) -> some View {
        LabeledContent(title) {
            HStack {
                TextField("aus", text: value).keyboardType(.numberPad).multilineTextAlignment(.trailing).accessibilityLabel(title)
                Text(sync.usesMiles ? "mi" : "km").foregroundStyle(.secondary)
            }
        }
    }
    private func text(_ metres: Double?) -> String { metres.map { String(Int(($0 / unit).rounded())) } ?? "" }
    private func metres(_ text: String) -> Double? {
        Int(text).flatMap { (1...100_000).contains($0) ? (Double($0) * unit).rounded() : nil }
    }
}

// MARK: - Heatmap

/// All ways at once. MKMapView draws thousands of lines in a few overlays; SwiftUI needs one view per line.
struct HeatmapView: UIViewRepresentable {
    let layers: [MKMultiPolyline]
    let focus: MKMapRect
    /// Counts the wishes to see everything.
    var fits = 0
    /// Room for the bar of the running recording, so that Apple's mark stays visible.
    var lift: CGFloat = 0
    var look = MapLook.standard

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.overrideUserInterfaceStyle = .dark
        map.showsUserLocation = true
        map.showsCompass = false
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        map.layoutMargins.bottom = 8 + lift
        if context.coordinator.look != look {
            context.coordinator.look = look
            switch look {
            case .standard:
                let quiet = MKStandardMapConfiguration(emphasisStyle: .muted)
                quiet.pointOfInterestFilter = .excludingAll
                map.preferredConfiguration = quiet
            case .imagery: map.preferredConfiguration = MKImageryMapConfiguration()
            case .hybrid:
                let names = MKHybridMapConfiguration()
                names.pointOfInterestFilter = .excludingAll
                map.preferredConfiguration = names
            }
        }
        if context.coordinator.fits != fits {
            context.coordinator.fits = fits
            let all = layers.reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
            if !all.isNull { map.setVisibleMapRect(all, edgePadding: UIEdgeInsets(top: 120, left: 30, bottom: 110, right: 70), animated: true) }
        }
        guard context.coordinator.shown.map(ObjectIdentifier.init) != layers.map(ObjectIdentifier.init) else { return }
        map.removeOverlays(map.overlays)
        map.addOverlays(layers, level: .aboveRoads)
        context.coordinator.shown = layers
        if !focus.isNull {
            map.setVisibleMapRect(focus, edgePadding: UIEdgeInsets(top: 90, left: 40, bottom: 110, right: 40), animated: false)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var shown: [MKMultiPolyline] = []
        var fits = 0
        var look: MapLook?

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let lines = overlay as? MKMultiPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
            // One layer alone is dark orange, several on top of each other turn bright yellow.
            renderer.strokeColor = UIColor(red: 1, green: 0.42, blue: 0.10, alpha: 0.6)
            renderer.lineWidth = 3
            renderer.lineJoin = .round
            renderer.blendMode = .plusLighter
            return renderer
        }
    }

    /// Lines of one layer do not add up where they cross, so the tracks are spread over several.
    nonisolated static func build(_ tracks: [[[CLLocationCoordinate2D]]], layers: Int = 12) -> [MKMultiPolyline] {
        var groups = [[MKPolyline]](repeating: [], count: layers)
        for (index, track) in tracks.enumerated() {
            groups[index % layers] += track.map { MKPolyline(coordinates: $0, count: $0.count) }
        }
        return groups.filter { !$0.isEmpty }.map(MKMultiPolyline.init)
    }
}
