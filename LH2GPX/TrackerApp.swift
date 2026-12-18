import SwiftUI
import CoreLocation
import MapKit

@main
@MainActor
struct TrackerApp: App {
    @StateObject private var model = TrackerModel()
    @StateObject private var sync = SyncModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            TrackerScreen(model: model).tint(Color(uiColor: .systemGreen))
                .environmentObject(sync)
                .onAppear { sync.attach(model) }
        }
        .onChange(of: phase) { _, now in
            if now == .active { Task { await sync.sync() } }
            if now == .background { sync.scheduleBackground() }
        }
        .backgroundTask(.appRefresh(SyncModel.taskID)) {
            await sync.sync()
            await sync.scheduleBackground()
        }
    }
}

@MainActor
struct TrackerScreen: View {
    @ObservedObject var model: TrackerModel
    @State private var endpoint = ""
    @State private var token = ""
    @State private var confirmDelete = false
    @Environment(\.colorScheme) private var scheme
    @State private var confirmSingle = false
    @State private var confirmLive = false
    @State private var confirmSend = false
    @State private var mapPoint: GPSPoint?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    TrailHeader(count: model.synced, waiting: model.liveWaiting)
                    VStack(alignment: .leading, spacing: 12) {
                        Label(model.tracking ? "AUFNAHME LÄUFT" : "AUFNAHME AUS",
                              systemImage: model.tracking ? "location.fill" : "location.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(model.tracking ? Color.green : Color.secondary)
                        Text(model.status).font(.title2.bold())
                        Text(model.liveSince == nil ? "Du entscheidest, wann du Standorte sendest." : "Neue Standorte werden an dein Webkonto gesendet.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button {
                            if model.tracking { model.stop() } else { model.start() }
                        } label: {
                            Label(model.tracking ? "Aufnahme stoppen" : "Aufnahme starten",
                                  systemImage: model.tracking ? "stop.fill" : "play.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(model.tracking ? .red : Color(red: 0.1, green: 0.39, blue: 0.26))
                        .disabled(!model.storageReady || model.requestingPermission || model.measuring || model.singleSending)
                        .accessibilityIdentifier("tracking.toggle")
                    }.trackerCard()
                    NavigationLink { WebPairingView() } label: {
                        Label("Mit der Website verbinden", systemImage: "qrcode.viewfinder")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    }.trackerCard().accessibilityIdentifier("web.pair")
                    NavigationLink { SyncScreen() } label: {
                        Label("Webkonto-Abgleich", systemImage: "arrow.triangle.2.circlepath")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    }.trackerCard().accessibilityIdentifier("web.sync")
                    .disabled(model.liveSince != nil || model.singleSending)
                    VStack(alignment: .leading, spacing: 10) {
                        Label("LH2GPX Web", systemImage: "antenna.radiowaves.left.and.right").font(.headline)
                        if let sync = model.lastSync {
                            LabeledContent("Letzte Bestätigung", value: sync.formatted(date: .abbreviated, time: .standard))
                                .font(.subheadline)
                        }
                        Text(model.lastDelivery).font(.caption).foregroundStyle(.secondary)
                        Text(model.liveStatus).font(.subheadline)
                        Button(model.liveSince == nil ? "Live senden" : "Senden stoppen") {
                            if model.liveSince != nil { model.stopLive() } else { confirmLive = true }
                        }.buttonStyle(.borderedProminent).disabled(!model.tracking || model.measuring || model.singleSending)
                        Text("Erlaube den Empfang auf der Website. Starte dann hier die Aufnahme und tippe auf „Live senden“. Alte Punkte bleiben auf dem iPhone.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.trackerCard()
                    .confirmationDialog("Neue Standorte mit Uhrzeit und Höhe in deinem LH2GPX-Konto speichern? Bei Verbindungsproblemen versucht die App es bis zum Stopp erneut.",
                                        isPresented: $confirmLive, titleVisibility: .visible) {
                        Button("Live senden") { model.startLive() }
                        Button("Abbrechen", role: .cancel) {}
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Einzelner Standort", systemImage: "scope").font(.headline)
                        Text(model.liveSince == nil ? model.singleStatus : "Die App sendet neue Standorte automatisch.").font(.subheadline).foregroundStyle(.secondary)
                        if let fix = model.singlePoint {
                            Text(String(format: "%.5f   %.5f", fix.latitude, fix.longitude))
                                .font(.system(.title3, design: .rounded).bold()).monospacedDigit().privacySensitive()
                            Label("± \(Int(fix.horizontalAccuracy)) m · " + fix.recordedAt.formatted(date: .omitted, time: .standard), systemImage: "clock")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Auf Karte prüfen") { mapPoint = fix }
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
                        }.disabled(model.measuring || model.singleSending || model.liveSince != nil || model.requestingPermission)
                        if model.liveSince != nil { Text("Tippe auf „Senden stoppen“, um einen einzelnen Standort zu messen. Die Aufnahme läuft weiter.").font(.caption) }
                    }.frame(maxWidth: .infinity, alignment: .leading).trackerCard()
                    .confirmationDialog("Diesen Standort mit Uhrzeit und Höhe in deinem LH2GPX-Konto speichern?", isPresented: $confirmSingle, titleVisibility: .visible) {
                        Button("Standort senden") { Task { await model.sendSingle() } }
                        Button("Abbrechen", role: .cancel) {}
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Abstand zwischen Messungen", systemImage: "timer").font(.headline)
                        Stepper(value: Binding(get: { model.recordingInterval }, set: { model.setRecordingInterval($0) }), in: 1...300) {
                            Text("\(model.recordingInterval) Sekunden Mindestabstand")
                        }.disabled(model.tracking || model.requestingPermission)
                        Text("Je nach Bewegung und GPS-Empfang kann es länger dauern.").font(.caption).foregroundStyle(.secondary)
                    }.trackerCard()
                    HStack(spacing: 12) {
                        metric("PUNKTE", value: "\(model.acceptedThisSession)", icon: "location.circle")
                        metric("LOKAL", value: "\(model.pending)", icon: "tray")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Letzter GPS-Punkt", systemImage: "scope").font(.headline)
                        if let point = model.lastPoint {
                            Text("\(point.latitude.formatted(.number.precision(.fractionLength(5)))) / \(point.longitude.formatted(.number.precision(.fractionLength(5))))")
                                .font(.system(.body, design: .monospaced))
                            Text("Genauigkeit ±\(point.horizontalAccuracy.formatted(.number.precision(.fractionLength(0)))) m")
                            if let speed = point.speed { Text("\((speed * 3.6).formatted(.number.precision(.fractionLength(1)))) km/h") }
                            if let altitude = point.altitude { Text("\(altitude.formatted(.number.precision(.fractionLength(0)))) m Höhe") }
                            Text(point.recordedAt.formatted(date: .abbreviated, time: .standard))
                            Button { mapPoint = point } label: { Label("Auf Apple Karten anzeigen", systemImage: "map") }
                        } else {
                            Text("Noch keine Messung in dieser Sitzung.").foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).trackerCard()
                    VStack(alignment: .leading, spacing: 12) {
                        DisclosureGroup("An einen anderen Server senden") {
                        TextField("HTTPS-Zieladresse", text: $endpoint)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        SecureField("Bearer-Token", text: $token)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        Text("Nur für eigene Server. Du kannst bis zu 100 Punkte auf einmal senden. Die App merkt sich Adresse und Zugangsschlüssel nicht.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button {
                            confirmSend = true
                        } label: {
                            Label(model.sending ? "Übertragung läuft" : "Punkte senden", systemImage: "paperplane")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.sending || model.pending == 0 || endpoint.isEmpty || token.isEmpty)
                        Text(model.transferStatus).font(.footnote).foregroundStyle(.secondary)
                        }
                    }.trackerCard()
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Datenschutz", systemImage: "lock.shield").font(.headline)
                        Text("Nach dem Start kann die Aufnahme im Hintergrund weiterlaufen. Wenn du die App neu öffnest, prüfe, ob die Aufnahme läuft.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Punkte auf dem iPhone löschen", role: .destructive) { confirmDelete = true }
                            .disabled(model.measuring || model.singleSending || model.tracking || model.sending || model.pending == 0)
                    }.frame(maxWidth: .infinity, alignment: .leading).trackerCard()
                }.padding()
            }
            .background(scheme == .dark ? Color(red: 0.055, green: 0.09, blue: 0.07) : Color(red: 0.97, green: 0.95, blue: 0.90))
            .navigationTitle("LH2GPX Tracker").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $mapPoint) { point in
                TrackerMap(point: point)
            }
            .confirmationDialog("GPS-Daten an die eingegebene Adresse übermitteln?",
                isPresented: $confirmSend, titleVisibility: .visible) {
                Button("Bis zu 100 Punkte senden") {
                    let target = endpoint, credential = token
                    Task { await model.send(endpoint: target, token: credential) }
                }
                Button("Abbrechen", role: .cancel) {}
            }
            .confirmationDialog("Alle Punkte aus der Liste auf diesem iPhone löschen? Die Daten im Webkonto bleiben erhalten.",
                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Unwiderruflich löschen", role: .destructive) { model.clear() }
                Button("Abbrechen", role: .cancel) {}
            }
        }
    }
    private func metric(_ title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.largeTitle, design: .rounded).bold()).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading).trackerCard()
    }
}

private extension View {
    func trackerCard() -> some View {
        padding(18).background(Color(uiColor: .secondarySystemGroupedBackground),
                               in: RoundedRectangle(cornerRadius: 22))
    }
}

private struct TrackerMap: View {
    let point: GPSPoint
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        NavigationStack {
            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)))) {
                Marker("Letzte Messung", coordinate: coordinate)
            }
            .mapControls { MapCompass(); MapScaleView() }
            .navigationTitle("Apple Karten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
    }
}

private struct TrailHeader: View {
    let count: Int
    let waiting: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("LH2GPX  /  TRACKER", systemImage: "mountain.2.fill")
                .font(.caption.bold()).tracking(1.3).foregroundStyle(Color.mint)
            Text("Meine Standorte").font(.largeTitle.bold())
            HStack(spacing: 24) {
                VStack(alignment: .leading) {
                    Text(count, format: .number).font(.title2.bold()).monospacedDigit()
                    Text("Bestätigt").font(.caption)
                }
                VStack(alignment: .leading) {
                    Text(waiting, format: .number).font(.title2.bold()).monospacedDigit()
                    Text("Warten auf Versand").font(.caption)
                }
            }
            Text("Seit App-Start").font(.caption).opacity(0.85)
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.06, green: 0.22, blue: 0.17), Color(red: 0.16, green: 0.45, blue: 0.33)], startPoint: .leading, endPoint: .trailing)
                Canvas { context, size in
                    let w = size.width, h = size.height
                    context.fill(Path(ellipseIn: CGRect(x: w - 80, y: 29, width: 40, height: 40)), with: .color(Color.orange.opacity(0.85)))
                    for i in 0..<3 {
                        let shift = CGFloat(i) * 31
                        var path = Path()
                        path.move(to: CGPoint(x: w * 0.34, y: h))
                        path.addLine(to: CGPoint(x: w * 0.65, y: 76 + shift))
                        path.addLine(to: CGPoint(x: w * 0.74, y: 96 + shift))
                        path.addLine(to: CGPoint(x: w * 0.89, y: 49 + shift))
                        path.addLine(to: CGPoint(x: w, y: 80 + shift))
                        path.addLine(to: CGPoint(x: w, y: h))
                        path.closeSubpath()
                        context.fill(path, with: .color([Color.mint.opacity(0.35), Color.teal.opacity(0.56), Color.black.opacity(0.28)][i]))
                    }
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius: 26))
    }
}
