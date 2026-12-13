import SwiftData
import SwiftUI
import WeatherKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.iCloudSyncKey) private var iCloudSyncEnabled = true
    @AppStorage(AppSettings.contoursKey) private var showContours = true
    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?

    var body: some View {
        NavigationStack {
            Form {
                ImportSection()

                Section {
                    Toggle("iCloud-Sync", isOn: $iCloudSyncEnabled)
                    LabeledContent("iCloud-Konto", value: iCloudAvailable ? "Angemeldet" : "Nicht angemeldet")
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Deine Tage und Wege werden in deinem privaten iCloud gespeichert. Eine Änderung wirkt nach dem nächsten Start der App.")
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

                #if DEBUG
                Section("Entwicklung") {
                    Button("Beispieldaten anlegen") { SampleData.insert(into: context) }
                    Button("Alle Daten löschen", role: .destructive) { SampleData.deleteAll(in: context) }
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
