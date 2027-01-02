import CoreLocation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Tab 4: one line per subject with its state, the details on a page of their own.
/// Order and names are the same as in the Android app.
@MainActor
struct AccountTabView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    @EnvironmentObject private var notices: NoticeCenter

    var body: some View {
        let check = BackgroundCheck.items(model)
        NavigationStack {
            List {
                Section {
                    row("Webkonto", sync.paired ? sync.message : "Verbinden und überall ansehen", "person.crop.circle.badge.checkmark",
                        sync.paired ? .green : .orange) { AccountPage(model: model) }
                }
                Section {
                    row("Aufnahme", "\(model.profile.title), automatischer Start \(autoStart)", "record.circle", .red) { RecordingPage(model: model) }
                    row("Hintergrund-Check", BackgroundCheck.summary(check), "checkmark.shield", check.allSatisfy(\.ready) ? .green : .orange) {
                        BackgroundCheckView(model: model)
                    }
                    row("Übertragung", sync.allowCellular ? "WLAN und Mobilfunk" : "Große Pakete nur im WLAN", "arrow.up.arrow.down", .blue) { TransferPage(model: model) }
                }
                Section {
                    row("Privatsphäre", sync.state.zones.count == 1 ? "1 Privatzone" : "\(sync.state.zones.count) Privatzonen", "hand.raised.fill", .indigo) { PrivacyPage() }
                    row("Mitteilungen", notices.unread > 0 ? "\(notices.unread) ungelesen" : "Alles gelesen", "bell.fill", .orange) { NoticesView() }
                    row("Daten", "Importieren, exportieren, \(sync.allPhotos.count) Fotos", "folder.fill", .teal) { DataPage(model: model) }
                }
                Section {
                    row("Anzeige", "\(theme), \(sync.usesMiles ? "Meilen" : "Kilometer")", "circle.lefthalf.filled", .purple) { DisplayPage() }
                    row("Hilfe", "Kurz erklärt, Protokoll, Version", "questionmark.circle.fill", .gray) { HelpPage(model: model) }
                }
            }
            .scrollContentBackground(.hidden)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(LHTheme.bg)
            .navigationTitle("Konto")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var autoStart: String { model.autoStart == .off ? "aus" : model.autoStart == .ask ? "mit Nachfrage" : "an" }
    private var theme: String {
        switch sync.preference("theme") { case "dark": return "Dunkel"; case "light": return "Hell"; default: return "Wie iOS" }
    }

    private func row<Page: View>(_ title: String, _ state: String, _ icon: String, _ color: Color, @ViewBuilder page: @escaping () -> Page) -> some View {
        NavigationLink(destination: page) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.body.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(color.gradient, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium))
                    Text(state).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private extension View {
    func settingsPage(_ title: String) -> some View {
        scrollContentBackground(.hidden).frame(maxWidth: 720).frame(maxWidth: .infinity).background(LHTheme.bg)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 1 Webkonto

@MainActor
private struct AccountPage: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    @State private var confirmFullSync = false

    var body: some View {
        List {
            Section {
                NavigationLink { WebPairingView(model: model) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: sync.paired ? "checkmark.seal.fill" : "qrcode").font(.title3).foregroundStyle(sync.paired ? .green : .orange)
                        Explained(sync.paired ? "Mit dem Webkonto verbunden" : "Mit Webkonto verbinden",
                                  sync.paired ? "lh2gpx.devroeber.de" : "QR-Code scannen oder Einmalcode eingeben.")
                    }
                }
                if let url = URL(string: "https://lh2gpx.devroeber.de/account.html") {
                    Link(destination: url) { Label("Konto im Browser öffnen", systemImage: "safari") }
                }
            } footer: {
                Text("Im Webkonto siehst du deine Wege auf jedem Gerät. Ohne Webkonto bleibt alles auf diesem iPhone.")
            }
            if sync.paired {
                Section {
                    LabeledContent("Zuletzt", value: sync.state.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Noch nie")
                    Text(sync.message).font(.caption).foregroundStyle(.secondary)
                    Button { Task { await sync.sync(manual: true) } } label: { Label("Jetzt abgleichen", systemImage: "arrow.triangle.2.circlepath") }
                        .disabled(sync.running)
                    NavigationLink { OutboxView() } label: {
                        LabeledContent { Text("\(sync.waiting)") } label: { Label("Wartet auf Versand", systemImage: "tray.and.arrow.up") }
                    }
                } header: { Text("Abgleich") } footer: {
                    Text("Läuft von selbst. Änderungen hier erscheinen auch auf der Website und umgekehrt.")
                }
                Section {
                    Button(role: .destructive) { confirmFullSync = true } label: { Label("Alles neu laden", systemImage: "arrow.clockwise.icloud") }
                        .disabled(sync.running)
                } footer: { Text("Hilft, wenn etwas fehlt. Was noch nicht gesendet ist, bleibt erhalten.") }
            }
        }
        .settingsPage("Webkonto")
        .alert("Alles neu laden?", isPresented: $confirmFullSync) {
            Button("Abbrechen", role: .cancel) {}
            Button("Neu laden", role: .destructive) { Task { await sync.forceFullSync() } }
        } message: {
            Text("Die Kopie auf diesem iPhone wird gelöscht und neu vom Webkonto geladen. Noch nicht Gesendetes bleibt erhalten.")
        }
    }
}

// MARK: - 2 Aufnahme

@MainActor
private struct RecordingPage: View {
    @ObservedObject var model: TrackerModel

    var body: some View {
        List {
            Section {
                NavigationLink { ProfileListView(model: model) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: model.profile.icon).foregroundStyle(LHTheme.accent).frame(width: 28)
                        Explained("Profil: \(model.profile.title)", model.profile.explanation)
                    }
                }
            }
            Section {
                Picker("Automatischer Start", selection: $model.autoStart) {
                    Text("Aus").tag(AutoStart.Setting.off)
                    Text("Nachfragen").tag(AutoStart.Setting.ask)
                    Text("Starten").tag(AutoStart.Setting.start)
                }
                if model.autoStart != .off && !model.hasAlwaysPermission {
                    Label("Braucht den Standort „Immer“.", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                }
            } footer: {
                Text("Erkennt, wenn du losgehst oder losfährst. Die ersten 100 bis 500 m fehlen. Endet nach 20 Minuten an einem Ort und sendet nicht live.")
            }
            Section {
                Toggle(isOn: $model.savesBattery) { Explained("Akku im Stand schonen", "GPS misst weniger, solange du stehst. Nicht beim Profil „Präzision“.") }
                Toggle(isOn: $model.remindsForgotten) { Explained("An vergessene Aufnahme erinnern", "Nach 60 Minuten am selben Ort kommt eine Mitteilung.") }
                Toggle(isOn: $model.detectsModes) { Explained("Verkehrsmittel erkennen", "Zu Fuß, Rad oder Auto. Bleibt auf diesem iPhone.") }
            }
        }
        .settingsPage("Aufnahme")
    }
}

// MARK: - 4 Übertragung

@MainActor
private struct TransferPage: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        List {
            Section {
                Toggle(isOn: $sync.allowCellular) { Explained("Mobilfunk für große Pakete", "Aus: Lange Strecken und Fotos warten auf WLAN.") }
                LabeledContent("Netz", value: sync.onWiFi ? "WLAN" : "Mobilfunk oder getrennt")
            } footer: {
                Text("Aufnahmen werden von selbst gesichert, sobald eine Verbindung da ist. Live senden schaltest du bei der Aufnahme ein.")
            }
            Section {
                NavigationLink { LegacyServerView(model: model) } label: {
                    LabeledContent("Eigener Server", value: model.legacyServerEnabled ? "An" : "Aus")
                }
            } header: { Text("Erweitert") } footer: { Text("Sendet Punkte zusätzlich an eine eigene HTTPS-Adresse.") }
        }
        .settingsPage("Übertragung")
    }
}

// MARK: - 5 Privatsphäre

@MainActor
private struct PrivacyPage: View {
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        List {
            Section {
                NavigationLink { PrivacyZonesView() } label: { LabeledContent("Privatzonen", value: "\(sync.state.zones.count)") }
            } footer: { Text("Zum Beispiel dein Zuhause. Punkte in diesen Bereichen werden ausgeblendet.") }
            Section {
                if let url = URL(string: "https://lh2gpx.devroeber.de/datenschutz.html") {
                    Link(destination: url) { Label("Datenschutzerklärung", systemImage: "hand.raised.fill") }
                }
            }
        }
        .settingsPage("Privatsphäre")
    }
}

// MARK: - 7 Daten

@MainActor
private struct DataPage: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel
    @State private var importing = false
    @State private var importResultTitle = ""
    @State private var importResultMessage = ""
    @State private var showImportAlert = false
    @State private var exportFormat: ExportFormat = .gpx
    @State private var exportFile: URL?
    @State private var exporting = false
    @State private var exportNote = ""

    private var loadedTrackCount: Int { sync.state.tracks.values.filter(\.loaded).count }

    var body: some View {
        List {
            Section {
                Button { importing = true } label: { Label("Strecken importieren", systemImage: "square.and.arrow.down") }.disabled(sync.running)
                if sync.paired { NavigationLink { RemoteImportsView() } label: { Label("Importe auf der Website", systemImage: "globe") } }
            } footer: { Text("Öffnet GPX, GeoJSON, KML und die Google-Zeitachse (Takeout).") }
            Section {
                Picker("Format", selection: $exportFormat) {
                    ForEach(ExportFormat.allCases) { fmt in
                        Text(fmt.displayName).tag(fmt)
                    }
                }
                .onChange(of: sync.revision) { _, _ in exportFile = nil }
                .onChange(of: exportFormat) { _, _ in
                    exportFile = nil
                    exportNote = ""
                }

                if let exportFile, !sync.running, !sync.state.pendingPrivacyChange {
                    ShareLink(item: exportFile) {
                        Label("Export teilen (\(exportFormat.displayName))", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        exporting = true
                        exportNote = "Export wird im Hintergrund vorbereitet …"
                        Task {
                            let url = await sync.exportTracksAsync(nil, format: exportFormat)
                            exportFile = url
                            exportNote = url == nil
                                ? "Keine geladenen Strecken zum Export vorhanden."
                                : "\(loadedTrackCount) Strecken als \(exportFormat.displayName) bereit."
                            exporting = false
                        }
                    } label: {
                        if exporting {
                            ProgressView("Erstelle \(exportFormat.displayName) …")
                        } else {
                            Label("\(loadedTrackCount == 1 ? "1 Strecke" : "\(loadedTrackCount) Strecken") exportieren", systemImage: "doc.badge.arrow.up")
                        }
                    }
                    .disabled(loadedTrackCount == 0 || exporting || sync.running || sync.state.pendingPrivacyChange)
                }

                if !exportNote.isEmpty {
                    Text(exportNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } footer: { Text("GPX passt fast überall. CSV öffnet sich in Tabellen.") }
            Section {
                NavigationLink { PhotoGalleryView(model: model) } label: {
                    LabeledContent { Text("\(sync.allPhotos.count)") } label: { Label("Fotos", systemImage: "photo.on.rectangle.angled") }
                }
            }
        }
        .settingsPage("Daten")
        .alert(importResultTitle, isPresented: $showImportAlert) { Button("OK", role: .cancel) {} } message: { Text(importResultMessage) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .json, .xml, .commaSeparatedText], allowsMultipleSelection: true) { handleImport($0) }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importResultTitle = "Import abgebrochen"
            importResultMessage = error.localizedDescription
            showImportAlert = true
        case .success(let urls):
            guard !urls.isEmpty else { return }
            Task {
                var total = SyncModel.ImportOutcome()
                var errors: [String] = []
                for url in urls {
                    switch await sync.importFile(url: url) {
                    case .success(let res):
                        total = total + res
                    case .failure(let err):
                        errors.append("\(url.lastPathComponent): \(err.localizedDescription)")
                    }
                }
                let extras = total.extras.joined(separator: "\n")
                if total.points > 0 {
                    importResultTitle = "Import erfolgreich"
                    var text = "\(total.tracks == 1 ? "1 Strecke" : "\(total.tracks) Strecken") mit \(total.points.formatted()) Punkten \(sync.paired ? "gehen in dein Webkonto." : "liegen jetzt auf diesem iPhone.")"
                    if !extras.isEmpty { text += "\n\n" + extras }
                    if !errors.isEmpty { text += "\n\nHinweise:\n" + errors.joined(separator: "\n") }
                    importResultMessage = text
                } else if !extras.isEmpty {
                    importResultTitle = total.tours.isEmpty ? "Schon vorhanden" : "Zum Folgen bereit"
                    importResultMessage = ([extras] + errors).joined(separator: "\n\n")
                } else {
                    importResultTitle = "Import fehlgeschlagen"
                    importResultMessage = errors.isEmpty ? "Keine gültigen GPS-Punkte gefunden." : errors.joined(separator: "\n")
                }
                showImportAlert = true
            }
        }
    }
}

// MARK: - 8 Anzeige

@MainActor
private struct DisplayPage: View {
    @AppStorage(IslandValue.key) private var island = IslandValue.distance.rawValue
    @AppStorage("island.kilometres") private var kilometres = false
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        List {
            Section {
                Picker("Aussehen", selection: Binding(get: { sync.preference("theme") ?? "system" }, set: { sync.setPreference("theme", $0) })) {
                    Text("Wie iOS").tag("system")
                    Text("Hell").tag("light")
                    Text("Dunkel").tag("dark")
                }
                Picker("Einheiten", selection: Binding(get: { sync.preference("units") ?? "km" }, set: { sync.setPreference("units", $0) })) {
                    Text("Kilometer").tag("km")
                    Text("Meilen").tag("mi")
                }
            } footer: { Text(sync.paired ? "Gilt auch auf der Website und deinen anderen Geräten." : "Gilt auf diesem iPhone.") }
            Section {
                Picker("Dynamic Island zeigt", selection: $island) { ForEach(IslandValue.allCases) { Text($0.title).tag($0.rawValue) } }
                Toggle(isOn: $kilometres) { Explained("Jeden Kilometer melden", "Kurzer Ton und die Zeit für den letzten Kilometer.") }
            } header: { Text("Während der Aufnahme") }
            Section {
                Explained("Widgets", "Home-Bildschirm lange drücken, „Bearbeiten“, „Widget hinzufügen“, LH2GPX.")
                Explained("Sperrbildschirm und Dynamic Island", "Eine laufende Aufnahme erscheint dort von selbst.")
                Explained("Kontrollzentrum", "Kontrollzentrum öffnen, „+“ oben links, nach LH2GPX suchen.")
            } header: { Text("Außerhalb der App") }
        }
        .settingsPage("Anzeige")
    }
}

// MARK: - 9 Hilfe

@MainActor
private struct HelpPage: View {
    @ObservedObject var model: TrackerModel
    private let answers: [(String, String)] = [
        ("Wie nehme ich auf?", "Auf „Aufnahme starten“ tippen und losgehen. Das iPhone darf gesperrt in der Tasche stecken."),
        ("Warum fehlt ein Stück?", "Meist war der Standort aus oder die App wurde geschlossen. Das Protokoll nennt den Grund, der Hintergrund-Check hilft."),
        ("Was kostet am meisten Akku?", "Häufiges Messen. „Energiesparend“ hält am längsten, „Präzision“ am kürzesten."),
        ("Was heißt „Live“?", "Dein Weg erscheint schon unterwegs in deinem Webkonto. Andere sehen ihn nur, wenn du ihn teilst."),
        ("Was macht „Abfliegen“?", "Eine Kamera folgt deinem Weg in 3D. Du findest es bei jeder Strecke."),
        ("Brauche ich ein Webkonto?", "Nein. Es sichert deine Wege und zeigt sie auf anderen Geräten.")
    ]

    var body: some View {
        List {
            Section("Kurz erklärt") {
                ForEach(answers, id: \.0) { question, answer in
                    DisclosureGroup(question) { Text(answer).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            Section {
                NavigationLink { RecordingLogsView(model: model) } label: { Label("Aufnahme-Protokoll", systemImage: "doc.text.magnifyingglass") }
            } footer: { Text("Zeigt jede Aufnahme mit Pausen, Lücken und deren Ursache.") }
            Section {
                LabeledContent("Version", value: "\(info("CFBundleShortVersionString")) (\(info("CFBundleVersion")))")
            } footer: {
                // Required notice: the web account fills in missing altitudes from this elevation model.
                Text("Karten und Ortssuche: Apple Maps. Regenradar: Deutscher Wetterdienst. Fehlende Höhen ergänzt das Webkonto: Produced using Copernicus WorldDEM-30 © DLR e.V. 2010–2014 and © Airbus Defence and Space GmbH 2014–2018 provided under COPERNICUS by the European Union and ESA; all rights reserved.")
            }
        }
        .settingsPage("Hilfe")
    }

    private func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "–" }
}

// MARK: - Outbox View

@MainActor
struct RemoteImportsView: View {
    @EnvironmentObject private var sync: SyncModel
    @State private var jobs: [RemoteImport] = []
    @State private var error: String?
    @State private var loading = true
    var body: some View {
        List {
            if loading { ProgressView("Importaufträge werden geladen …") }
            if let error { Text(error).foregroundStyle(.secondary) }
            if !loading && error == nil && jobs.isEmpty { Text("Keine Importaufträge.") }
            ForEach(jobs) { job in
                VStack(alignment: .leading, spacing: 6) {
                    Text(job.name ?? "Import").font(.headline)
                    Text(["done":"Gespeichert","failed":"Fehlgeschlagen","preview":"Vorschau","upload":"Upload","queued":"Warteschlange","running":"Verarbeitung"][job.state] ?? job.state)
                    if let progress = job.progress, job.state != "done" && job.state != "failed" {
                        ProgressView(value: min(1,max(0,progress)))
                    }
                    Text("\(job.points ?? 0) Punkte · \(ByteCountFormatter.string(fromByteCount: job.received, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: job.size, countStyle: .file))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Web-Importaufträge")
        .task(id: sync.workspaceID) { await load() }
        .refreshable { await load() }
    }
    private func load() async {
        loading = true; error = nil; jobs = []
        defer { loading = false }
        do { jobs = try await sync.remoteImports() }
        catch { self.error = error.localizedDescription }
    }
}

struct OutboxView: View {
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        List {
            if sync.state.outbox.isEmpty {
                ContentUnavailableView(
                    "Ausgangskorb ist leer",
                    systemImage: "checkmark.circle",
                    description: Text("Alle lokalen Änderungen wurden bereits mit dem Server abgeglichen.")
                )
            } else {
                Section {
                    ForEach(Array(sync.state.outbox.enumerated()), id: \.offset) { idx, item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.label).font(.subheadline.weight(.medium))
                                Text(item.bulk ? "Großes Paket (WLAN oder Mobilfunk-Option)" : "Kleines Paket (sofortiger Versand)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if item.bulk && !sync.bulkAllowed {
                                Image(systemName: "wifi.slash")
                                    .foregroundStyle(.orange)
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            Button("Verwerfen", role: .destructive) {
                                sync.dropOutboxItem(item)
                            }
                        }
                    }
                } footer: {
                    Text("Wische nach links, um einen fehlerhaften Eintrag aus dem Ausgangskorb zu entfernen.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(LHTheme.bg)
        .navigationTitle("Ausgangskorb")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Senden") { Task { await sync.sync(manual: true) } }
                    .disabled(sync.running || sync.state.outbox.isEmpty)
            }
        }
    }
}

// MARK: - Photo Gallery View (Camera + PhotosPicker with EXIF)

@MainActor
struct PhotoGalleryView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel

    @State private var cameraOpen = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var loadingPicker = false
    @State private var pendingPhoto: (image: UIImage, rawData: Data?, fromCamera: Bool)?
    @State private var photoTitle = ""
    @State private var saving = false
    @State private var feedback = ""
    @State private var selectedPhoto: SyncModel.GalleryPhoto?
    @State private var confirmDelete: SyncModel.GalleryPhoto?

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            cameraOpen = true
                        } label: {
                            Label("Kamera", systemImage: "camera.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!sync.paired || saving)
                    }

                    PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                        Label("Mediathek", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!sync.paired || saving)
                }

                NavigationLink { PhotoImportView(span: .all) } label: {
                    Label("Fotos mit Ort finden", systemImage: "mappin.and.ellipse").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                if loadingPicker {
                    ProgressView("Lade Foto aus Mediathek …")
                        .font(.caption)
                }

                if !feedback.isEmpty {
                    Text(feedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if sync.allPhotos.isEmpty {
                    ContentUnavailableView(
                        "Noch keine Fotos",
                        systemImage: "photo.stack",
                        description: Text("Fotos aus der App oder deiner Mediathek werden an den Server gesendet und an ihrem Aufnahmeort auf der Karte angezeigt.")
                    )
                    .padding(.top, 24)
                } else {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(sync.allPhotos) { photo in
                            Button {
                                selectedPhoto = photo
                            } label: {
                                ZStack(alignment: .topTrailing) {
                                    AsyncThumbnail(file: photo.file, size: 100, bordered: false)
                                    HStack(spacing: 4) {
                                        if photo.lat != nil && photo.lon != nil {
                                            Image(systemName: "mappin.circle.fill")
                                                .foregroundStyle(.white, .green)
                                        }
                                        if photo.pendingUpload {
                                            Image(systemName: "icloud.and.arrow.up.fill")
                                                .foregroundStyle(.white, .orange)
                                        }
                                    }
                                    .font(.caption)
                                    .padding(4)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding()
        }
        .background(LHTheme.bg)
        .navigationTitle("Fotos (\(sync.allPhotos.count))")
        .sheet(isPresented: $cameraOpen) {
            CameraPicker { img, data in
                photoTitle = ""
                pendingPhoto = (img, data, true)
            }
            .ignoresSafeArea()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            loadingPicker = true
            Task {
                defer { pickerItem = nil; loadingPicker = false }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    photoTitle = ""
                    pendingPhoto = (img, data, false)
                } else {
                    feedback = "Foto konnte nicht aus der Mediathek geladen werden."
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { pendingPhoto != nil },
            set: { if !$0 && !saving { pendingPhoto = nil } }
        )) {
            if let draft = pendingPhoto {
                NavigationStack {
                    Form {
                        Section {
                            Image(uiImage: draft.image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 280)
                                .frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        Section("Beschreibung (optional)") {
                            TextField("z. B. Gipfelkreuz oder Pause", text: $photoTitle)
                        }
                        Section {
                            Button {
                                saving = true
                                Task {
                                    let res = await sync.addPhoto(
                                        image: draft.image,
                                        rawData: draft.rawData,
                                        fallbackPoint: draft.fromCamera ? model.lastPoint : nil,
                                        name: photoTitle,
                                        useCurrentLocationFallback: draft.fromCamera
                                    )
                                    feedback = res.note
                                    saving = false
                                    pendingPhoto = nil
                                }
                            } label: {
                                if saving {
                                    ProgressView("Speichere …")
                                } else {
                                    Label("An Server senden", systemImage: "icloud.and.arrow.up")
                                }
                            }
                            .disabled(saving)
                        } footer: {
                            Text(draft.fromCamera
                                 ? "Aktueller GPS-Standort wird übernommen und das Foto auf max. 1600 px verkleinert."
                                 : "EXIF-Aufnahmezeit und GPS-Koordinaten aus der Datei werden übernommen. Bilder ohne GPS-EXIF erhalten keinen falschen Wohnort.")
                        }
                    }
                    .interactiveDismissDisabled(saving)
                    .navigationTitle("Foto hinzufügen")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Abbrechen") { pendingPhoto = nil }
                                .disabled(saving)
                        }
                    }
                }
            }
        }
        .sheet(item: $selectedPhoto) { photo in
            NavigationStack {
                ScrollView {
                    VStack(spacing: 14) {
                        AsyncThumbnail(file: photo.file, size: nil)
                        if let name = photo.name, !name.isEmpty {
                            Text(name).font(.headline)
                        }
                        if let taken = photo.taken {
                            Label(taken.formatted(date: .long, time: .shortened), systemImage: "calendar")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if let lat = photo.lat, let lon = photo.lon {
                            Label(String(format: "%.5f, %.5f", lat, lon), systemImage: "mappin.and.ellipse")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        } else {
                            Label("Ohne sichtbaren Kartenort (kein GPS oder in Privatzone)", systemImage: "eye.slash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if photo.pendingUpload {
                            Label("Wartet auf Upload zum Server", systemImage: "icloud.and.arrow.up")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        if let serverID = photo.serverID {
                            Button(role: .destructive) {
                                confirmDelete = photo
                            } label: {
                                Label("Foto löschen", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .padding(.top, 6)
                            .accessibilityIdentifier("delete-photo-\(serverID.uuidString)")
                        }
                    }
                    .padding()
                }
                .navigationTitle("Foto")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fertig") { selectedPhoto = nil }
                    }
                }
                .alert("Foto löschen?", isPresented: Binding(
                    get: { confirmDelete != nil },
                    set: { if !$0 { confirmDelete = nil } }
                )) {
                    Button("Abbrechen", role: .cancel) {}
                    Button("Löschen", role: .destructive) {
                        if let id = confirmDelete?.serverID {
                            sync.delete(photo: id)
                            selectedPhoto = nil
                        }
                        confirmDelete = nil
                    }
                } message: {
                    Text("Das Foto wird auf dem Server und allen synchronisierten Geräten entfernt.")
                }
            }
        }
    }
}

// MARK: - Privacy Zones View

@MainActor
struct PrivacyZonesView: View {
    @EnvironmentObject private var sync: SyncModel
    @State private var radius = 300
    @State private var adding = false
    @State private var note = ""
    @State private var zoneToDelete: UUID?

    private var sortedZones: [(UUID, SyncZone)] {
        sync.state.zones.sorted { $0.key.uuidString < $1.key.uuidString }
    }

    var body: some View {
        List {
            Section {
                Stepper("Radius: \(radius) m", value: $radius, in: 50...5000, step: 50)
                Button {
                    Task {
                        adding = true
                        defer { adding = false }
                        if let loc = await sync.currentLocation() {
                            sync.addZone(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, radius: radius)
                            note = "Privatzone (\(radius) m) angelegt und wird abgeglichen."
                        } else {
                            note = "Aktueller Standort konnte nicht ermittelt werden."
                        }
                    }
                } label: {
                    if adding {
                        ProgressView("Ermittle Standort …")
                    } else {
                        Label("Hier Privatzone anlegen", systemImage: "plus.circle.fill")
                    }
                }
                .disabled(adding || !sync.paired)
                if !note.isEmpty {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text("Neue Privatzone")
            } footer: {
                Text("Streckenpunkte und Foto-Standorte innerhalb einer Privatzone werden auf Karte und Website ausgeblendet.")
            }

            Section("Aktive Privatzonen (\(sortedZones.count))") {
                if sortedZones.isEmpty {
                    Text("Keine Privatzonen angelegt.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedZones, id: \.0) { id, zone in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Radius \(zone.radius) m").font(.subheadline.weight(.semibold))
                                Text(String(format: "%.5f, %.5f", zone.lat, zone.lon))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                zoneToDelete = id
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(LHTheme.bg)
        .navigationTitle("Privatzonen")
        .alert("Privatzone löschen?", isPresented: Binding(
            get: { zoneToDelete != nil },
            set: { if !$0 { zoneToDelete = nil } }
        )) {
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) {
                if let id = zoneToDelete { sync.delete(zone: id) }
                zoneToDelete = nil
            }
        } message: {
            Text("Die Privatzone wird vom Server entfernt.")
        }
    }
}

// MARK: - Optional Legacy External Server View

@MainActor
struct LegacyServerView: View {
    @ObservedObject var model: TrackerModel
    @AppStorage("tracker.legacy.endpoint") private var endpoint = ""
    @State private var token = ""
    @State private var confirmSend = false
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Toggle("Fremdserver-Puffer aktivieren", isOn: $model.legacyServerEnabled)
            } footer: {
                Text("Wenn deaktiviert, werden aufgezeichnete Punkte nicht zusätzlich im alten Fremdserver-Puffer gespeichert.")
            }

            Section("Zielserver") {
                TextField("https://beispiel.de/ingest", text: $endpoint)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Bearer-Token (nur im Arbeitsspeicher)", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section("Puffer & Übertragung") {
                LabeledContent("Offene Punkte", value: "\(model.pending)")
                Text(model.transferStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("Offene Punkte jetzt senden") { confirmSend = true }
                    .disabled(model.sending || model.pending == 0 || endpoint.isEmpty || token.isEmpty)

                Button("Lokalen Fremdserver-Puffer leeren", role: .destructive) { confirmClear = true }
                    .disabled(model.tracking || model.sending || model.pending == 0)
            }
        }
        .scrollContentBackground(.hidden)
        .background(LHTheme.bg)
        .navigationTitle("Eigener Fremdserver")
        .alert("Punkte an Fremdserver senden?", isPresented: $confirmSend) {
            Button("Abbrechen", role: .cancel) {}
            Button("Senden") { Task { await model.send(endpoint: endpoint, token: token) } }
        } message: {
            Text("\(model.pending) Punkte an \(endpoint) übertragen?")
        }
        .alert("Fremdserver-Puffer löschen?", isPresented: $confirmClear) {
            Button("Abbrechen", role: .cancel) {}
            Button("Löschen", role: .destructive) { model.clear() }
        } message: {
            Text("Alle lokal zwischengespeicherten Punkte für den Fremdserver werden gelöscht. Der LH2GPX-Sync bleibt unberührt.")
        }
    }
}
