import SwiftUI
import CoreLocation

@main
struct TrackerApp: App {
    @StateObject private var model = TrackerModel()
    var body: some Scene {
        WindowGroup { TrackerScreen(model: model) }
    }
}

struct TrackerScreen: View {
    @ObservedObject var model: TrackerModel
    @State private var endpoint = ""
    @State private var token = ""
    @State private var confirmDelete = false
    @State private var confirmSend = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(model.tracking ? "TRACKING AKTIV" : "TRACKING AUS",
                              systemImage: model.tracking ? "location.fill" : "location.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(model.tracking ? Color.green : Color.secondary)
                        Text(model.status).font(.title2.bold())
                        Text("Deine Position bleibt lokal, bis du die Übertragung ausdrücklich bestätigst.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button {
                            if model.tracking { model.stop() } else { model.start() }
                        } label: {
                            Label(model.tracking ? "Tracking stoppen" : "Tracking starten",
                                  systemImage: model.tracking ? "stop.fill" : "play.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(model.tracking ? .red : .blue)
                        .disabled(!model.storageReady || model.requestingPermission)
                        .accessibilityIdentifier("tracking.toggle")
                    }.trackerCard()
                    HStack(spacing: 12) {
                        metric("PUNKTE", value: "\(model.acceptedThisSession)", icon: "location.circle")
                        metric("OFFEN", value: "\(model.pending)", icon: "tray")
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
                        } else {
                            Text("Noch keine Messung in dieser Sitzung.").foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).trackerCard()
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Datenübermittlung", systemImage: "arrow.up.circle").font(.headline)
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
                    }.trackerCard()
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Datenschutz", systemImage: "lock.shield").font(.headline)
                        Text("Hintergrundaufzeichnung nur nach deinem Start. iOS entscheidet, wann GPS-Messungen eintreffen. Nach App-Neustart ist Tracking aus.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Lokalen Puffer löschen", role: .destructive) { confirmDelete = true }
                            .disabled(model.tracking || model.sending || model.pending == 0)
                    }.frame(maxWidth: .infinity, alignment: .leading).trackerCard()
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("GPS Tracker")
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
