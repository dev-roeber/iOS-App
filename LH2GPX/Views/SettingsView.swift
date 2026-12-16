import AppIntents
import SwiftData
import SwiftUI
import WeatherKit

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.iCloudSyncKey) private var iCloudSyncEnabled = true
    @AppStorage(AppSettings.contoursKey) private var showContours = true
    @AppStorage(AppSettings.unitsKey) private var units = UnitPreference.system
    @AppStorage(AppSettings.mapStyleKey) private var mapStyle = MapStyle.terrain
    @AppStorage(AppSettings.recordingModeKey) private var recordingMode = RecordingMode.fitness
    @AppStorage(AppSettings.recordingSpacingKey) private var recordingSpacing = 5.0
    @AppStorage(AppSettings.weatherEnabledKey) private var weatherEnabled = true
    @AppStorage(AppSettings.mapWeatherKey) private var showMapWeather = true
    @State private var cacheCleared = false
    @State private var cacheClearFailed = false
    @State private var spotlightFailed = false
    @AppStorage(AppSettings.autoTitlesKey) private var autoTitles = true
    @AppStorage(AppSettings.weatherInsightKey) private var weatherInsight = true
    @AppStorage(AppSettings.spotlightKey) private var spotlightEnabled = true
    @State private var isTitling = false
    @AppStorage(AppSettings.autoPauseKey) private var autoPause = true
    @AppStorage(AppSettings.photosKey) private var showPhotos = true
    @State private var titledCount = 0
    @State private var titleTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var colorScheme
    @State private var attribution: WeatherAttribution?
    @State private var confirmDeleteAll = false
    private let reset = DataResetCoordinator.shared
    @AppStorage(CloudKitSchema.pendingKey) private var schemaPending = false
    @AppStorage(CloudKitSchema.resultKey) private var schemaResult = ""

    var body: some View {
        NavigationStack {
            Form {
                ImportSection()
                NavigationLink("Privatsphäre") { PrivacySettings() }.accessibilityIdentifier("settings.privacy")

                Section {
                    Toggle("iCloud-Sync", isOn: $iCloudSyncEnabled)
                    LabeledContent("Sync beim aktuellen App-Start",value:DataStore.activeSyncEnabled ? String(localized:"Aktiv") : String(localized:"Aus"))
                    if iCloudSyncEnabled != DataStore.activeSyncEnabled {
                        Text("Neustart erforderlich, um die Einstellung anzuwenden.").font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("iCloud-Konto", value: iCloudAvailable ? String(localized: "Angemeldet") : String(localized: "Nicht angemeldet"))
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Deine Tage und Wege werden in deinem privaten iCloud gespeichert. Eine Änderung wirkt nach dem nächsten Start der App.")
                }

                if CloudKitSchema.isDevelopment {
                    Section {
                        Button("CloudKit-Schema anlegen") { schemaPending = true }
                            .disabled(schemaPending || !iCloudAvailable)
                        if schemaPending {
                            Text("Beende die App jetzt (in der App-Übersicht nach oben wischen) und öffne sie neu. Das Schema wird beim Start angelegt.")
                                .font(.footnote)
                        } else if !schemaResult.isEmpty {
                            Text(verbatim: schemaResult)
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                        }
                    } header: {
                        Text("CloudKit-Entwicklung")
                    } footer: {
                        Text("Dieser Build nutzt die Development-Umgebung. Lege das Schema einmal an und übertrage es dann in der CloudKit Console nach Production.")
                    }
                }

                Section {
                    Picker(selection: $mapStyle) {
                        ForEach(MapStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    } label: {
                        Label("Kartenstil", systemImage: "map")
                    }
                    Toggle(isOn: $showContours) {
                        Label("Höhenlinien auf der Karte", systemImage: "mountain.2")
                    }
                } header: {
                    Text("Karte")
                } footer: {
                    Text("Die Höhenlinien werden auf dem iPhone aus freien Höhendaten berechnet. Angesehene Gebiete bleiben offline verfügbar.")
                }

                Section {
                    Picker(selection: $units) {
                        ForEach(UnitPreference.allCases) { unit in
                            Text(unit.title).tag(unit)
                        }
                    } label: {
                        Label("Einheiten", systemImage: "ruler")
                    }
                    NavigationLink { MotionSettings() } label: {
                        Label("Animationen & Effekte", systemImage: "waveform.path")
                    }
                } header: {
                    Text("Anzeige")
                }

                Section {
                    Picker(selection: $recordingMode) {
                        ForEach(RecordingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    } label: {
                        Label("Unterwegs mit", systemImage: "figure.walk")
                    }
                    Picker(selection: $recordingSpacing) {
                        Text("Fein (5 m)").tag(5.0)
                        Text("Normal (10 m)").tag(10.0)
                        Text("Sparsam (25 m)").tag(25.0)
                    } label: {
                        Label("Punktabstand", systemImage: "point.3.connected.trianglepath.dotted")
                    }
                    NavigationLink {
                        OfflineAreasView()
                    } label: {
                        Label("Offline-Gebiete", systemImage: "arrow.down.circle")
                    }
                    Toggle("Auto-Pause bei Stillstand", isOn: $autoPause)
                } header: {
                    Text("Aufnahme")
                } footer: {
                    Text("Die Art hilft dem iPhone, Positionen passend zu glätten. Ein größerer Punktabstand spart Speicher bei langen Strecken. Auto-Pause hält die Bewegungszeit an, wenn du länger stehst. Wegpunkte setzt du während der Aufnahme mit der Fahne.")
                }

                Section {
                    Toggle(isOn: $weatherEnabled) {
                        Label("Wetter laden", systemImage: "cloud.sun")
                    }
                    Toggle(isOn: $showMapWeather) {
                        Label("Wetter auf der Karte", systemImage: "thermometer.sun")
                    }
                    .disabled(!weatherEnabled)
                    Button {
                        do {
                            try WeatherDetailService.clearCache()
                            try WeatherInsightService.clear()
                            cacheCleared = true
                        } catch { cacheClearFailed = true }
                    } label: {
                        Label(cacheCleared ? LocalizedStringKey("Wetter-Cache geleert") : "Wetter-Cache leeren", systemImage: "trash")
                    }
                    .disabled(cacheCleared)
                } header: {
                    Text("Wetter")
                } footer: {
                    Text("Wetter kommt von Apple Weather. Vergangene Tage werden einmal geladen und auf dem iPhone gespeichert.")
                }

                Section {
                    ShortcutsLink()
                        .shortcutsLinkStyle(.automaticOutline)
                        .frame(maxWidth: .infinity)
                } header: {
                    Text("Siri und Kurzbefehle")
                } footer: {
                    Text("Sag zum Beispiel „Frag LH2GPX“, „Starte eine Aufnahme mit LH2GPX“ oder „Wie weit war ich unterwegs mit LH2GPX“.")
                }

                Section {
                    NavigationLink("KI-Anbieter und Datenschutz") { ProviderSettings() }
                    if case .unavailable(let reason) = DaySummaryService.status {
                        Label(reason, systemImage: "sparkles").foregroundStyle(.secondary)
                    } else {
                        LabeledContent("Lokales Systemmodell", value: LocalIntelligence.modelLabel)
                    }
                    Button {
                        AppNavigation.shared.ask()
                    } label: {
                        Label("Frag deine Wege", systemImage: "sparkles")
                    }
                    Toggle("Automatische Titel", isOn: $autoTitles)
                    Toggle("Wetter-Einordnung", isOn: $weatherInsight)
                    Button {
                        titleTask = Task {
                            titledCount = 0
                            isTitling = true
                            _ = await TitleService.titleRecentDays(in: context) { titledCount = $0 }
                            isTitling = false
                            await SpotlightService.reindexRecent()
                        }
                    } label: {
                        if isTitling {
                            HStack {
                                ProgressView()
                                Text("\(titledCount) Titel erstellt …")
                            }
                        } else {
                            Text("Titel für die letzten 30 Tage erstellen")
                        }
                    }
                    .disabled(isTitling || !autoTitles || ImportCoordinator.shared.busy)
                } header: {
                    Text("Apple Intelligence")
                } footer: {
                    Text("Für automatische Titel fragt LH2GPX bei Apple Karten den Ort zu ausgewählten Koordinaten ab. Bei aktivem iCloud-Sync werden Titel synchronisiert.")
                }

                Section {
                    Toggle("In Spotlight zeigen", isOn: $spotlightEnabled)
                        .onChange(of: spotlightEnabled) {
                            Task {
                                await updateSpotlight()
                            }
                        }
                    Toggle("Fotos in Tagen zeigen", isOn: $showPhotos)
                } header: {
                    Text("Suche und Fotos")
                } footer: {
                    Text("Tage und Orte erscheinen in der Spotlight-Suche und können per Siri abgerufen werden. Fotos werden nur aus deiner Mediathek gelesen, nicht kopiert.")
                }

                Section {
                    Button("Alle Daten löschen", role: .destructive) { confirmDeleteAll = true }
                        .accessibilityIdentifier("settings.reset")
                        .disabled(ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning || LocationRecorder.shared.isRecording || LocationRecorder.shared.isFinalizing)
                } footer: {
                    Text("Einzelne Tage löschst du in „Tage“ durch Wischen nach links.")
                }
                .confirmationDialog(
                    "Alle Tage, Wege und Orte löschen?",
                    isPresented: $confirmDeleteAll,
                    titleVisibility: .visible
                ) {
                    Button("Alles löschen", role: .destructive) {
                        guard !ImportCoordinator.shared.busy,!ImportCoordinator.shared.benchmarkRunning,!LocationRecorder.shared.isRecording,!LocationRecorder.shared.isFinalizing else { return }
                        titleTask?.cancel()
                        reset.start(container:context.container)
                    }.accessibilityIdentifier("settings.reset.confirm")
                } message: {
                    Text(DataStore.activeSyncEnabled
                        ? "Der aktuelle Container verwendet iCloud. Löschungen können auf synchronisierte Geräte übertragen werden. Lokale Gesprächskopien, Entwürfe und temporäre Dateien werden ebenfalls gelöscht."
                        : "Der aktuelle Container ist lokal. Lokale Gesprächskopien, Entwürfe und temporäre Dateien werden ebenfalls gelöscht.")
                    Text("Offline-Höhendaten und Privatzonen verwaltest du separat. Bei Fehlern kann eine Teillöschung verbleiben.")
                }
                .alert("Ergebnis der Datenlöschung",isPresented:Binding(get:{reset.report != nil},set:{if !$0 {reset.report = nil}})) {
                    Button("OK") { reset.report = nil }
                } message: { Text(reset.report ?? "") }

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
            .alert("Wetter-Cache konnte nicht gelöscht werden",isPresented:$cacheClearFailed) { Button("OK") {} }
            .alert("Spotlight-Index konnte nicht aktualisiert werden", isPresented: $spotlightFailed) {
                Button("Erneut versuchen") { Task { await updateSpotlight() } }
                Button("OK", role: .cancel) {}
            }
            .navigationTitle("Mehr")
            .task {
                attribution = try? await WeatherService.shared.attribution
            }
        }
    }

    private func updateSpotlight() async {
        if spotlightEnabled {
            let success = await SpotlightService.reindexRecent()
            if !success && spotlightEnabled { spotlightFailed = true }
        } else {
            do { try await SpotlightService.removeAll() }
            catch { if !spotlightEnabled { spotlightFailed = true } }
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
