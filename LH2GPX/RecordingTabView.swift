import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Tab 1: Clean, focused live recording & quick photo capture dashboard.
@MainActor
struct RecordingTabView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel

    @State private var confirmLive = false
    @State private var confirmSingle = false
    @State private var showCamera = false
    @State private var photoFeedback: String?
    @State private var showSingleTools = false
    @Environment(\.accessibilityReduceMotion) private var still
    @ObservedObject private var pair = PairLink.shared
    var openAccount: () -> Void = {}
    var showMap: () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    hero
                    CardColumns {
                        checkCard
                        if model.tracking || model.sessionStart != nil { LiveMapCard(model: model, showMap: showMap) }
                        if model.liveSince != nil || model.liveWaiting > 0 { LiveTransferProgressCard(model: model) }
                        if model.tracking || model.acceptedThisSession > 0 { metrics }
                        profileCard
                        if sync.paired { liveCard }
                        if !model.modes.sums.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Label("Fortbewegung", systemImage: "figure.walk.motion").font(.headline)
                                ForEach(model.modes.sums, id: \.mode) { ModeRow(mode: $0.mode.rawValue, sum: $0.sum) }
                            }
                            .trackerCard()
                        }
                        photoCard
                        singlePointCard
                    }
                }
                .pageWidth()
                .padding()
                .padding(.bottom, 72)
                .animation(still ? nil : .smooth, value: model.tracking)
            }
            .background(LHTheme.bg)
            .navigationTitle("Aufnahme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { NoticeBell() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await sync.sync(manual: true) }
                    } label: {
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
            .sensoryFeedback(trigger: model.tracking) { _, now in now ? .start : .stop }
            .sensoryFeedback(.impact, trigger: model.pausedAt)
            .sheet(isPresented: $showCamera) {
                CameraPicker { image, raw in
                    Task {
                        let res = await sync.addPhoto(image: image, rawData: raw, fallbackPoint: model.lastPoint)
                        photoFeedback = res.note
                    }
                }
                .ignoresSafeArea()
            }
            .confirmationDialog(
                "Live-Standorte automatisch im Hintergrund an dein LH2GPX-Webkonto senden?",
                isPresented: $confirmLive,
                titleVisibility: .visible
            ) {
                Button("Live senden aktivieren") {
                    if model.tracking { model.startLive() } else { model.start(withLive: true) }
                }
                Button("Abbrechen", role: .cancel) {}
            }
            .confirmationDialog(
                "Diesen einzelnen Standort jetzt in deinem LH2GPX-Konto speichern?",
                isPresented: $confirmSingle,
                titleVisibility: .visible
            ) {
                Button("Standort senden") { Task { await model.sendSingle() } }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }

    // MARK: Hero: state, values and the big button

    /// State of the Webkonto, opens its page.
    private var accountSign: some View {
        let standing = sync.standing(pair)
        return HStack(spacing: 6) {
            Circle().fill(sync.paired && standing.tone == .good ? Color.green : sync.paired || pair.pending ? Color.yellow : Color.gray).frame(width: 8, height: 8)
            Text(sync.paired || pair.pending ? standing.title : "Nur auf diesem Gerät")
                .font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            Image(systemName: "chevron.forward").font(.caption2.weight(.bold)).opacity(0.6)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(.white.opacity(0.14), in: Capsule())
        .contentShape(Capsule())
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(model.pausedAt != nil ? "Pausiert" : model.tracking ? "Aufnahme läuft" : "Bereit",
                      systemImage: model.pausedAt != nil ? "pause.circle.fill" : model.tracking ? "record.circle.fill" : "mountain.2.fill")
                    .font(.subheadline.bold())
                    .symbolEffect(.pulse, isActive: model.tracking && model.pausedAt == nil && !still)
                    .foregroundStyle(model.tracking ? Color.orange : Color.mint)
                Spacer()
                Button(action: openAccount) { accountSign }
                    .buttonStyle(PressableStyle())
                    .accessibilityHint("Öffnet die Seite Webkonto")
            }
            if model.tracking {
                TimelineView(.periodic(from: .now, by: 1)) { moment in
                    Text(LHFormat.clock(model.elapsed(at: moment.date)))
                        .font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .counting(Int(model.elapsed(at: moment.date)))
                        .accessibilityLabel("Dauer \(LHFormat.duration(model.elapsed(at: moment.date)))")
                }
                HStack {
                    heroValue("Strecke", LHFormat.longDistance(model.sessionDistanceMetres, miles: sync.usesMiles))
                    heroValue("Tempo", model.pausedAt == nil ? model.currentSpeed.map { LHFormat.speed($0 * 3.6, miles: sync.usesMiles) } ?? "–" : "–")
                    heroValue("Höhe", model.lastPoint?.altitude.map { LHFormat.altitude($0, miles: sync.usesMiles) } ?? "–")
                }
                if model.standing, model.pausedAt == nil, model.lastPoint != nil {
                    Label("Du stehst. Weiter geht es, sobald du losgehst.", systemImage: "figure.stand").font(.caption).opacity(0.85)
                } else if model.status != "Aufnahme läuft", model.status != "Pausiert", model.status != "Aufnahme & Live aktiv" {
                    Text(model.status).font(.caption).opacity(0.85)
                }
                HStack(spacing: 12) {
                    Button { if model.pausedAt == nil { model.pause() } else { model.resume() } } label: {
                        heroButton(model.pausedAt == nil ? "Pause" : "Weiter", model.pausedAt == nil ? "pause.fill" : "play.fill", .white.opacity(0.18), .white)
                    }
                    .accessibilityIdentifier("tracking.pause")
                    toggle
                }
                if model.pausedAt != nil {
                    Text("Es werden keine Punkte gespeichert. Nach 12 Stunden endet die Aufnahme von selbst.").font(.caption).opacity(0.85)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.status == "Bereit" ? "Wohin geht es heute?" : model.status).font(.title2.bold())
                    Text(sync.paired ? "Zeichnet deinen Weg auf und sendet ihn live in dein Webkonto." : "Zeichnet deinen Weg auf, auch bei gesperrtem iPhone.")
                        .font(.subheadline).opacity(0.85)
                }
                toggle
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.05, green: 0.19, blue: 0.16), Color(red: 0.13, green: 0.41, blue: 0.29)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Ridges()
            }
            .clipShape(RoundedRectangle(cornerRadius: 28))
        }
    }

    private var toggle: some View {
        Button {
            if model.tracking { model.stop() } else { model.start(withLive: sync.paired) }
        } label: {
            heroButton(model.tracking ? "Stopp" : sync.paired ? "Aufnahme & Live starten" : "Aufnahme starten", model.tracking ? "stop.fill" : "play.fill",
                       model.tracking ? Color(red: 0.80, green: 0.18, blue: 0.14) : Color(red: 0.56, green: 0.88, blue: 0.66),
                       model.tracking ? .white : Color(red: 0.03, green: 0.12, blue: 0.08))
        }
        .disabled(!model.storageReady || model.requestingPermission || model.measuring || model.singleSending)
        .accessibilityIdentifier("tracking.toggle")
    }

    private func heroButton(_ title: String, _ icon: String, _ color: Color, _ ink: Color) -> some View {
        Label(title, systemImage: icon).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity).frame(height: 54)
            .foregroundStyle(ink)
            .background(color, in: Capsule())
            .contentShape(Capsule())
    }

    private func heroValue(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).counting(value)
            Text(title).font(.caption).opacity(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Cards

    /// Only while something is missing.
    @ViewBuilder
    private var checkCard: some View {
        let items = BackgroundCheck.items(model)
        if items.contains(where: { !$0.ready }) {
            NavigationLink { BackgroundCheckView(model: model) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.shield.fill").font(.title2).foregroundStyle(.orange)
                    Explained("Hintergrund-Check: \(BackgroundCheck.summary(items))", items.filter { !$0.ready }.map(\.id).joined(separator: ", "))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
                .trackerCard()
            }
            .buttonStyle(PressableStyle())
        }
    }

    private var metrics: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            metricTile("In Bewegung", value: LHFormat.duration(model.meter.movingSeconds), icon: "figure.walk")
            metricTile("Aufstieg", value: LHFormat.altitude(model.meter.climb.ascent, miles: sync.usesMiles), icon: "arrow.up.right")
            metricTile("Ø Tempo", value: model.meter.averageSpeed.map { LHFormat.speed($0 * 3.6, miles: sync.usesMiles) } ?? "–", icon: "gauge.with.dots.needle.33percent")
            metricTile("Max. Tempo", value: LHFormat.speed(model.meter.maxSpeed * 3.6, miles: sync.usesMiles), icon: "gauge.with.dots.needle.67percent")
            metricTile("Genauigkeit", value: model.lastPoint.map { "±\(Int($0.horizontalAccuracy.rounded())) m" } ?? "–", icon: "scope")
            metricTile("Punkte", value: model.acceptedThisSession.formatted(), icon: "point.topleft.down.to.point.bottomright.curvepath")
        }
    }

    private func metricTile(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75).counting(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
        .accessibilityElement(children: .combine)
    }

    private var profileCard: some View {
        NavigationLink { ProfileListView(model: model) } label: {
            HStack(spacing: 14) {
                Image(systemName: model.profile.icon).font(.title3).foregroundStyle(LHTheme.accent).frame(width: 30)
                Explained("Profil: \(model.profile.title)",
                          model.resting ? "Du stehst gerade: GPS ist gedrosselt und wird bei Bewegung wieder genau."
                          : model.profile == .individual ? "Alle \(model.recordingInterval) s." : model.profile.explanation)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
            .trackerCard()
        }
        .buttonStyle(PressableStyle())
    }

    private var liveCard: some View {
        Toggle(isOn: Binding(get: { model.liveSince != nil }, set: { if $0 { confirmLive = true } else { model.stopLive() } })) {
            Explained("Live senden", model.liveSince == nil ? "Dein Weg erscheint beim Gehen in deinem Webkonto." : model.liveStatus)
        }
        .disabled(model.measuring || model.singleSending)
        .trackerCard()
    }

    private var photoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { showCamera = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "camera.fill").font(.title3).foregroundStyle(LHTheme.accent).frame(width: 30)
                    Explained("Foto aufnehmen", sync.paired ? "Erscheint auf deiner Karte, genau an diesem Ort." : "Verbinde zuerst unter „Konto“ dein Webkonto.")
                    Spacer(minLength: 4)
                }
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera) || !sync.paired)
            if let note = photoFeedback { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }

    private var singlePointCard: some View {
        DisclosureGroup("Nur diesen Ort senden", isExpanded: $showSingleTools) {
            VStack(alignment: .leading, spacing: 10) {
                Text(model.liveSince == nil ? model.singleStatus : "Während Live-Senden aktiv ist, werden Punkte automatisch gesendet.")
                    .font(.caption).foregroundStyle(.secondary)
                if let fix = model.singlePoint {
                    Text(String(format: "%.5f, %.5f (±%d m)", fix.latitude, fix.longitude, Int(fix.horizontalAccuracy)))
                        .font(.subheadline.monospacedDigit()).privacySensitive()
                }
                HStack {
                    Button { model.measure() } label: {
                        Label(model.measuring ? "Suche …" : "Messen", systemImage: "location")
                    }.buttonStyle(.bordered)
                    if model.singlePoint != nil && !model.singleSent {
                        Button { confirmSingle = true } label: {
                            Label("Senden", systemImage: "paperplane.fill")
                        }.buttonStyle(.borderedProminent)
                    }
                }
                .disabled(model.measuring || model.singleSending || model.liveSince != nil || model.requestingPermission)
            }
            .padding(.top, 8)
        }
        .trackerCard()
    }
}

/// The way so far; a tap opens the large map.
private struct LiveMapCard: View {
    let model: TrackerModel
    let showMap: () -> Void
    @StateObject private var route = LiveRoute()
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera, interactionModes: []) {
            ForEach(Array(route.lines.enumerated()), id: \.offset) { _, line in
                MapPolyline(coordinates: line).stroke(Color.orange, lineWidth: 5)
            }
            if let here = route.lines.last?.last {
                Annotation("", coordinate: here) {
                    Circle().fill(.orange).stroke(.white, lineWidth: 3).frame(width: 18, height: 18)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted))
        .allowsHitTesting(false)
        .frame(height: 210)
        .clipShape(RoundedRectangle(cornerRadius: LHTheme.Radius.card))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.subheadline.weight(.semibold))
                .frame(width: 36, height: 36).glass(Circle()).padding(10)
        }
        .overlay { if route.lines.isEmpty { Text("Dein Weg erscheint hier.").font(.subheadline.weight(.semibold)).padding(10).glass(Capsule()) } }
        .contentShape(Rectangle())
        .onTapGesture(perform: showMap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Karte mit dem bisherigen Weg")
        .accessibilityAddTraits(.isButton)
        .following(route, of: model)
    }
}
