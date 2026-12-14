#if canImport(SwiftUI)
import SwiftUI
#if os(iOS)
import LocalAuthentication
import UIKit
#endif

@MainActor
final class PrivacySettings: ObservableObject {
    static let shared = PrivacySettings()
    @Published private(set) var policy: ExportPrivacy?
    @Published var saveFailed = false
    private let expected = "privacy.policy.exists.v1"

    private var url: URL {
        get throws {
            try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                        appropriateFor: nil, create: true)
                .appendingPathComponent("Privacy", isDirectory: true)
                .appendingPathComponent("zones.json")
        }
    }

    private init() { reload() }

    // Missing or inaccessible configured policy must never become raw export.
    func reload() {
        do {
            let file = try url
            if !FileManager.default.fileExists(atPath: file.path),
               !UserDefaults.standard.bool(forKey: expected) {
                policy = ExportPrivacy()
            } else {
                policy = try PrivacyFile.read(from: file)
            }
        } catch { policy = nil }
    }

    func save(_ value: ExportPrivacy) {
        do {
            try PrivacyFile.write(value, to: url)
            UserDefaults.standard.set(true, forKey: expected)
            policy = value
        } catch { saveFailed = true }
    }
}

struct PrivacyOptionsView: View {
    let german: Bool
    @ObservedObject private var settings = PrivacySettings.shared
    @AppStorage("privacy.lock") private var locked = false
    @AppStorage("privacy.hideNames") private var hideNames = false
    @AppStorage("privacy.hideCoordinates") private var hideCoordinates = false
    @State private var latitude = ""
    @State private var longitude = ""
    @State private var radius = 200.0
    @State private var authFailed = false
    @State private var authenticating = false
    @Environment(\.scenePhase) private var phase

    private func tr(_ de: String, _ en: String) -> String { german ? de : en }

    private var draft: PrivacyZone? {
        guard let lat = Double(latitude.replacingOccurrences(of: ",", with: ".")),
              let lon = Double(longitude.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let zone = PrivacyZone(latitude: lat, longitude: lon, radius: radius)
        return zone.valid ? zone : nil
    }

    var body: some View {
        Group {
            Section {
                #if os(iOS)
                Toggle(tr("App mit Face ID oder Gerätecode sperren", "Lock with biometrics or passcode"),
                       isOn: Binding(get: { locked }, set: changeLock))
                    .disabled(authenticating)
                    .accessibilityIdentifier("privacy.lock")
                Button(tr("Jetzt verdecken", "Hide now")) {
                    NotificationCenter.default.post(name: Notification.Name("LH2GPX.hideNow"), object: nil)
                }
                if authFailed {
                    Text(tr("Geräteauthentifizierung fehlgeschlagen.", "Device authentication failed."))
                }
                #endif
                Toggle(tr("Besuchsnamen ausblenden", "Hide visit names"), isOn: $hideNames)
                    .accessibilityIdentifier("privacy.names")
                Toggle(tr("Koordinatenfelder verdecken", "Mask coordinate fields"), isOn: $hideCoordinates)
                    .accessibilityIdentifier("privacy.coordinates")
            } footer: {
                Text(tr("Karten und Kartenbeschriftungen bleiben sichtbar. Beim App-Wechsel und bei erkannter Bildschirmübertragung verdeckt iOS die App-Ansicht. Einzelne Screenshots lassen sich nicht verhindern.",
                        "Maps and basemap labels stay visible. The app covers its windows when inactive or when screen capture is detected on iOS. Individual screenshots cannot be prevented."))
            }
            if let policy = settings.policy {
                Section {
                    Picker(tr("Start und Ziel ausblenden", "Hide start and end"), selection: Binding(
                        get: { policy.endpointRadius },
                        set: { var copy = policy; copy.endpointRadius = $0; settings.save(copy) }
                    )) {
                        Text(tr("Aus", "Off")).tag(0.0)
                        ForEach([100, 200, 500, 1000], id: \.self) { meters in
                            Text("\(meters) m").tag(Double(meters))
                        }
                    }
                    ForEach(Array(policy.zones.enumerated()), id: \.element.id) { index, zone in
                        VStack(alignment: .leading) {
                            Text("Zone \(index + 1) · \(Int(zone.radius)) m")
                            if !hideCoordinates {
                                Text(String(format: "%.5f, %.5f", zone.latitude, zone.longitude))
                                    .font(.caption).privacySensitive()
                            }
                            Button(tr("Zone entfernen", "Remove zone"), role: .destructive) {
                                var copy = policy
                                copy.zones.removeAll { $0.id == zone.id }
                                settings.save(copy)
                            }
                        }
                    }
                } header: {
                    Text(tr("Automatischer Exportschutz", "Automatic export protection"))
                } footer: {
                    Text(tr("Mit einer Zone oder einem Endpunktradius exportierst du nur die verbleibenden Strecken mit Tagesdatum. Wegpunkte, Aktivitäten und genaue Zeiten entfallen. Live-Upload, iCloud und Originale bleiben unverändert.",
                            "With a zone or endpoint radius, only remaining tracks and their dates are exported. Waypoints, activities and precise times are removed. Live uploads, iCloud and originals are unaffected."))
                }
                Section(tr("Privatzone hinzufügen", "Add private zone")) {
                    if hideCoordinates {
                        Text(tr("Zum Bearbeiten Koordinatenfelder einblenden.", "Show coordinate fields to edit."))
                    } else {
                        TextField(tr("Breitengrad", "Latitude"), text: $latitude).privacySensitive()
                        TextField(tr("Längengrad", "Longitude"), text: $longitude).privacySensitive()
                        Stepper("Radius · \(Int(radius)) m", value: $radius, in: 25...10000, step: 25)
                        Button(tr("Zone speichern", "Save zone")) {
                            guard let draft else { return }
                            var copy = policy
                            copy.zones.append(draft)
                            settings.save(copy)
                            if !settings.saveFailed { latitude = ""; longitude = "" }
                        }.disabled(draft == nil)
                    }
                }
            } else {
                Text(tr("Privatzonen nicht lesbar. Export gesperrt.", "Private zones unavailable. Export blocked."))
                Button(tr("Erneut laden", "Retry")) { settings.reload() }
            }
        }
        .alert(tr("Speichern fehlgeschlagen", "Could not save"), isPresented: $settings.saveFailed) {
            Button("OK") {}
        }
        .onChange(of: phase) { _, value in
            if value == .active { settings.reload() }
            if value == .background { latitude = ""; longitude = "" }
        }
    }

    #if os(iOS)
    private func changeLock(_ enabled: Bool) {
        authenticating = true
        authFailed = false
        Task { @MainActor in
            defer { authenticating = false }
            do {
                guard try await LAContext().evaluatePolicy(.deviceOwnerAuthentication,
                    localizedReason: tr("App-Sperre ändern", "Change app lock")) else { return }
                guard phase != .background else { return }
                locked = enabled
            } catch { authFailed = true }
        }
    }
    #endif
}
#endif
