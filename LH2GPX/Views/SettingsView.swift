import SwiftData
import SwiftUI
import WeatherKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.iCloudSyncKey) private var iCloudSyncEnabled = true
    @AppStorage(AppSettings.contoursKey) private var showContours = true
    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?
    @State private var confirmDeleteAll = false
    @State private var schemaStatus: LocalizedStringKey?
    @State private var schemaRunning = false

    var body: some View {
        NavigationStack {
            Form {
                ImportSection()

                Section {
                    Toggle("iCloud-Sync", isOn: $iCloudSyncEnabled)
                    LabeledContent("iCloud-Konto", value: iCloudAvailable ? String(localized: "Angemeldet") : String(localized: "Nicht angemeldet"))
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Deine Tage und Wege werden in deinem privaten iCloud gespeichert. Eine Änderung wirkt nach dem nächsten Start der App.")
                }

                if CloudKitSchema.isDevelopment {
                    Section {
                        Button("CloudKit-Schema anlegen") { createSchema() }
                            .disabled(schemaRunning || !iCloudAvailable)
                        if schemaRunning {
                            ProgressView()
                        } else if let schemaStatus {
                            Text(schemaStatus).font(.footnote)
                        }
                    } header: {
                        Text("CloudKit-Entwicklung")
                    } footer: {
                        Text("Dieser Build nutzt die Development-Umgebung. Lege das Schema einmal an und übertrage es dann in der CloudKit Console nach Production.")
                    }
                }

                Section {
                    Toggle("Höhenlinien auf der Karte", isOn: $showContours)
                } header: {
                    Text("Karte")
                } footer: {
                    Text("Die Höhenlinien werden auf dem iPhone aus freien Höhendaten berechnet. Angesehene Gebiete bleiben offline verfügbar.")
                }

                Section("Apple Intelligence") {
                    switch DaySummaryService.status {
                    case .available:
                        Label("Tagesrückblicke verfügbar", systemImage: "sparkles")
                            .foregroundStyle(Theme.accent)
                    case .unavailable(let reason):
                        Label(reason, systemImage: "sparkles")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button("Alle Daten löschen", role: .destructive) { confirmDeleteAll = true }
                } footer: {
                    Text("Einzelne Tage löschst du in „Tage“ durch Wischen nach links.")
                }
                .confirmationDialog(
                    "Alle Tage, Wege und Orte löschen?",
                    isPresented: $confirmDeleteAll,
                    titleVisibility: .visible
                ) {
                    Button("Alles löschen", role: .destructive) { DataStore.deleteAll(in: context) }
                } message: {
                    Text("Mit iCloud-Sync wird alles auch auf deinen anderen Geräten gelöscht.")
                }

                #if DEBUG
                Section("Entwicklung") {
                    Button("Beispieldaten anlegen") { SampleData.insert(into: context) }
                }
                #endif

                Section("Info") {
                    LabeledContent("Version", value: appVersion)
                    Link(destination: URL(string: "https://github.com/tilezen/joerd/blob/master/docs/attribution.md")!) {
                        Text("Höhendaten: Terrain Tiles on AWS (Mapzen), SRTM/USGS, Copernicus EU-DEM u. a.")
                            .font(.footnote)
                    }
                    if let attribution {
                        Link(destination: attribution.legalPageURL) {
                            AsyncImage(url: colorScheme == .dark
                                ? attribution.combinedMarkDarkURL
                                : attribution.combinedMarkLightURL
                            ) { image in
                                image.resizable().scaledToFit()
                            } placeholder: {
                                Text("Apple Weather")
                            }
                            .frame(height: 14)
                        }
                    }
                }
            }
            .screenBackground()
            .navigationTitle("Mehr")
            .task {
                attribution = try? await WeatherService.shared.attribution
            }
        }
    }

    private func createSchema() {
        schemaRunning = true
        Task {
            let error: String? = await Task.detached {
                do {
                    try CloudKitSchema.initialize()
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            schemaRunning = false
            if let error {
                schemaStatus = "Fehler: \(error)"
            } else {
                schemaStatus = "Schema angelegt. Jetzt in der CloudKit Console „Deploy Schema Changes“."
            }
        }
    }

    private var iCloudAvailable: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }
}
