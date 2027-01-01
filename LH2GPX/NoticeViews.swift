import Charts
import MapKit
import SwiftUI

/// Everything that website and devices report, newest first.
@MainActor
struct NoticesView: View {
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        List {
            Section {
                ForEach(notices.visible) { notice in
                    Button { notices.open(notice) } label: { row(notice) }
                        .swipeActions {
                            Button("Verwerfen", role: .destructive) { notices.mark([notice.key], dismissed: true) }
                        }
                }
            } footer: {
                if !notices.visible.isEmpty {
                    Text(sync.paired ? "Gelesen und verworfen gilt auch auf der Website und deinen anderen Geräten."
                                     : "Mit einem verbundenen Webkonto erscheinen dieselben Mitteilungen auf allen Geräten.")
                }
            }
            Section("Rückblick") {
                Toggle("„Heute vor einem Jahr“ um 9 Uhr", isOn: Binding(get: { notices.enabled("memory") }, set: { notices.enable("memory", $0) }))
                Toggle("Monatsbericht am 1. um 9 Uhr", isOn: Binding(get: { notices.enabled("month") }, set: { notices.enable("month", $0) }))
            }
        }
        .overlay {
            if notices.visible.isEmpty {
                ContentUnavailableView("Keine Mitteilungen", systemImage: "bell",
                                       description: Text("Hier erscheinen Rückblicke, fertige Importe und Hinweise zu deinen Aufnahmen."))
                    .allowsHitTesting(false)
            }
        }
        .navigationTitle("Mitteilungen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if notices.unread > 0 {
                Button("Alle gelesen") { notices.mark(notices.visible.filter { !$0.read }.map(\.key)) }
            }
        }
        .refreshable { await sync.exchangeNotices() }
    }

    private func row(_ notice: SyncNotice) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon(notice.kind)).foregroundStyle(LHTheme.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(notice.title).font(.subheadline.weight(notice.read ? .regular : .bold)).foregroundStyle(.primary)
                if !notice.body.isEmpty { Text(notice.body).font(.caption).foregroundStyle(.secondary) }
                Text(notice.due.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            if !notice.read { Circle().fill(.orange).frame(width: 8, height: 8).padding(.top, 6).accessibilityLabel("Ungelesen") }
        }
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "memory": return "clock.arrow.circlepath"
        case "month": return "calendar"
        case "import": return "square.and.arrow.down"
        case "recording": return "exclamationmark.triangle"
        case "autostart": return "figure.walk.motion"
        default: return "bell"
        }
    }
}

struct NoticeBell: View {
    @EnvironmentObject private var notices: NoticeCenter

    var body: some View {
        Button { notices.target = .list } label: {
            Image(systemName: notices.unread > 0 ? "bell.badge.fill" : "bell")
                .foregroundStyle(notices.unread > 0 ? Color.orange : LHTheme.accent)
        }
        .accessibilityLabel(notices.unread > 0 ? "Mitteilungen, \(notices.unread) ungelesen" : "Mitteilungen")
    }
}

/// What a notification or a card leads to.
@MainActor
struct NoticeTargetView: View {
    let target: NoticeCenter.Target
    @ObservedObject var model: TrackerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch target {
                case .list: NoticesView()
                case .day(let day): LookBackDayView(day: day)
                case .month(let day): LookBackMonthView(start: day)
                case .log(let id):
                    if let log = model.logs.load(id) { RecordingLogView(log: log) } else {
                        ContentUnavailableView("Kein Protokoll", systemImage: "doc.text.magnifyingglass",
                                               description: Text("Diese Aufnahme wurde auf einem anderen Gerät gemacht."))
                    }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fertig") { dismiss() } } }
        }
    }
}

// MARK: - Look-backs

@MainActor
struct LookBackCard: View {
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Rückblick", systemImage: "clock.arrow.circlepath").font(.headline)
            if notices.memories.isEmpty {
                Text("An diesem Tag gibt es in früheren Jahren keine Strecke.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(notices.memories.prefix(3)) { memory in
                Button { notices.target = .day(memory.day) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(memory.title).font(.subheadline.weight(.semibold))
                            Text(memory.day.formatted(date: .complete, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(LHFormat.distance(memory.sum.metres, miles: sync.usesMiles)).font(.subheadline.weight(.semibold)).monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            HStack {
                Button("Dieser Monat") { notices.target = .month(Date()) }
                Button("Letzter Monat") {
                    notices.target = .month(Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date())
                }
            }
            .buttonStyle(.bordered).controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }
}

@MainActor
struct LookBackDayView: View {
    let day: Date
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel
    @State private var sum: DayBook.Sum?
    @State private var lines: [[CLLocationCoordinate2D]] = []
    @State private var loaded = false

    private var photos: [SyncModel.GalleryPhoto] {
        sync.allPhotos.filter { $0.taken.map { Calendar.current.isDate($0, inSameDayAs: day) } ?? false }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if !lines.isEmpty {
                    Map {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            MapPolyline(coordinates: line).stroke(LHTheme.trackLine, lineWidth: 4)
                        }
                    }
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                if let sum {
                    VStack(spacing: 10) {
                        LabeledContent("Strecke", value: LHFormat.distance(sum.metres, miles: sync.usesMiles))
                        LabeledContent("In Bewegung", value: LHFormat.duration(sum.seconds))
                        LabeledContent("Aufstieg", value: LHFormat.altitude(sum.climb, miles: sync.usesMiles))
                    }
                    .trackerCard()
                } else if loaded {
                    ContentUnavailableView("Tag nicht auf diesem iPhone", systemImage: "icloud.and.arrow.down",
                                           description: Text("Gleiche im WLAN mit deinem Webkonto ab, dann wird die Strecke geladen."))
                } else { ProgressView().frame(maxWidth: .infinity) }
                if !photos.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack { ForEach(photos) { AsyncThumbnail(file: $0.file, size: 120) } }
                    }
                }
            }
            .padding()
        }
        .background(LHTheme.bg)
        .navigationTitle(day.formatted(date: .long, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let result = await notices.day(day)
            lines = result.lines.prefix(80).map { line in
                MapTabView.downsample(line.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }, maxCount: 600)
            }
            sum = result.sum
            loaded = true
        }
    }
}

@MainActor
struct LookBackMonthView: View {
    let start: Date
    @EnvironmentObject private var notices: NoticeCenter
    @EnvironmentObject private var sync: SyncModel
    @State private var report: LookBack.Month?
    @State private var bars: [(day: Date, metres: Double)] = []
    @State private var loaded = false

    private var span: DateInterval { Calendar.current.dateInterval(of: .month, for: start) ?? DateInterval(start: start, duration: 86400) }
    private var unit: Double { sync.usesMiles ? 1609.344 : 1000 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let report {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(LHFormat.distance(report.sum.metres, miles: sync.usesMiles))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold)).monospacedDigit()
                        Text("an \(report.activeDays) \(report.activeDays == 1 ? "Tag" : "Tagen")").foregroundStyle(.secondary)
                        Chart(bars, id: \.day) { bar in
                            BarMark(x: .value("Tag", bar.day, unit: .day), y: .value(sync.usesMiles ? "mi" : "km", bar.metres / unit))
                                .foregroundStyle(LHTheme.accent)
                        }
                        .chartXScale(domain: span.start...span.end)
                        .frame(height: 170)
                    }
                    .trackerCard()
                    VStack(spacing: 10) {
                        LabeledContent("In Bewegung", value: LHFormat.duration(report.sum.seconds))
                        LabeledContent("Aufstieg", value: LHFormat.altitude(report.sum.climb, miles: sync.usesMiles))
                        if let longest = report.longest {
                            Button { notices.target = .day(longest) } label: {
                                LabeledContent("Längster Tag") {
                                    Text("\(longest.formatted(.dateTime.day().month())) · \(LHFormat.distance(report.longestMetres, miles: sync.usesMiles))")
                                }
                            }
                        }
                        if report.monthBefore > 0 { LabeledContent("Monat davor", value: LHFormat.distance(report.monthBefore, miles: sync.usesMiles)) }
                        if report.yearBefore > 0 { LabeledContent("Ein Jahr davor", value: LHFormat.distance(report.yearBefore, miles: sync.usesMiles)) }
                    }
                    .trackerCard()
                    Text("Berechnet aus den Strecken auf diesem iPhone.").font(.caption).foregroundStyle(.secondary)
                } else if loaded {
                    ContentUnavailableView("Keine Strecken in diesem Monat", systemImage: "calendar")
                } else { ProgressView().frame(maxWidth: .infinity) }
            }
            .padding()
        }
        .background(LHTheme.bg)
        .navigationTitle(start.formatted(.dateTime.month(.wide).year()))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let result = await notices.month(start)
            bars = result.days.filter { $0.key >= span.start && $0.key < span.end }.map { ($0.key, $0.value.metres) }.sorted { $0.day < $1.day }
            report = result.report
            loaded = true
        }
    }
}

// MARK: - Log of a recording

@MainActor
struct RecordingLogsView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    @State private var logs: [RecordingLog] = []

    var body: some View {
        List(logs) { log in
            NavigationLink { RecordingLogView(log: log) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sync.state.names?[log.id] ?? log.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.headline)
                    HStack(spacing: 6) {
                        Text(LHFormat.distance(log.metres, miles: sync.usesMiles))
                        if log.gaps.isEmpty { Label("ohne Lücke", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                        else {
                            Label(log.gaps.count == 1 ? "1 Lücke" : "\(log.gaps.count) Lücken", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .overlay {
            if logs.isEmpty {
                ContentUnavailableView("Noch kein Protokoll", systemImage: "doc.text.magnifyingglass",
                                       description: Text("Ab der nächsten Aufnahme steht hier, ob es Lücken gab und warum."))
            }
        }
        .navigationTitle("Aufnahme-Protokoll")
        .navigationBarTitleDisplayMode(.inline)
        .task { logs = model.logs.all() }
    }
}

@MainActor
struct RecordingLogView: View {
    let log: RecordingLog
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        List {
            Section {
                LabeledContent("Aufgezeichnet", value: log.coverage(until: Date()).formatted(.percent.precision(.fractionLength(0...1))))
                LabeledContent("Dauer", value: LHFormat.duration((log.endedAt ?? Date()).timeIntervalSince(log.startedAt) - (log.pausedSeconds ?? 0)))
                if let paused = log.pausedSeconds { LabeledContent("Pausen", value: LHFormat.duration(paused)) }
                LabeledContent("Strecke", value: LHFormat.distance(log.metres, miles: sync.usesMiles))
                LabeledContent("Punkte", value: log.points.formatted())
                LabeledContent("Profil", value: log.profile)
                if log.restSeconds >= 60 { LabeledContent("GPS im Stand gedrosselt", value: LHFormat.duration(log.restSeconds)) }
            } footer: {
                Text(log.gaps.isEmpty ? "Keine Lücke über 5 Minuten." : "Über Lücken von mehr als 5 Minuten zeichnet die Karte keine Linie.")
            }
            if !log.gaps.isEmpty {
                Section("Lücken") {
                    ForEach(Array(log.gaps.enumerated()), id: \.offset) { _, gap in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(gap.cause.title).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(LHFormat.duration(gap.seconds)).monospacedDigit()
                            }
                            Text("\(gap.from.formatted(date: .omitted, time: .shortened)) – \(gap.to.formatted(date: .omitted, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(gap.cause.advice).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !log.modes.isEmpty {
                Section("Fortbewegung") {
                    ForEach(log.modes.sorted { $0.value.metres > $1.value.metres }, id: \.key) { ModeRow(mode: $0.key, sum: $0.value) }
                }
            }
            Section("Verlauf") {
                ForEach(Array(log.events.enumerated()), id: \.offset) { _, event in
                    HStack(alignment: .top) {
                        Text(event.time.formatted(date: .omitted, time: .standard)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text(title(event.kind)).font(.subheadline)
                            if let note = event.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle(log.startedAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func title(_ kind: RecordingLog.Kind) -> String {
        switch kind {
        case .started: return "Aufnahme gestartet"
        case .autoStarted: return "Automatisch gestartet"
        case .resumed: return "Nach Unterbrechung fortgesetzt"
        case .stopped: return "Aufnahme beendet"
        case .autoStopped: return "Automatisch beendet (20 Minuten an einem Ort)"
        case .closed: return "Nicht fortgesetzt, Punkte gesichert"
        case .signalLost: return "GPS-Signal schwach oder weg"
        case .signalBack: return "GPS-Signal wieder da"
        case .requested: return "Keine Standorte seit 3 Minuten, neu angefordert"
        case .imprecise: return "Genauer Standort aus"
        case .precise: return "Genauer Standort an"
        case .lowPowerOn: return "Stromsparmodus an"
        case .lowPowerOff: return "Stromsparmodus aus"
        case .permission: return "Standortfreigabe entzogen"
        case .storage: return "iPhone-Speicher voll"
        case .resting: return "Stillstand erkannt, GPS gedrosselt"
        case .paused: return "Pausiert"
        case .continued: return "Fortgesetzt"
        case .discarded: return "Automatischer Start verworfen (weniger als 300 m)"
        case .moving: return "Bewegung erkannt, GPS wieder genau"
        }
    }
}

struct ModeRow: View {
    let mode: String
    let sum: ModeMeter.Sum
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        HStack {
            Label(LHFormat.modeName(mode), systemImage: icon)
            Spacer()
            Text("\(LHFormat.distance(sum.metres, miles: sync.usesMiles)) · \(LHFormat.duration(sum.seconds))").monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.subheadline)
    }

    private var icon: String {
        switch TravelMode(rawValue: mode) {
        case .walking: return "figure.walk"
        case .running: return "figure.run"
        case .cycling: return "bicycle"
        case .vehicle: return "car.fill"
        case .flying: return "airplane"
        case nil: return "questionmark"
        }
    }
}
