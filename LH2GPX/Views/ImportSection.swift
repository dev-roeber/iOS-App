import Charts
import LH2GPXCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The global coordinator keeps progress alive when navigating away.
struct ImportSection: View {
    @Environment(\.modelContext) private var context
    private let importer = ImportCoordinator.shared
    @State private var showingGoogleImporter = false
    @State private var showingGPXImporter = false
    @State private var showingHelp = false
    @State private var replace = false
    @State private var confirmReplacement = false
    @State private var pendingURLs:[URL] = []
    @State private var showDetails = false
    @State private var confirmDiscard = false
    @AppStorage("import.autoResume") private var autoResume = false
    private var de:Bool { Locale.current.language.languageCode == .german }

    var body: some View {
        Section {
            Button { showingGoogleImporter = true } label: {
                Label(de ? "Google-Zeitachse · JSON / ZIP" : "Google Timeline · JSON / ZIP",systemImage:"square.and.arrow.down")
            }
            .disabled(importer.busy || importer.benchmarkRunning || importer.recoveryAvailable || importer.recoveryError)
            .fileImporter(isPresented:$showingGoogleImporter,allowedContentTypes:[.json,.zip],allowsMultipleSelection:true) { result in
                switch result {
                case .success(let urls):
                    guard !urls.isEmpty else { return }
                    if replace { pendingURLs = urls; confirmReplacement = true }
                    else { importer.start(urls:urls,google:true,replace:false,container:context.container); showDetails = true }
                case .failure: importer.selectionError()
                }
            }
            Button { showingGPXImporter = true } label: {
                Label(de ? "GPX · Tracks und Wegpunkte" : "GPX · tracks and waypoints",systemImage:"doc.badge.plus")
            }
            .disabled(importer.busy || importer.benchmarkRunning || importer.recoveryAvailable || importer.recoveryError)
            .fileImporter(isPresented:$showingGPXImporter,allowedContentTypes:[.gpx],allowsMultipleSelection:true) { result in
                switch result {
                case .success(let urls):
                    importer.start(urls:urls,google:false,replace:false,container:context.container)
                    showDetails = true
                case .failure: importer.selectionError()
                }
            }
            Toggle(de ? "Google-Tage ersetzen" : "Replace Google days",isOn:$replace)
                .disabled(importer.busy)
            Text(replace
                 ? (de ? "Ersetzt Google-Daten aller betroffenen Tage erst nach Dateiprüfung. Eigene Aufnahmen und GPX bleiben erhalten." : "Replaces Google data for affected days after validation. Own recordings and GPX are retained.")
                 : (de ? "Zusammenführen: vorhandene Daten bleiben, exakte Duplikate werden übersprungen." : "Merge: existing data is retained, exact duplicates are skipped."))
                .font(.caption).foregroundStyle(.secondary)
            if importer.recoveryAvailable || importer.recoveryError {
                Label(de ? "Unterbrochener Import vorhanden" : "Interrupted import available",systemImage:"arrow.clockwise.circle")
                if importer.recoveryAvailable {
                    Button(de ? "Import fortsetzen" : "Resume import") {
                        importer.resume(container:context.container); showDetails = true
                    }.disabled(importer.busy || importer.benchmarkRunning)
                }
                Button(de ? "Zwischenablage verwerfen" : "Discard staging",role:.destructive) {
                    confirmDiscard = true
                }.disabled(importer.busy)
            }
            Toggle(de ? "Nach Absturz automatisch fortsetzen" : "Resume automatically after crash",isOn:$autoResume)
                .disabled(importer.busy)
            Text(de ? "Nur zuvor bestätigte Zusammenführungen nach abgeschlossener Dateiprüfung. Kein automatisches Ersetzen, keine Wiederaufnahme vor der Prüfung." : "Only previously approved merge jobs after validation. No automatic replacement or resume before validation.")
                .font(.caption).foregroundStyle(.secondary)
            if importer.busy || importer.message != nil || !importer.history.isEmpty {
                resultButton
            }
            Button { showDetails = true } label: {
                Label(de ? "Import-Diagnose und Benchmark" : "Import diagnostics and benchmark",systemImage:"gauge.with.dots.needle.67percent")
            }
            Button { showingHelp = true } label: {
                Label(de ? "Import-Hilfe" : "Import help",systemImage:"questionmark.circle")
            }
        } header: { Text("Import") }
        footer: { Text(de ? "Bis zu 128 Dateien. Prüfung vor dem Schreiben, danach tageweise gespeichert. Die App bleibt benutzbar; iOS kann Hintergrundarbeit begrenzen." : "Up to 128 files. Validation before writing, then day-by-day saves. The app remains usable; iOS may limit background work.") }
        .confirmationDialog(de ? "Google-Daten ersetzen?" : "Replace Google data?",isPresented:$confirmReplacement,titleVisibility:.visible) {
            Button(de ? "Ersetzen und importieren" : "Replace and import",role:.destructive) {
                importer.start(urls:pendingURLs,google:true,replace:true,container:context.container)
                pendingURLs = []
                showDetails = true
            }
            Button(de ? "Abbrechen" : "Cancel",role:.cancel) { pendingURLs = [] }
        } message: { Text(de ? "Alte Google-Daten der betroffenen Tage werden gelöscht, auch wenn sie in den gewählten Dateien fehlen. Bei einem Abbruch bleiben bereits gespeicherte Tage erhalten." : "Old Google data on affected days is deleted even if absent from the selected files. Already saved days remain if cancelled.") }
        .confirmationDialog(de ? "Vorbereitete Daten verwerfen?" : "Discard prepared data?",isPresented:$confirmDiscard) {
            Button(de ? "Verwerfen" : "Discard",role:.destructive) { importer.discardRecovery() }
        } message: { Text(de ? "Bereits gespeicherte Tage werden nicht gelöscht." : "Already saved days are not deleted.") }
        .onAppear { importer.refreshRecovery() }
        .sheet(isPresented:$showDetails) {
            ImportDashboard()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented:$showingHelp) {
            ExportHelpView().presentationDetents([.medium,.large])
        }
    }
    private var resultCaption:String {
        let snapshot = importer.snapshot
        if snapshot.files>0 {
            return "\(snapshot.summary.days.formatted()) / \(snapshot.preparedDays.formatted())" + (de ? " Tage gespeichert" : " days saved")
        }
        if let last = importer.history.first {
            return last.date.formatted(date:.abbreviated,time:.shortened) + " · " + last.counts.days.formatted() + (de ? " Tage" : " days")
        }
        return ""
    }
    private var resultButton:some View {
        Button { showDetails = true } label: {
            HStack {
                if importer.busy { ProgressView() }
                else { Image(systemName:importer.snapshot.phase == .done ? "checkmark.circle.fill" : "info.circle") }
                VStack(alignment:.leading,spacing:4) {
                    Text(importer.busy ? (de ? "Import-Fortschritt" : "Import progress") : (de ? "Letzter Import" : "Last import")).font(.headline)
                    if importer.snapshot.files>0 { ProgressView(value:importer.snapshot.overallFraction) }
                    Text(resultCaption).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName:"chevron.right").font(.caption)
            }
        }
    }

}

struct ImportDashboard: View {
    @Environment(\.motionPolicy) private var motion
    private struct Telemetry: Identifiable {
        let elapsed: Double
        let rate: Double?
        let memory: Double?
        var id: Double { elapsed }
    }
    @State private var telemetry: [Telemetry] = []
    private let importer = ImportCoordinator.shared
    @Environment(\.dismiss) private var dismiss
    @State private var benchmarkPoints = 2_000_000
    private var de:Bool { Locale.current.language.languageCode == .german }
    private var progress:ImportSnapshot { importer.snapshot }
    private var phase:String {
        phaseTitle(progress.phase)
    }
    private func phaseTitle(_ value:ImportSnapshot.Phase)->String {
        switch value {
        case .preparing: de ? "Vorbereitung" : "Preparing"
        case .extracting: de ? "ZIP entpacken und prüfen" : "Extracting and verifying ZIP"
        case .scanning: de ? "Datei lesen und validieren" : "Reading and validating file"
        case .validating: de ? "Zwischenablage prüfen" : "Validating staged data"
        case .preview: de ? "Geprüft · Freigabe erforderlich" : "Validated · approval required"
        case .saving: de ? "Tage speichern" : "Saving days"
        case .indexing: de ? "Suchindex" : "Search index"
        case .done: de ? "Abgeschlossen" : "Complete"
        case .failed: de ? "Fehlgeschlagen" : "Failed"
        case .cancelled: de ? "Abgebrochen" : "Cancelled"
        }
    }
    private func bytes(_ n:Int64) -> String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
    private var elapsed:String {
        let n = Int(max(0,progress.elapsed))
        return String(format:"%02d:%02d:%02d",n/3600,(n%3600)/60,n%60)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    progressCard
                    telemetryCard
                    preparedCard
                    previewCard
                    savedCard
                    cloudCard
                    historyCard
                    benchmarkCard
                    if importer.busy && progress.phase != .indexing {
                        Button(role:.destructive) { importer.cancel() } label: {
                            Label(importer.cancelling ? (de ? "Abbruch läuft …" : "Cancelling …") : (progress.recovery ? (de ? "Import pausieren" : "Pause import") : (de ? "Import abbrechen" : "Cancel import")),systemImage:"xmark.circle")
                                .frame(maxWidth:.infinity)
                        }
                        .buttonStyle(.bordered).disabled(importer.cancelling)
                    }
                }.padding(16)
            }
            .background(Theme.background)
            .onChange(of: progress.elapsed, initial: true) { _, elapsed in captureTelemetry(elapsed) }
            .onChange(of: importer.busy) { _, busy in if busy { telemetry.removeAll(keepingCapacity: true) } }
            .navigationTitle(de ? "Import-Cockpit" : "Import dashboard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button(de ? "Schließen" : "Close") { dismiss() } } }
        }
    }
    @ViewBuilder private var progressCard:some View {
        VStack(alignment:.leading,spacing:10) {
            Label(phase,systemImage:progress.phase == .failed ? "exclamationmark.triangle.fill" : progress.phase == .done ? "checkmark.circle.fill" : "arrow.down.circle")
                .font(.headline)
                .foregroundStyle(progress.phase == .failed ? Color.red : Color.primary)
            if let message = importer.message {
                Text(message).font(.subheadline)
                    .foregroundStyle(progress.phase == .failed ? Color.red : Color.primary)
            }
            if let failed = progress.failedPhase {
                LabeledContent(de ? "Letzte Phase" : "Last phase",value:phaseTitle(failed))
                if let batch = progress.activeBatch {
                    LabeledContent(de ? "Tagesbatch" : "Day batch",value:"\(batch) / \(progress.preparedDays)")
                }
            }
            if progress.files > 0 {
                HStack {
                    Text(de ? "Gesamtfortschritt · gewichtet" : "Overall progress · weighted").font(.caption.weight(.medium))
                    Spacer()
                    Text(progress.overallFraction.formatted(.percent.precision(.fractionLength(0)))).font(.headline).monospacedDigit()
                }
                ProgressView(value:progress.overallFraction).tint(Theme.accent)
                    .animation(motion.animation(.numeric), value: progress.overallFraction)
                Text(de ? "Arbeitsphasen, keine Zeitprognose" : "Work stages, not a time prediction").font(.caption2).foregroundStyle(.secondary)
            }
            if let fraction = progress.fraction {
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(.largeTitle,design:.rounded).weight(.bold)).monospacedDigit()
                ProgressView(value:fraction).tint(Theme.accent)
                Text(de ? "Fortschritt der aktuellen Phase" : "Progress of current phase").font(.caption).foregroundStyle(.secondary)
            } else if importer.busy {
                if motion.level >= .balanced { ProgressView() } else { Image(systemName: "hourglass") }
                Text(de ? "Laufende Verarbeitung · genaue Gesamtgröße noch unbekannt" : "Processing · exact total not yet known").font(.caption)
            }
            if progress.phase == .validating || progress.failedPhase == .validating {
                LabeledContent(de ? "Geprüfte Tagesbatches" : "Validated day batches",value:"\(progress.validatedDays) / \(progress.preparedDays)")
            }
            LabeledContent(de ? "Datei" : "File",value:"\(progress.file) / \(progress.files)")
            if !progress.filename.isEmpty { Text(progress.filename).font(.caption).lineLimit(2).foregroundStyle(.secondary) }
            if progress.totalBytes>0 {
                LabeledContent(de ? "Verarbeitet" : "Processed",value:bytes(progress.bytes)+" / "+bytes(progress.totalBytes))
                if progress.rate>0 && progress.rate.isFinite {
                    LabeledContent(de ? "Leserate" : "Read rate",value:bytes(Int64(min(progress.rate,Double(Int64.max/2))))+"/s")
                }
            }
            if progress.phase == .saving,progress.savedDaysPerSecond>0 {
                LabeledContent(de ? "Speicherrate" : "Save rate",value:progress.savedDaysPerSecond.formatted(.number.precision(.fractionLength(1)))+(de ? " Tage/s" : " days/s"))
                if let eta = progress.estimatedSaveSeconds,eta.isFinite,eta<604800 {
                    LabeledContent(de ? "Restzeit · Schätzung" : "Remaining · estimate",value:"~ "+String(Int(eta.rounded(.up)))+" s")
                }
            }
            LabeledContent(de ? "Gemessene Laufzeit" : "Measured elapsed time",value:elapsed)
            if importer.busy {
                if progress.lowPower || ["serious","critical"].contains(progress.thermal) {
                    Label(de ? "Schonmodus · reduzierte Schreiblast" : "Conservation mode · reduced write load",systemImage:"leaf")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let available = progress.availableMemory {
                    LabeledContent(de ? "Prozess-Speicherreserve" : "Process memory headroom",value:bytes(Int64(clamping:available)))
                }
                if progress.memoryPaused {
                    Label(de ? "Warte auf Speicherreserve" : "Waiting for memory headroom",systemImage:"pause.circle")
                        .foregroundStyle(.orange)
                }
                if progress.recovery {
                    Label(de ? "Wiederaufnahmepunkt vorhanden" : "Recovery checkpoint available",systemImage:"checkmark.shield")
                        .font(.caption)
                }
                Label(importer.backgroundSupported ? (de ? "iOS-Hintergrundauftrag angefragt" : "iOS background task requested") : (de ? "Hintergrundlauf nicht zugesichert" : "Background execution not guaranteed"),systemImage:"iphone")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.cardStyle()
    }

    private func captureTelemetry(_ elapsed: Double) {
        guard importer.busy, elapsed.isFinite, elapsed >= 0 else { return }
        if let last = telemetry.last, elapsed < last.elapsed { telemetry.removeAll(keepingCapacity: true) }
        guard telemetry.last.map({ elapsed - $0.elapsed >= 1 }) ?? true else { return }
        let reading = progress.phase == .scanning || progress.phase == .extracting || progress.phase == .preparing
        telemetry.append(Telemetry(elapsed: elapsed,
            rate: reading && progress.rate.isFinite && progress.rate >= 0 ? progress.rate / 1_048_576 : nil,
            memory: progress.availableMemory.map { Double($0) / 1_048_576 }))
        if telemetry.count > 60 { telemetry.removeFirst(telemetry.count - 60) }
    }

    @ViewBuilder private var telemetryCard: some View {
        if telemetry.count >= 2 {
            VStack(alignment: .leading, spacing: 10) {
                Label(de ? "Live-Messwerte" : "Live measurements", systemImage: "waveform.path.ecg").font(.headline)
                if telemetry.contains(where: { $0.rate != nil }) {
                    Text(de ? "Leserate · MiB/s" : "Read rate · MiB/s").font(.caption)
                    Chart {
                        ForEach(telemetry) { sample in
                            if let rate = sample.rate {
                                PointMark(x: .value("s", sample.elapsed), y: .value("MiB/s", rate)).foregroundStyle(Theme.accent)
                            }
                        }
                    }.frame(height: 110)
                }
                if telemetry.contains(where: { $0.memory != nil }) {
                    Text(de ? "Speicherreserve · MiB" : "Memory headroom · MiB").font(.caption)
                    Chart {
                        ForEach(telemetry) { sample in
                            if let memory = sample.memory {
                                PointMark(x: .value("s", sample.elapsed), y: .value("MiB", memory)).foregroundStyle(Theme.weather)
                            }
                        }
                    }.frame(height: 110)
                }
                Text(de ? "Bis zu 60 Messpunkte dieser Ansicht · Zeit in Sekunden" : "Up to 60 samples in this view · time in seconds")
                    .font(.caption2).foregroundStyle(.secondary)
            }.cardStyle()
        }
    }

    @ViewBuilder private var preparedCard:some View {
        Text(de ? "Vorbereitet" : "Prepared").font(.headline)
        if progress.isolatedPoints > 0 {
            Text(de ? "Einzelpunkt-Aufzeichnungen: \(progress.isolatedPoints.formatted()) (ohne Streckenlänge)" : "Single-point observations: \(progress.isolatedPoints.formatted()) (no route distance)")
                .font(.caption).foregroundStyle(.secondary)
        }
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
            metric(de ? "Datentage" : "Days",progress.preparedDays,"calendar")
            metric(de ? "Wege" : "Tracks",progress.preparedTracks,"point.topleft.down.to.point.bottomright.curvepath")
            metric(de ? "Trackpunkte*" : "Track points*",progress.preparedPoints,"location")
            metric(de ? "Orte / Wegpunkte" : "Places / waypoints",progress.preparedVisits,"mappin")
            metric(de ? "Gelesene Einträge" : "Read entries",progress.entries,"doc.text")
            metric(de ? "JSON ohne nutzbare Datensätze" : "JSON without usable records",progress.skipped,"exclamationmark.triangle")
            if progress.metadataEntries > 0 { metric(de ? "Davon reine Timeline-Metadaten" : "Of these: timeline metadata",progress.metadataEntries,"doc.text") }
            if progress.partialEntries > 0 { metric(de ? "Teilweise ungültige Einträge" : "Partially invalid entries",progress.partialEntries,"exclamationmark.triangle") }
            if progress.invalidGPXPoints > 0 { metric(de ? "Ungültige GPX-Punkte" : "Invalid GPX points",progress.invalidGPXPoints,"exclamationmark.triangle") }
            if progress.undatedGPXRecords > 0 { metric(de ? "GPX ohne Datum" : "Undated GPX records",progress.undatedGPXRecords,"calendar.badge.exclamationmark") }
            if progress.extremeTracks > 0 { metric(de ? "Unplausible Wegstrecken" : "Implausible track distances",progress.extremeTracks,"exclamationmark.shield") }
            if progress.untimedTracks > 0 { metric(de ? "Wege ohne prüfbare Dauer" : "Tracks without verifiable duration",progress.untimedTracks,"clock.badge.questionmark") }
        }
        Text((de ? "Erzeugte Ablagedaten: " : "Staged data written: ")+bytes(progress.stagedBytes))
            .font(.caption).foregroundStyle(.secondary)
    }
    @ViewBuilder private var previewCard:some View {
        if progress.phase == .preview {
            VStack(alignment:.leading,spacing:10) {
                Text(de ? "Importvorschau" : "Import preview").font(.headline)
                Text(de ? "Alle ausgewählten Dateien und Tagesbatches wurden geprüft. Noch keine Datenbankänderung. Duplikate werden erst beim Speichern ermittelt." : "All selected files and day batches have been validated. No database changes yet. Duplicates are identified during saving.")
                if progress.undatedGPXRecords > 0 {
                    Label(de ? "GPX ohne Zeitstempel wird dem Importtag zugeordnet. Die ursprünglichen Zeitstempel bleiben leer. Prüfe dies vor der Freigabe." : "Undated GPX records are assigned to the import day. Original timestamps remain empty. Review before approval.",systemImage:"calendar.badge.exclamationmark").foregroundStyle(.secondary)
                }
                if progress.invalidGPXPoints > 0 {
                    Label(de ? "Ungültige GPS-Punkte wurden ausgelassen. Lücken werden nicht verbunden." : "Invalid GPS points were omitted. Gaps are not connected.",systemImage:"exclamationmark.triangle").foregroundStyle(.secondary)
                }
                if progress.replace {
                    Text(de ? "Ersetzen: Google-Daten betroffener Tage werden gelöscht. Keine automatische Wiederaufnahme." : "Replacement deletes Google data on affected days. No automatic resume.").foregroundStyle(.orange)
                }
                Button { importer.approvePreview() } label: {
                    Label(de ? "Jetzt lokal speichern" : "Save locally now",systemImage:"checkmark.circle")
                        .frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).disabled(importer.previewApproved || importer.cancelling)
            }.cardStyle()
        }
    }
    @ViewBuilder private var savedCard:some View {
        Text(de ? "Lokal gespeichert" : "Saved locally").font(.headline)
        if progress.recoveryCountsMayDiffer {
            Text(de ? "Nach Wiederaufnahme können zuvor bestätigte Speicherungen als Duplikate gezählt werden. Die Daten bleiben erhalten; die Aufteilung neu/dupliziert ist nicht exakt rekonstruierbar." : "After recovery, prior committed records may count as duplicates. Data is retained; the new/duplicate breakdown cannot be reconstructed exactly.").font(.caption).foregroundStyle(.secondary)
        }
        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
            metric(de ? "Tage" : "Days",progress.summary.days,"calendar.badge.checkmark")
            metric(de ? "Neue Wege" : "New tracks",progress.summary.tracks,"checkmark.circle")
            metric(de ? "Neue Orte" : "New places",progress.summary.visits,"mappin.circle")
            metric(de ? "Trackpunkte*" : "Track points*",progress.summary.points,"location.circle")
            metric(de ? "Duplikate" : "Duplicates",progress.summary.duplicates,"square.on.square")
            metric(de ? "Ersetzte Objekte" : "Replaced objects",progress.summary.replaced,"arrow.triangle.2.circlepath")
            metric(de ? "Ähnliche Aufenthalte*" : "Similar visits*",progress.summary.similarVisits,"person.crop.circle.badge.questionmark")
        }
        Text(de ? "* Punkte innerhalb von Tracks, einschließlich Start–Ziel-Punkten und gemeinsamen Segmentenden. iCloud-Sync ist nicht Bestandteil des lokalen Fortschritts." : "* Track points, including endpoints and shared segment boundaries. Local progress does not measure iCloud sync.")
            .font(.caption).foregroundStyle(.secondary)
        Text(de ? "Ähnliche Aufenthalte werden nur gezählt, nicht automatisch zusammengeführt. Nach einem Absturz kann ein bereits gespeicherter Tag als Duplikate erneut geprüft werden; die Summen sind dann keine exakte Gesamtrechnung." : "Similar visits are counted, never merged automatically. After a crash a saved day may be replayed as duplicates; totals may not exactly describe the full job.")
            .font(.caption).foregroundStyle(.secondary)
    }
    @ViewBuilder private var cloudCard:some View {
        VStack(alignment:.leading,spacing:5) {
            Label("iCloud",systemImage:"icloud").font(.headline)
            Text(!AppSettings.iCloudSyncEnabled ? (de ? "Synchronisierung deaktiviert" : "Sync disabled") :
                 importer.cloudStatus.isEmpty ? (de ? "Noch kein Exportereignis beobachtet" : "No export event observed") : importer.cloudStatus)
            if let date = importer.cloudUpdated { Text(date.formatted()).font(.caption) }
            Text(de ? "Appweites CloudKit-Ereignis, keine Bestätigung dieses Imports oder eines Synchronisierungs-Prozentwerts." : "App-wide CloudKit event, not confirmation or a percentage for this import.").font(.caption).foregroundStyle(.secondary)
        }.cardStyle()
    }
    @ViewBuilder private var historyCard:some View {
        if !importer.history.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                Text(de ? "Letzte 30 Importläufe" : "Last 30 import runs").font(.headline)
                ForEach(importer.history) { entry in
                    VStack(alignment:.leading,spacing:3) {
                        Text(entry.date.formatted(date:.abbreviated,time:.shortened)).font(.subheadline.weight(.medium))
                        Text(historyCaption(entry))
                            .font(.caption)
                        if entry.resumed { Text(de ? "Fortgesetzt" : "Resumed").font(.caption2) }
                        if entry.countsMayDiffer == true { Text(de ? "Neu-/Duplikatzählung nach Wiederaufnahme nicht exakt." : "New/duplicate counts after recovery are approximate.").font(.caption2).foregroundStyle(.secondary) }
                    }
                    Divider()
                }
                Button(de ? "Importhistorie löschen" : "Clear import history",role:.destructive) { importer.clearHistory() }.disabled(importer.busy)
            }.cardStyle()
        }
    }
    @ViewBuilder private var benchmarkCard:some View {
        VStack(alignment:.leading,spacing:8) {
            Label(de ? "Geräte-Benchmark" : "Device benchmark",systemImage:"gauge.with.dots.needle.67percent").font(.headline)
            Text(de ? "Synthetische Daten, keine Änderung am Standortverlauf. Misst Core-Zwischenablage und Prüfung auf diesem Gerät, nicht SwiftData, iCloud oder Bildrate." : "Synthetic data, no location-history changes. Measures Core staging and validation on this device, not SwiftData, iCloud or frame rate.").font(.caption).foregroundStyle(.secondary)
            Picker(de ? "Punktzahl" : "Points",selection:$benchmarkPoints) {
                Text("100.000").tag(100_000)
                Text("1 Mio.").tag(1_000_000)
                Text("2 Mio.").tag(2_000_000)
                Text("5 Mio.").tag(5_000_000)
            }.disabled(importer.benchmarkRunning)
            if importer.benchmarkRunning {
                if let sample = importer.benchmarkSample {
                    ProgressView(value:Double(sample.points),total:Double(sample.total))
                    Text((sample.validating ? (de ? "Prüfen" : "Validating") : (de ? "Vorbereiten" : "Staging")) + " · " + sample.points.formatted() + " / " + sample.total.formatted()).font(.caption)
                } else { ProgressView() }
                Button(de ? "Benchmark abbrechen" : "Cancel benchmark",role:.destructive) { importer.cancelBenchmark() }
            } else {
                Button(de ? "Benchmark starten" : "Run benchmark") { importer.runBenchmark(points:benchmarkPoints) }
                    .buttonStyle(.bordered)
                    .disabled(importer.busy || LocationRecorder.shared.isRecording)
            }
            if let result = importer.benchmarkResult {
                LabeledContent(de ? "Punkte" : "Points",value:result.points.formatted())
                LabeledContent(de ? "Zwischenablage" : "Staging",value:bytes(result.bytes))
                LabeledContent(de ? "Vorbereitungszeit" : "Staging time",value:result.stagingSeconds.formatted(.number.precision(.fractionLength(2)))+" s")
                LabeledContent(de ? "Gesamtzeit" : "Total time",value:result.totalSeconds.formatted(.number.precision(.fractionLength(2)))+" s")
                LabeledContent(de ? "Durchsatz · Core" : "Throughput · Core",value:result.pointsPerSecond.formatted(.number.precision(.fractionLength(0)))+(de ? " Punkte/s" : " points/s"))
            }
            if let message = importer.benchmarkMessage { Text(message).font(.caption).foregroundStyle(.secondary) }
        }.cardStyle()
    }
    private func historyCaption(_ entry:ImportHistoryEntry)->String {
        let status:String
        switch entry.status {
        case "done": status = de ? "Abgeschlossen" : "Complete"
        case "cancelled": status = de ? "Abgebrochen" : "Cancelled"
        default: status = de ? "Fehlgeschlagen" : "Failed"
        }
        return status + " · " + String(entry.counts.days) + (de ? " Tage · " : " days · ") + String(entry.counts.tracks) + (de ? " Wege" : " tracks")
    }
    private func metric(_ label:String,_ count:Int,_ symbol:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Label(label,systemImage:symbol).font(.caption).foregroundStyle(Theme.ink2)
            Text(count.formatted()).font(.title2.weight(.semibold)).monospacedDigit()
                .contentTransition(motion.level >= .balanced ? .numericText() : .identity)
                .animation(motion.animation(.numeric), value: count)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
        .padding(12)
        .background(Theme.surface,in:.rect(cornerRadius:12))
        .accessibilityElement(children:.combine)
    }
}

private struct ExportHelpView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("iPhone") {
                    Text("Google Maps → Profilbild → Deine Zeitachse → Standort- und Datenschutzeinstellungen → Zeitachsendaten exportieren. In Dateien speichern.")
                }
                Section("Android") {
                    Text("Einstellungen → Standort → Standortdienste → Zeitachse → Zeitachsendaten exportieren.")
                }
                Section("Google Takeout") {
                    Text("Timeline.json, Records.json oder monatliche Semantic Location History-JSONs. ZIP mit genau einer erkennbaren Timeline-Datei; mehrdeutige Archive bitte entpacken und JSONs gemeinsam wählen.")
                }
                Section("GPX") {
                    Text("GPX 1.0/1.1: Tracks, Segmente, Routen und Wegpunkte. Dateien werden nacheinander geprüft.")
                }
            }.navigationTitle("Import-Hilfe").navigationBarTitleDisplayMode(.inline)
        }
    }
}
