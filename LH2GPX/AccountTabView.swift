import CoreLocation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Tab 4: Categorized account, sync, photo library, import/export, privacy zones, settings, and legacy server.
@MainActor
struct AccountTabView: View {
    @ObservedObject var model: TrackerModel
    @EnvironmentObject private var sync: SyncModel

    @State private var confirmFullSync = false
    @State private var importing = false
    @State private var importResultTitle = ""
    @State private var importResultMessage = ""
    @State private var showImportAlert = false
    @State private var exportFormat: ExportFormat = .gpx
    @State private var exportFile: URL?
    @State private var exporting = false
    @State private var exportNote = ""

    private var themeValue: String {
        if case .string(let s)? = sync.state.settings["theme"] { return s }
        return "system"
    }

    private var unitsValue: String {
        if case .string(let s)? = sync.state.settings["units"] { return s }
        return "km"
    }

    private var loadedTrackCount: Int {
        sync.state.tracks.values.filter(\.loaded).count
    }

    var body: some View {
        NavigationStack {
            List {
                webAccountSection
                photosSection
                importExportSection
                privacySection
                settingsSection
                automaticSection
                legacyServerSection
            }
            .scrollContentBackground(.hidden)
            .background(LHTheme.bg)
            .navigationTitle("Konto")
            .navigationBarTitleDisplayMode(.inline)
            .alert("Webdaten neu laden?", isPresented: $confirmFullSync) {
                Button("Abbrechen", role: .cancel) {}
                Button("Neu laden", role: .destructive) {
                    Task { await sync.forceFullSync() }
                }
            } message: {
                Text("Der lokale Cache wird geleert und komplett neu vom Server geladen. Offene Einträge im Ausgangskorb bleiben erhalten.")
            }
            .alert(importResultTitle, isPresented: $showImportAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importResultMessage)
            }
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: [.data, .json, .xml, .commaSeparatedText],
                allowsMultipleSelection: true
            ) { result in
                handleImport(result)
            }
        }
    }

    // MARK: - Section 1: Webkonto & App-Abgleich

    private var webAccountSection: some View {
        Section {
            NavigationLink {
                WebPairingView(model: model)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: sync.paired ? "checkmark.seal.fill" : "qrcode")
                        .font(.title3)
                        .foregroundStyle(sync.paired ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sync.paired ? "Geräteschlüssel gespeichert" : "Mit Webkonto verbinden")
                            .font(.body.weight(.semibold))
                        Text(sync.paired ? "lh2gpx.devroeber.de" : "QR-Code scannen oder Einmalcode eingeben")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if sync.paired {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Status")
                        Spacer()
                        if sync.running {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(sync.state.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Ausstehend")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(sync.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                NavigationLink {
                    OutboxView()
                } label: {
                    HStack {
                        Label("Ausgangskorb", systemImage: "tray.and.arrow.up")
                        Spacer()
                        Text("\(sync.waiting)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(sync.waiting > 0 ? .orange : .secondary)
                    }
                }

                NavigationLink {
                    RemoteImportsView()
                } label: {
                    Label("Web-Importaufträge", systemImage: "square.and.arrow.down")
                }

                Button {
                    Task { await sync.sync(manual: true) }
                } label: {
                    Label("Jetzt abgleichen", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(sync.running)

                Button(role: .destructive) {
                    confirmFullSync = true
                } label: {
                    Label("Webdaten neu laden", systemImage: "arrow.clockwise.icloud")
                }
                .disabled(sync.running)
            }
        } header: {
            Text("Webkonto & App-Abgleich")
        } footer: {
            Text("Der Server ist immer die führende Datenquelle. Änderungen auf der Website und in der App werden automatisch abgeglichen.")
        }
    }

    // MARK: - Section 2: Fotos & Mediathek

    private var photosSection: some View {
        Section("Fotos & Mediathek") {
            NavigationLink {
                PhotoGalleryView(model: model)
            } label: {
                HStack {
                    Label("Foto-Galerie", systemImage: "photo.on.rectangle.angled")
                    Spacer()
                    Text("\(sync.allPhotos.count)")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - Section 3: Import & Export

    private var importExportSection: some View {
        Section {
            Button {
                importing = true
            } label: {
                Label("Strecken importieren (GPX, GeoJSON, KML, Takeout)", systemImage: "square.and.arrow.down")
            }
            .disabled(!sync.paired || sync.running)

            Picker("Export-Format", selection: $exportFormat) {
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
                        Label("Alle geladenen Strecken exportieren (\(loadedTrackCount))", systemImage: "doc.badge.arrow.up")
                    }
                }
                .disabled(loadedTrackCount == 0 || exporting || sync.running || sync.state.pendingPrivacyChange)
            }

            if !exportNote.isEmpty {
                Text(exportNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Import & Export")
        } footer: {
            Text("Importierte Dateien werden über den Sync an deinen Server gesendet und dort als führende Daten gespeichert.")
        }
    }

    // MARK: - Section 4: Privatzonen

    private var privacySection: some View {
        Section {
            NavigationLink {
                PrivacyZonesView()
            } label: {
                HStack {
                    Label("Privatzonen", systemImage: "shield.lefthalf.filled")
                    Spacer()
                    Text("\(sync.state.zones.count)")
                        .foregroundStyle(.secondary)
                }
            }
            if let accURL = URL(string: "https://lh2gpx.devroeber.de/account.html") {
                Link(destination: accURL) {
                    Label("Webkonto, Passkeys & Sitzungen", systemImage: "person.badge.key.fill")
                }
            }
            if let privURL = URL(string: "https://lh2gpx.devroeber.de/datenschutz.html") {
                Link(destination: privURL) {
                    Label("Datenschutzerklärung", systemImage: "hand.raised.fill")
                }
            }
        } header: {
            Text("Konto & Datenschutz")
        } footer: {
            // Required notice: the web account fills in missing altitudes from this elevation model.
            Text("Karten: Apple Maps. Fehlende Höhen ergänzt das Webkonto: Produced using Copernicus WorldDEM-30 © DLR e.V. 2010–2014 and © Airbus Defence and Space GmbH 2014–2018 provided under COPERNICUS by the European Union and ESA; all rights reserved.")
        }
    }

    // MARK: - Section 5: Einstellungen

    private var settingsSection: some View {
        Section("Einstellungen") {
            Picker("Tracking-Profil", selection: $model.profile) {
                ForEach(TrackingProfile.allCases) { p in
                    Text(p.title).tag(p)
                }
            }

            Toggle("Große Pakete über Mobilfunk senden", isOn: $sync.allowCellular)

            Picker("Einheiten", selection: Binding(
                get: { unitsValue },
                set: { sync.setSetting("units", .string($0)) }
            )) {
                Text("Kilometer (km / m)").tag("km")
                Text("Meilen (mi / ft)").tag("mi")
            }
            .disabled(!sync.paired)

            Picker("Darstellung", selection: Binding(
                get: { themeValue },
                set: { sync.setSetting("theme", .string($0)) }
            )) {
                Text("System").tag("system")
                Text("Hell").tag("light")
                Text("Dunkel").tag("dark")
            }
            .disabled(!sync.paired)

            HStack {
                Label("Standortfreigabe", systemImage: "location.circle")
                Spacer()
                Text(authLabel(model.authStatus))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(model.hasAlwaysPermission ? .green : .orange)
            }

            if !model.hasAlwaysPermission {
                Button {
                    if model.authStatus == .authorizedWhenInUse || model.authStatus == .notDetermined {
                        model.requestAlwaysPermission()
                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("„Immer“ für Hintergrund-Live erlauben", systemImage: "gear")
                }
            }
        }
    }

    // MARK: - Aufnahme-Automatik

    private var automaticSection: some View {
        Section {
            Toggle("Akku-Automatik im Stand", isOn: $model.savesBattery)
            Toggle("Verkehrsmittel erkennen", isOn: $model.detectsModes)
            Picker("Automatischer Start", selection: $model.autoStart) {
                Text("Aus").tag(AutoStart.Setting.off)
                Text("Nachfragen").tag(AutoStart.Setting.ask)
                Text("Starten").tag(AutoStart.Setting.start)
            }
            if model.autoStart != .off && !model.hasAlwaysPermission {
                Label("Braucht die Standortfreigabe „Immer“.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            NavigationLink { RecordingLogsView(model: model) } label: {
                Label("Aufnahme-Protokoll", systemImage: "doc.text.magnifyingglass")
            }
            NavigationLink { NoticesView() } label: { Label("Mitteilungen", systemImage: "bell") }
        } header: {
            Text("Automatik und Protokoll")
        } footer: {
            Text("iOS weckt die App erst nach etwa 100 bis 500 m Bewegung. Der Anfang eines Wegs fehlt deshalb beim automatischen Start. Automatische Aufnahmen werden nicht live gesendet und enden nach 20 Minuten an einem Ort. Mit dem Profil „Präzision“ wird im Stand nicht gedrosselt.")
        }
    }

    // MARK: - Section 6: Erweiterte Empfänger

    private var legacyServerSection: some View {
        Section {
            NavigationLink {
                LegacyServerView(model: model)
            } label: {
                HStack {
                    Label("Eigener Fremdserver", systemImage: "server.rack")
                    Spacer()
                    Text(model.legacyServerEnabled ? "Aktiv" : "Aus")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Erweiterte Empfänger")
        } footer: {
            Text("Optionaler HTTPS-Endpunkt zusätzlich zum LH2GPX-Webkonto. Standardmäßig deaktiviert.")
        }
    }

    private func authLabel(_ status: CLAuthorizationStatus) -> String {
        switch status {
        case .authorizedAlways: return "Immer (Hintergrund aktiv)"
        case .authorizedWhenInUse: return "Nur beim Verwenden"
        case .denied, .restricted: return "Blockiert"
        case .notDetermined: return "Nicht gefragt"
        @unknown default: return "Unbekannt"
        }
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
                var totalTracks = 0
                var totalPoints = 0
                var errors: [String] = []
                for url in urls {
                    switch await sync.importFile(url: url) {
                    case .success(let res):
                        totalTracks += res.tracks
                        totalPoints += res.points
                    case .failure(let err):
                        errors.append("\(url.lastPathComponent): \(err.localizedDescription)")
                    }
                }
                if totalPoints > 0 {
                    importResultTitle = "Import erfolgreich"
                    var text = "\(totalTracks) Strecke(n) mit \(totalPoints.formatted()) Punkten wurden an den Server übertragen."
                    if !errors.isEmpty { text += "\n\nHinweise:\n" + errors.joined(separator: "\n") }
                    importResultMessage = text
                } else {
                    importResultTitle = "Import fehlgeschlagen"
                    importResultMessage = errors.isEmpty ? "Keine gültigen GPS-Punkte gefunden." : errors.joined(separator: "\n")
                }
                showImportAlert = true
            }
        }
    }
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
