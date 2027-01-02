import SwiftUI

/// Page "Webkonto": the sync at a glance, its steps, what it holds and what happened last.
/// Order and words are the same as in the Android app.
@MainActor
struct WebAccountView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    @ObservedObject private var pair = PairLink.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var reloading = false
    @State private var removing = false
    @State private var again = false
    @State private var allRuns = false
    @State private var note = ""
    @State private var track: Shown?

    private struct Shown: Identifiable { let id: UUID }

    private var canDisconnect: Bool {
        !model.tracking && model.liveWaiting == 0 && !model.singleSending && !model.measuring &&
            !sync.running && sync.loadingStatsYear == nil && sync.activity?.state != .running
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if sync.paired {
                    header
                    CardColumns {
                        tiles
                        history
                        settings
                        device
                    }
                } else {
                    welcome
                }
            }
            .padding(16)
            .pageWidth()
            .animation(still ? nil : .snappy, value: sync.activity?.id)
        }
        .refreshable { if sync.paired { await sync.sync(manual: true); await pair.check() } }
        .background(LHTheme.bg)
        .navigationTitle("Webkonto").navigationBarTitleDisplayMode(.inline)
        .task(id: "\(sync.paired) \(sync.state.lastError ?? "")") { if sync.paired { await pair.check() } }
        .sheet(item: $track) { shown in NavigationStack { TrackDetailView(trackID: shown.id) } }
        .alert("Alles neu laden?", isPresented: $reloading) {
            Button("Abbrechen", role: .cancel) {}
            Button("Neu laden", role: .destructive) { Task { await sync.forceFullSync() } }
        } message: {
            Text("Die Kopie auf diesem iPhone wird gelöscht und neu vom Webkonto geladen. Noch nicht Gesendetes bleibt erhalten.")
        }
        .alert("Gerät trennen?", isPresented: $removing) {
            Button("Abbrechen", role: .cancel) {}
            Button("Trennen", role: .destructive, action: disconnect)
        } message: {
            Text((sync.waiting > 0 ? "\(sync.waiting == 1 ? "1 Änderung ist" : "\(sync.waiting) Änderungen sind") noch nicht gesendet und danach weg. " : "")
                 + "Die Daten aus dem Webkonto verschwinden von diesem iPhone, im Webkonto bleibt alles.")
        }
    }

    private func disconnect() {
        guard canDisconnect else { note = "Beende zuerst die Aufnahme und warte, bis alles übertragen ist."; return }
        do {
            try pair.disconnect(sync)
            note = ""
            if again {
                Task { try? await Task.sleep(for: .seconds(0.7)); pair.open() }
            }
        } catch { note = "Trennen fehlgeschlagen. Warte laufende Übertragungen ab und versuche es noch einmal." }
        again = false
    }

    // MARK: Header

    private var header: some View {
        let standing = sync.standing(pair)
        return VStack(spacing: 16) {
            SyncBridge(flow: flow, tone: color(standing.tone))
            VStack(spacing: 4) {
                Label(standing.title, systemImage: standing.icon).font(.title3.bold()).foregroundStyle(color(standing.tone))
                    .labelStyle(.titleAndIcon).multilineTextAlignment(.center).counting(standing.title)
                TimelineView(.everyMinute) { _ in
                    Text(line(standing)).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            if let activity = sync.activity, activity.steps.count == SyncPhase.allCases.count {
                VStack(spacing: 12) {
                    AnimatedProgressBar(fraction: activity.fraction, state: activity.state)
                    SyncSteps(activity: activity)
                }
                .transition(.opacity)
            }
            if pair.removed {
                action("Neu verbinden", "qrcode.viewfinder") { again = true; removing = true }
            } else {
                action(sync.running ? "Gleicht ab …" : "Jetzt abgleichen", "arrow.triangle.2.circlepath") { if !sync.running { Task { await sync.sync(manual: true) } } }
                    .opacity(sync.running ? 0.55 : 1)
            }
            if standing.title == "Wartet auf WLAN" {
                Button("Einmal über Mobilfunk laden") { Task { await sync.loadNow() } }.font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity)
        .trackerCard()
        .sensoryFeedback(.success, trigger: sync.activity?.state) { _, new in new == .succeeded }
    }

    private func line(_ standing: SyncStanding) -> String {
        if pair.removed { return "Im Browser entfernt. Verbinde dieses iPhone neu, um wieder abzugleichen." }
        if sync.running { return sync.activity?.detail ?? "" }
        if standing.title == "Abgleich im Browser erlauben" { return "Im Browser unter „Geräte verwalten“ den Schalter „App-Abgleich“ einschalten." }
        if standing.tone == .warning, let error = sync.state.lastError { return error }
        guard let last = sync.state.lastSync else { return "Gleich geht es los." }
        return "Zuletzt \(Self.ago(last))"
    }

    private static func ago(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "gerade eben" : date.formatted(.relative(presentation: .named))
    }

    private var flow: SyncBridge.Flow {
        guard sync.running, sync.activity?.state != .paused else { return .none }
        return sync.activity?.activeStep == SyncPhase.pushOutbox.index ? .up : .down
    }

    private func color(_ tone: SyncStanding.Tone) -> Color {
        switch tone {
        case .good: return .green
        case .busy: return LHTheme.sync
        case .waiting: return .orange
        case .warning: return LHTheme.danger
        }
    }

    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Label(title, systemImage: icon).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6) }
            .buttonStyle(.borderedProminent).foregroundStyle(LHTheme.onAccent)
    }

    // MARK: Not connected

    private var welcome: some View {
        VStack(spacing: 20) {
            SyncBridge(flow: .none, tone: .orange)
            if pair.pending {
                Text("Bestätigung im Browser fehlt").font(.title3.bold())
                Text("Deine Anfrage ist gesendet. Bestätige sie im Browser, dann geht es hier von selbst weiter.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                action("Anfrage ansehen", "hourglass") { pair.sheet = true }
            } else {
                Text("Deine Wege überall").font(.title3.bold())
                VStack(alignment: .leading, spacing: 14) {
                    gain("globe.europe.africa.fill", "Auf jedem Bildschirm", "Karte, Statistik und 3D auch im Browser.")
                    gain("icloud.and.arrow.up.fill", "Gesichert", "Strecken und Fotos gehen von selbst in dein Webkonto.")
                    gain("dot.radiowaves.left.and.right", "Live, wenn du willst", "Nur wenn du es bei der Aufnahme einschaltest.")
                }
                action("Mit Webkonto verbinden", "qrcode.viewfinder") { pair.open() }
                Text("Ohne Webkonto bleibt alles auf diesem iPhone.").font(.caption).foregroundStyle(.secondary)
            }
            browser
        }
        .frame(maxWidth: .infinity)
        .trackerCard()
    }

    private func gain(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(LHTheme.accent).frame(width: 32).accessibilityHidden(true)
            Explained(title, text)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var browser: some View {
        if let url = URL(string: WebPairing.origin + "/account.html") {
            Link(destination: url) { Label("Im Browser öffnen", systemImage: "safari") }.font(.subheadline)
        }
    }

    // MARK: Content

    private var tiles: some View {
        let all = sync.state.tracks.count, loaded = all - sync.state.missing(sync.runningRecording).tracks
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            tile("Strecken", "point.topleft.down.to.point.bottomright.curvepath", LHTheme.accent, loaded.formatted(),
                 loaded == all ? "alle geladen" : "von \(all.formatted()) geladen", share: all == 0 ? nil : Double(loaded) / Double(all)) {
                TracksListView { track = Shown(id: $0) }
            }
            tile("Fotos", "photo.fill", .teal, sync.state.photos.count.formatted(), "mit Ort auf der Karte") { PhotoGalleryView(model: model) }
            tile("Privatzonen", "hand.raised.fill", .indigo, sync.state.zones.count.formatted(), "gelten überall") { PrivacyZonesView() }
            tile("Wartet auf Versand", "tray.and.arrow.up.fill", .orange, sync.waiting.formatted(),
                 sync.waiting == 0 ? "alles gesendet" : sync.bulkAllowed ? "geht gleich los" : "Großes erst im WLAN") { OutboxView() }
        }
    }

    private func tile<Page: View>(_ title: String, _ icon: String, _ color: Color, _ value: String, _ text: String, share: Double? = nil,
                                  @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink(destination: page) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon).foregroundStyle(color)
                    Spacer()
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                Text(value).font(.title.bold()).fontDesign(.rounded).monospacedDigit().counting(value)
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                if let share, share < 1 { ProgressView(value: share).tint(color) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .trackerCard()
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value), \(text)")
        .accessibilityAddTraits(.isButton)
    }

    private var history: some View {
        let entries = sync.log.entries
        return VStack(alignment: .leading, spacing: 14) {
            Text("Zuletzt geschehen").font(.headline)
            if entries.isEmpty { Text("Hier steht bald, was geladen und gesendet wurde.").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(entries.prefix(allRuns ? SyncLog.limit : 4)) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: symbol(entry))
                        .foregroundStyle(entry.failed ? Color.orange : entry.quiet ? Color.secondary : LHTheme.sync)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.text).font(.subheadline)
                        Text(entry.time.formatted(.dateTime.day().month().hour().minute())).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if entries.count > 4 {
                Button(allRuns ? "Weniger" : "Alle \(entries.count) zeigen") { withAnimation(still ? nil : .snappy) { allRuns.toggle() } }.font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }

    private func symbol(_ entry: SyncLog.Entry) -> String {
        if entry.failed { return "exclamationmark.circle.fill" }
        if entry.quiet { return "checkmark.circle" }
        return entry.tracks + entry.photos + entry.changes > 0 ? "arrow.down.circle.fill" : "arrow.up.circle.fill"
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $sync.allowCellular) { Explained("Mobilfunk für große Pakete", "Aus: Lange Strecken und Fotos warten auf WLAN.") }
            Divider()
            Button { reloading = true } label: {
                HStack { Explained("Alles neu laden", "Hilft, wenn etwas fehlt. Nicht Gesendetes bleibt."); Spacer(); Image(systemName: "arrow.clockwise.icloud") }
            }
            .foregroundStyle(.primary).disabled(sync.running)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }

    private var device: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Verbindung").font(.headline)
            if let account = pair.device?.account { LabeledContent("Webkonto", value: account) }
            if let label = pair.device?.label { LabeledContent("Dieses Gerät", value: label) }
            browser
            Button("Gerät trennen", role: .destructive) { again = false; removing = true }.disabled(!canDisconnect)
            if !canDisconnect { Text("Geht nach der Aufnahme und wenn alles übertragen ist.").font(.caption).foregroundStyle(.secondary) }
            if !note.isEmpty { Text(note).font(.caption).foregroundStyle(LHTheme.danger) }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }
}

/// Phone and cloud with a line between them. Dots run in the direction of the transfer.
struct SyncBridge: View {
    enum Flow { case none, up, down }
    let flow: Flow
    let tone: Color
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 12) {
            place("iphone")
            TimelineView(.animation(minimumInterval: 1 / 30, paused: flow == .none || still)) { moment in
                Canvas { context, size in draw(context, size, moment.date) }
            }
            .frame(height: 14)
            place("cloud.fill")
        }
        .frame(maxWidth: 300)
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ date: Date) {
        let y = size.height / 2
        var line = Path()
        line.move(to: CGPoint(x: 0, y: y))
        line.addLine(to: CGPoint(x: size.width, y: y))
        let style = StrokeStyle(lineWidth: 3, lineCap: .round, dash: flow == .none ? [] : [1, 8])
        context.stroke(line, with: .color(tone.opacity(0.3)), style: style)
        guard flow != .none else { return }
        let time = still ? 0.5 : date.timeIntervalSinceReferenceDate
        for index in 0..<4 {
            let share = (time * 0.55 + Double(index) / 4).truncatingRemainder(dividingBy: 1)
            let x = size.width * (flow == .up ? share : 1 - share)
            let radius = 2 + 3 * sin(share * .pi)
            let dot = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: dot), with: .color(tone))
        }
    }

    private func place(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 28, weight: .semibold)).foregroundStyle(tone)
            .frame(width: 64, height: 64).background(tone.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
    }
}

/// Steps of a running sync with ticks.
private struct SyncSteps: View {
    let activity: ActivityProgress

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(Array(activity.steps.enumerated()), id: \.offset) { index, title in step(index, title) }
        }
    }

    private func step(_ index: Int, _ title: String) -> some View {
        let done = activity.state == .succeeded || index < activity.activeStep
        let now = !done && index == activity.activeStep
        let icon = done ? "checkmark.circle.fill" : !now ? "circle" : activity.state == .failed ? "exclamationmark.circle.fill" : "circle.dotted"
        let tint = done ? Color.green : now ? LHTheme.sync : Color.secondary.opacity(0.5)
        return VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(tint).contentTransition(.symbolEffect(.replace))
            Text(title).font(.caption2).foregroundStyle(now || done ? Color.primary : Color.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(done ? "fertig" : now ? "läuft" : "offen")")
    }
}
