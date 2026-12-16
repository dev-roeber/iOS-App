import SwiftUI
import LH2GPXCore
import LocalAuthentication

nonisolated struct ExportPolicy: Codable, Equatable, Sendable {
    var zones: [PrivacyZone] = []
    var endpoints = 0
    var active: Bool { endpoints != 0 || !zones.isEmpty }
    private static let key = "privacy.configured"
    private static var file: URL { URL.applicationSupportDirectory.appending(path: "ExportPrivacy.json") }

    static func load() throws -> Self {
        if AppSettings.uiTestMode { return Self() }
        if !UserDefaults.standard.bool(forKey: key), !FileManager.default.fileExists(atPath: file.path) {
            return Self()
        }
        let policy = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        guard policy.zones.allSatisfy(\.valid), [0,100,200,500,1000].contains(policy.endpoints) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return policy
    }

    func save() throws {
        var url = Self.file
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: [.atomic, .completeFileProtection])
        UserDefaults.standard.set(true, forKey: Self.key)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}

struct PrivacySettings: View {
    @AppStorage("privacy.lock") private var lock = false
    @State private var policy = ExportPolicy()
    @State private var ready = false
    @State private var failed = false
    @State private var authenticating = false
    @State private var lat = ""
    @State private var lon = ""
    @State private var radius = 200

    private var zone: PrivacyZone? {
        guard let a = Double(lat.replacingOccurrences(of: ",", with: ".")),
              let b = Double(lon.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let value = PrivacyZone(latitude: a, longitude: b, radius: Double(radius))
        return value.valid ? value : nil
    }

    var body: some View {
        Form {
            Section("Datenverarbeitung") {
                Text("Standortverlauf und Aufnahmen bleiben in deiner lokalen Datenbank; optional synchronisiert iCloud die Daten in deinem privaten Container.")
                Text("Apple Karten und WeatherKit erhalten die für Karten, Ortsnamen und Wetter nötigen Ortsdaten. Höhenkacheln werden bei einem externen Kartenanbieter geladen.")
                Text("Fotos werden aus der freigegebenen Mediathek gelesen. Bei aktivem Spotlight sind ausgewählte Daten auch außerhalb der App auffindbar.")
                Text("Externe KI-Anbieter erhalten nur nach der dafür vorgesehenen Freigabe den angezeigten Anfrageinhalt. Schlüssel bleiben im Geräteschlüsselbund. Prüfe den gewählten Anbieter und seine Datenschutzbedingungen.")
                Text("GPX-Export kann genaue Koordinaten enthalten. Kontrolliere die Privatzonen und die Vorschau vor dem Teilen.")
            }.font(.subheadline)
            Section {
                Toggle("App-Sperre", isOn: Binding(get: { lock }, set: changeLock))
                    .accessibilityIdentifier("privacy.lock")
                    .disabled(authenticating)
                Button("Jetzt ausblenden") {
                    NotificationCenter.default.post(name: Notification.Name("LH2GPX.hideNow"), object: nil)
                }
            } footer: {
                Text("Die Sperre schützt die App-Ansicht. Siri und Spotlight bleiben separat verfügbar.")
            }
            if ready {
                Section {
                    Picker("Start und Ziel schützen", selection: Binding(get: { policy.endpoints }, set: { value in
                        var next = policy
                        next.endpoints = value
                        save(next)
                    })) {
                        Text("Aus").tag(0)
                        ForEach([100,200,500,1000], id: \.self) { Text("\($0) m").tag($0) }
                    }
                } footer: {
                    Text("Bei aktivem Schutz entfallen im GPX auch Orte, Namen, Zeiten und Höhen. Andere Koordinaten bleiben sichtbar.")
                }
                Section("Privatzonen für GPX") {
                    ForEach(policy.zones.indices, id: \.self) { i in
                        let z = policy.zones[i]
                        Text(verbatim: "\(z.latitude), \(z.longitude) · \(Int(z.radius)) m")
                    }.onDelete { offsets in
                        var next = policy
                        next.zones.remove(atOffsets: offsets)
                        save(next)
                    }
                    TextField("Breitengrad", text: $lat).keyboardType(.numbersAndPunctuation)
                    TextField("Längengrad", text: $lon).keyboardType(.numbersAndPunctuation)
                    Stepper("Radius \(radius) m", value: $radius, in: 25...10000, step: 25)
                    Button("Zone hinzufügen") {
                        guard let zone else { return }
                        var next = policy
                        next.zones.append(zone)
                        save(next)
                        lat = ""
                        lon = ""
                    }.disabled(zone == nil)
                }
            }
        }
        .navigationTitle("Privatsphäre")
        .onAppear { reload() }
        .alert("Datenschutzeinstellungen nicht verfügbar", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func changeLock(_ value: Bool) {
        authenticating = true
        Task {
            defer { authenticating = false }
            let reason = String(localized: "App-Sperre ändern")
            if (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true {
                lock = value
            } else { failed = true }
        }
    }

    private func reload() {
        do { policy = try ExportPolicy.load(); ready = true }
        catch { ready = false; failed = true }
    }

    private func save(_ next: ExportPolicy) {
        do { try next.save(); policy = next }
        catch { reload(); failed = true }
    }
}
