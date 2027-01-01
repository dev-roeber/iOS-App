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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusHero

                    if !hints.isEmpty {
                        backgroundCheckCard
                    }

                    recordingControlCard

                    if model.liveSince != nil || model.liveWaiting > 0 {
                        LiveTransferProgressCard(model: model)
                    }

                    if model.tracking || model.acceptedThisSession > 0 {
                        liveMetricsGrid
                    }

                    if !model.modes.sums.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Fortbewegung", systemImage: "figure.walk.motion").font(.headline)
                            ForEach(model.modes.sums, id: \.mode) { ModeRow(mode: $0.mode.rawValue, sum: $0.sum) }
                        }
                        .trackerCard()
                    }

                    profileCard

                    quickActionsCard

                    singlePointCard
                }
                .padding()
                .padding(.bottom, 72)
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

    private var statusHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(model.pausedAt != nil ? "PAUSIERT" : model.tracking ? "AUFNAHME AKTIV" : "BEREIT", systemImage: model.tracking ? "record.circle.fill" : "mountain.2.fill")
                    .font(.caption.bold()).tracking(1.1)
                    .foregroundStyle(model.tracking ? Color.orange : Color.mint)
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(sync.paired ? (sync.running || sync.state.statusLabel != "Abgeglichen" ? Color.yellow : Color.green) : Color.gray).frame(width: 8, height: 8)
                    Text(sync.paired ? (sync.running ? "Abgleich läuft" : sync.state.statusLabel) : "Nicht gekoppelt")
                        .font(.caption.weight(.medium))
                }
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(.white.opacity(0.14), in: Capsule())
            }

            Text(model.status).font(.title2.bold())

            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LHFormat.distance(model.sessionDistanceMetres, miles: sync.usesMiles))
                        .font(.title3.bold()).monospacedDigit()
                    Text("Aktuelle Strecke").font(.caption).opacity(0.85)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.synced, format: .number).font(.title3.bold()).monospacedDigit()
                    Text("Live bestätigt").font(.caption).opacity(0.85)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.liveWaiting + sync.waiting, format: .number).font(.title3.bold()).monospacedDigit()
                    Text("Ausstehend").font(.caption).opacity(0.85)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background(
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.22, blue: 0.17), Color(red: 0.14, green: 0.42, blue: 0.30)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 24)
        )
    }

    private struct Hint: Identifiable {
        let id: String
        let text: String
        var ask: (() -> Void)?
    }

    /// Everything on this iPhone that can interrupt a recording or make it useless.
    private var hints: [Hint] {
        var list: [Hint] = []
        if !model.hasAlwaysPermission {
            let canAsk = model.authStatus == .authorizedWhenInUse || model.authStatus == .notDetermined
            list.append(Hint(id: "Standort „Immer“ fehlt",
                             text: "Nur damit setzt iOS eine Aufnahme fort, nachdem das System die App beendet hat.",
                             ask: canAsk ? { model.requestAlwaysPermission() } : nil))
        }
        if !model.preciseLocation {
            list.append(Hint(id: "Genauer Standort ist aus",
                             text: "Der ungefähre Standort ist mehrere Kilometer ungenau. Es werden keine Punkte gespeichert."))
        }
        if UIApplication.shared.backgroundRefreshStatus != .available {
            list.append(Hint(id: "Hintergrundaktualisierung ist aus",
                             text: "Aufnahmen werden dann erst beim Öffnen der App mit dem Webkonto abgeglichen."))
        }
        if model.notificationsAllowed == false {
            list.append(Hint(id: "Mitteilungen sind aus", text: "Du erfährst nicht, wenn eine Aufnahme unterbrochen wurde."))
        }
        if model.tracking && ProcessInfo.processInfo.isLowPowerModeEnabled {
            list.append(Hint(id: "Stromsparmodus ist an", text: "iOS kann Standorte seltener liefern."))
        }
        return list
    }

    private var backgroundCheckCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Hintergrund-Check", systemImage: "checklist").font(.headline)
            ForEach(hints) { hint in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(hint.id).font(.subheadline.bold())
                        Text(hint.text).font(.caption).foregroundStyle(.secondary)
                        if let ask = hint.ask {
                            Button("Freigabe anfragen", action: ask).buttonStyle(.bordered).controlSize(.small)
                        }
                    }
                }
            }
            Button("iOS-Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.bordered).controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }

    private var recordingControlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                if model.tracking { model.stop() } else { model.start(withLive: sync.paired) }
            } label: {
                Label(model.tracking ? "Aufnahme stoppen" : (sync.paired ? "Aufnahme & Live starten" : "Aufnahme starten"),
                      systemImage: model.tracking ? "stop.fill" : "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(model.tracking ? .red : LHTheme.accent)
            .disabled(!model.storageReady || model.requestingPermission || model.measuring || model.singleSending)
            .accessibilityIdentifier("tracking.toggle")

            if model.tracking {
                Button {
                    if model.pausedAt == nil { model.pause() } else { model.resume() }
                } label: {
                    Label(model.pausedAt == nil ? "Pause" : "Weiter", systemImage: model.pausedAt == nil ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("tracking.pause")
                if model.pausedAt != nil {
                    Text("Während der Pause werden keine Punkte gespeichert. Nach 12 Stunden endet die Aufnahme von selbst.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if sync.paired {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Live-Versand im Hintergrund", systemImage: "antenna.radiowaves.left.and.right")
                            .font(.subheadline.weight(.semibold))
                        Text(model.liveStatus).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(model.liveSince == nil ? "Ein" : "Aus") {
                        if model.liveSince != nil { model.stopLive() } else { confirmLive = true }
                    }
                    .buttonStyle(.bordered)
                    .tint(model.liveSince != nil ? .orange : .green)
                    .disabled(model.measuring || model.singleSending)
                }
            }
        }
        .trackerCard()
    }

    private var liveMetricsGrid: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let elapsed = model.elapsed(at: context.date)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                metricTile("Dauer", value: LHFormat.duration(elapsed), icon: "clock")
                metricTile("In Bewegung", value: LHFormat.duration(model.meter.movingSeconds), icon: "figure.walk")
                metricTile("Punkte", value: "\(model.acceptedThisSession)", icon: "point.topleft.down.to.point.bottomright.curvepath")
                metricTile("Tempo", value: model.lastPoint?.speed.map { LHFormat.speed($0 * 3.6, miles: sync.usesMiles) } ?? "–", icon: "speedometer")
                metricTile("Ø Tempo", value: model.meter.averageSpeed.map { LHFormat.speed($0 * 3.6, miles: sync.usesMiles) } ?? "–", icon: "gauge.with.dots.needle.33percent")
                metricTile("Max. Tempo", value: LHFormat.speed(model.meter.maxSpeed * 3.6, miles: sync.usesMiles), icon: "gauge.with.dots.needle.67percent")
                metricTile("Aufstieg", value: LHFormat.altitude(model.meter.climb.ascent, miles: sync.usesMiles), icon: "arrow.up.right")
                metricTile("Höhe", value: model.lastPoint?.altitude.map { LHFormat.altitude($0, miles: sync.usesMiles) } ?? "–", icon: "mountain.2")
                metricTile("Genauigkeit", value: model.lastPoint.map { "±\(Int($0.horizontalAccuracy.rounded())) m" } ?? "–", icon: "scope")
                metricTile("Letzter Fix", value: model.lastPoint?.recordedAt.formatted(date: .omitted, time: .standard) ?? "–", icon: "checkmark.circle")
            }
        }
    }

    private func metricTile(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }

    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Tracking-Profil", systemImage: "slider.horizontal.3").font(.headline)
            Picker("Tracking-Profil", selection: $model.profile) {
                ForEach(TrackingProfile.allCases) { p in
                    Text(p.title).tag(p)
                }
            }
            .pickerStyle(.menu)
            if model.profile == .individual {
                Stepper("Abstand: \(model.recordingInterval) s", value: Binding(
                    get: { model.recordingInterval }, set: { model.setRecordingInterval($0) }
                ), in: 1...300)
                .disabled(model.tracking)
            }
            if model.resting {
                Label("Stillstand: GPS ist gedrosselt und misst bei Bewegung wieder genau.", systemImage: "leaf.fill")
                    .font(.caption).foregroundStyle(.green)
            }
            Text("Alle \(model.recordingInterval) s · Live alle \(model.profile.liveUploadSeconds) s · im Stand mindestens alle 2 min")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
    }

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Foto am aktuellen Ort", systemImage: "camera.fill").font(.headline)
            Text("Das Foto wird auf 1600 px verkleinert, mit GPS-Ort versehen und per Sync an die Web-Karte gesendet.")
                .font(.caption).foregroundStyle(.secondary)
            Button {
                showCamera = true
            } label: {
                Label(sync.paired ? "Foto jetzt aufnehmen" : "Zuerst unter „Konto“ koppeln", systemImage: "camera")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera) || !sync.paired)
            if let note = photoFeedback {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .trackerCard()
    }

    private var singlePointCard: some View {
        DisclosureGroup("Einzelnen Standort messen & senden", isExpanded: $showSingleTools) {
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
