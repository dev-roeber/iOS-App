import SwiftUI
import CoreLocation
import MapKit

@main
@MainActor
struct TrackerApp: App {
    @StateObject private var model = TrackerModel()
    var body: some Scene {
        WindowGroup { TrackerScreen(model: model).tint(Color(uiColor: .systemGreen)) }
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
                        Label(model.tracking ? "TRACKING AKTIV" : "TRACKING AUS",
                              systemImage: model.tracking ? "location.fill" : "location.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(model.tracking ? Color.green : Color.secondary)
                        Text(model.status).font(.title2.bold())
                        Text(model.liveSince == nil ? "Deine Position bleibt lokal, bis du die Übertragung ausdrücklich bestätigst." : "Live-Versand an LH2GPX Web aktiviert")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button {
                            if model.tracking { model.stop() } else { model.start() }
                        } label: {
                            Label(model.tracking ? "Tracking stoppen" : "Tracking starten",
                                  systemImage: model.tracking ? "stop.fill" : "play.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(model.tracking ? .red : Color(red: 0.1, green: 0.39, blue: 0.26))
                        .disabled(!model.storageReady || model.requestingPermission || model.measuring || model.singleSending)
                        .accessibilityIdentifier("tracking.toggle")
                    }.trackerCard()
                    NavigationLink { WebPairingView() } label: {
                        Label("Mit LH2GPX Web koppeln", systemImage: "qrcode.viewfinder")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    }.trackerCard().accessibilityIdentifier("web.pair")
                    .disabled(model.liveSince != nil || model.singleSending)
                    VStack(alignment: .leading, spacing: 10) {
                        Label("LH2GPX Web", systemImage: "antenna.radiowaves.left.and.right").font(.headline)
                        if let sync = model.lastSync {
                            LabeledContent("Letzte Bestätigung", value: sync.formatted(date: .abbreviated, time: .standard))
                                .font(.subheadline)
                        }
                        Text(model.lastDelivery).font(.caption).foregroundStyle(.secondary)
                        Text(model.liveStatus).font(.subheadline)
                        Button(model.liveSince == nil ? "Live-Versand starten" : "Live-Versand stoppen") {
                            if model.liveSince != nil { model.stopLive() } else { confirmLive = true }
                        }.buttonStyle(.borderedProminent).disabled(!model.tracking || model.measuring || model.singleSending)
                        Text("Im Web Empfang freigeben, dann hier Tracking starten. Die lokale Warteschlange bleibt separat erhalten.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.trackerCard()
                    .confirmationDialog("Neue GPS-Punkte mit Zeit und Höhe an lh2gpx.devroeber.de senden und dort speichern? Bei Verbindungsproblemen wird bis zum Stopp erneut gesendet.",
                                        isPresented: $confirmLive, titleVisibility: .visible) {
                        Button("Live-Versand aktivieren") { model.startLive() }
                        Button("Abbrechen", role: .cancel) {}
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Einzelpunkt", systemImage: "scope").font(.headline)
                        Text(model.liveSince == nil ? model.singleStatus : "Live-Versand übernimmt neue Messungen automatisch.").font(.subheadline).foregroundStyle(.secondary)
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
                        if model.liveSince != nil { Text("Für einen separaten Einzelpunkt nur den Live-Versand stoppen. Die lokale Aufnahme kann weiterlaufen.").font(.caption) }
                    }.frame(maxWidth: .infinity, alignment: .leading).trackerCard()
                    .confirmationDialog("Nur diesen Punkt mit Zeit und Höhe an lh2gpx.devroeber.de senden und dort speichern?", isPresented: $confirmSingle, titleVisibility: .visible) {
                        Button("Einzelpunkt senden") { Task { await model.sendSingle() } }
                        Button("Abbrechen", role: .cancel) {}
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Label("GPS-Intervall", systemImage: "timer").font(.headline)
                        Stepper(value: Binding(get: { model.recordingInterval }, set: { model.setRecordingInterval($0) }), in: 1...300) {
                            Text("\(model.recordingInterval) Sekunden Mindestabstand")
                        }.disabled(model.tracking || model.requestingPermission)
                        Text("Die tatsächliche Messrate hängt von iOS, Bewegung und Signal ab.").font(.caption).foregroundStyle(.secondary)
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
                        DisclosureGroup("Weitere HTTPS-Ziele") {
                        TextField("HTTPS-Zieladresse", text: $endpoint)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        SecureField("Bearer-Token", text: $token)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        Text("Test-API: Ziel und Token werden nicht gespeichert. Maximal 100 Punkte pro Sendevorgang.")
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
                        Text("Hintergrundaufzeichnung nur nach deinem Start. iOS entscheidet, wann GPS-Messungen eintreffen. Nach App-Neustart ist Tracking aus.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Lokalen Puffer löschen", role: .destructive) { confirmDelete = true }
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
            .confirmationDialog("Alle noch nicht bestätigten lokalen Punkte löschen?",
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
            Text("Web-Sync").font(.largeTitle.bold())
            HStack(spacing: 24) {
                VStack(alignment: .leading) {
                    Text(count, format: .number).font(.title2.bold()).monospacedDigit()
                    Text("Bestätigt").font(.caption)
                }
                VStack(alignment: .leading) {
                    Text(waiting, format: .number).font(.title2.bold()).monospacedDigit()
                    Text("Live-Puffer").font(.caption)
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
