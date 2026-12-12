import SwiftData
import SwiftUI
import WeatherKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.iCloudSyncKey) private var iCloudSyncEnabled = true
    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?

    var body: some View {
        NavigationStack {
            Form {
                Section("Daten") {
                    Label("Google-Zeitachse importieren", systemImage: "square.and.arrow.down")
                    Label("GPX importieren", systemImage: "doc.badge.plus")
                    Label("Als GPX exportieren", systemImage: "square.and.arrow.up")
                }
                .foregroundStyle(.secondary)
                .disabled(true)

                Section {
                    Toggle("iCloud-Sync", isOn: $iCloudSyncEnabled)
                    LabeledContent("iCloud-Konto", value: iCloudAvailable ? "Angemeldet" : "Nicht angemeldet")
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Deine Tage und Wege werden in deinem privaten iCloud gespeichert. Eine Änderung wirkt nach dem nächsten Start der App.")
                }

                Section("Apple Intelligence") {
                    switch DaySummaryService.status {
                    case .available:
                        Label("Tagesrückblicke verfügbar", systemImage: "apple.intelligence")
                    case .unavailable(let reason):
                        Label(reason, systemImage: "apple.intelligence")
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
            .navigationTitle("Einstellungen")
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
