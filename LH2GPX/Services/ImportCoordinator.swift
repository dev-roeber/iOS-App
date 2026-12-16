import BackgroundTasks
import Foundation
import CoreData
import LH2GPXCore
import Observation
import SwiftData

@Observable
@MainActor
final class ImportCoordinator {
    static let shared = ImportCoordinator()
    private(set) var busy = false
    private(set) var cancelling = false
    private(set) var snapshot = ImportSnapshot()
    private(set) var message:String?
    private(set) var backgroundSupported = false
    private(set) var recoveryAvailable = false
    private(set) var recoveryError = false
    private(set) var previewApproved = false
    private(set) var cloudStatus = ""
    private(set) var cloudUpdated:Date?
    private(set) var history:[ImportHistoryEntry] = []
    private(set) var benchmarkRunning = false
    private(set) var benchmarkSample:ImportBenchmark.Sample?
    private(set) var benchmarkResult:ImportBenchmark.Result?
    private(set) var benchmarkMessage:String?
    @ObservationIgnored private var benchmarkWorker:Task<ImportBenchmark.Result,Error>?
    @ObservationIgnored private var inspected = false
    @ObservationIgnored private var historyLoaded = false
    @ObservationIgnored private var resumeJob = false
    @ObservationIgnored private var worker:Task<ImportSummary,Error>?
    @ObservationIgnored private var systemTask:BGContinuedProcessingTask?
    @ObservationIgnored private var systemIdentifier:String?
    @ObservationIgnored private var generation = UUID()
    private var de:Bool { Locale.current.language.languageCode == .german }

    func start(urls:[URL],google:Bool,replace:Bool,container:ModelContainer) {
        guard !DataResetCoordinator.shared.busy,!busy,!benchmarkRunning,!urls.isEmpty else { return }
        refreshRecovery()
        guard !recoveryAvailable,!recoveryError else {
            message = de ? "Bitte setze den vorbereiteten Import fort oder verwirf ihn zuerst." : "Resume or discard the prepared import first."
            return
        }
        launch(urls:urls,google:google,replace:replace,container:container,resume:false)
    }

    func inspectOnLaunch(container:ModelContainer) async {
        guard !inspected else { return }
        inspected = true
        loadHistory()
        refreshRecovery()
        // Only a previously approved merge, interrupted without a recorded
        // pause, may resume automatically. Off by default.
        if UserDefaults.standard.bool(forKey:"import.autoResume"),!CloudKitSchema.isPending,
           await ImportService.canAutoResume(),!busy {
            resume(container:container)
        }
    }

    func refreshRecovery() {
        guard !busy else { return }
        do {
            recoveryAvailable = try ImportService.pendingFolder() != nil
            recoveryError = false
        } catch { recoveryAvailable = false; recoveryError = true }
    }
    func resume(container:ModelContainer) {
        guard !DataResetCoordinator.shared.busy,!busy,!benchmarkRunning else { return }
        refreshRecovery()
        guard recoveryAvailable else { return }
        launch(urls:[],google:false,replace:false,container:container,resume:true)
    }
    func discardRecovery() {
        guard !busy else { return }
        do {
            try ImportService.discardRecovery()
            refreshRecovery()
            message = de ? "Zwischenablage verworfen. Gespeicherte Daten bleiben erhalten." : "Staging discarded. Saved data is retained."
        } catch { message = explain(error) }
    }
    func approvePreview() {
        guard busy,snapshot.phase == .preview,!cancelling else { return }
        previewApproved = true
    }
    private func waitForPreview(token:UUID) async throws {
        while generation == token && !previewApproved {
            try Task.checkCancellation()
            try await Task.sleep(for:.milliseconds(150))
        }
        try Task.checkCancellation()
        guard generation == token else { throw CancellationError() }
    }

    private func launch(urls:[URL],google:Bool,replace:Bool,container:ModelContainer,resume:Bool) {
        guard !DataResetCoordinator.shared.busy,!busy,!benchmarkRunning else { return }
        loadHistory()
        guard !LocationRecorder.shared.isRecording,!LocationRecorder.shared.isFinalizing, !LocationRecorder.shared.recoveryPending, !LocationRecorder.hasDraft else {
            message = de ? "Bitte beende die Aufnahme oder kläre den Aufnahme-Entwurf. Der Import wurde nicht gestartet." : "Finish recording or resolve the recording draft first. The import did not start."
            return
        }
        busy = true; cancelling = false; message = nil
        previewApproved = false; resumeJob = resume
        snapshot = ImportSnapshot(files:urls.count)
        backgroundSupported = false
        let token = UUID()
        generation = token
        // New dynamic identifier per job, no repeated static registration.
        let identifier = (Bundle.main.bundleIdentifier ?? "de.roeber.LH2GPXWrapper") + ".import." + token.uuidString
        systemIdentifier = identifier
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier:identifier,using:.main) { task in
            // The scheduler invokes this callback on the explicitly supplied main queue.
            MainActor.assumeIsolated {
                guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success:false); return }
                Self.shared.attach(task,token:token)
            }
        }
        if registered {
            let request = BGContinuedProcessingTaskRequest(identifier:identifier,
                title:de ? "LH2GPX · Import" : "LH2GPX · Import",
                subtitle:de ? "Standortdateien verarbeiten" : "Processing location files")
            request.strategy = .fail
            do { try BGTaskScheduler.shared.submit(request); backgroundSupported = true }
            catch { systemIdentifier = nil }
        } else { systemIdentifier = nil }

        let (stream,continuation) = AsyncStream<ImportSnapshot>.makeStream(bufferingPolicy:.bufferingNewest(1))
        let worker = Task.detached(priority:.utility) {
            defer { continuation.finish() }
            if resume {
                return try await ImportService.resume(container:container) { continuation.yield($0) }
            }
            return try await ImportService.run(urls:urls,google:google,replace:replace,container:container,
                approve:{ try await Self.shared.waitForPreview(token:token) }) { continuation.yield($0) }
        }
        self.worker = worker
        Task {
            for await progress in stream {
                guard generation == token else { return }
                snapshot = progress
                updateSystemProgress()
            }
            do {
                let summary = try await worker.value
                snapshot.summary = summary
                snapshot.phase = .indexing
                message = de ? "Import abgeschlossen. Alle angezeigten Speicherungen sind lokal bestätigt." : "Import complete. Reported saves are confirmed locally."
                finishSystem(success:true)
                // No parallel indexing during the write phase.
                snapshot.phase = .indexing
                await SpotlightService.reindexRecent()
                snapshot.phase = .done
                snapshot.overallFraction = 1
            } catch {
                if error is CancellationError {
                    snapshot.phase = .cancelled
                    message = snapshot.recovery
                        ? (de ? "Import angehalten. Wiederaufnahme möglich; gespeicherte Tage bleiben erhalten." : "Import paused. Resume is available; saved days are retained.")
                        : (de ? "Import abgebrochen. Bereits gespeicherte Tage bleiben erhalten." : "Import cancelled. Previously saved days are retained.")
                } else {
                    snapshot.phase = .failed
                    message = explain(error)
                }
                finishSystem(success:false)
            }
            self.worker = nil
            let entry = ImportHistoryEntry(date:.now,status:snapshot.phase == .done ? "done" : snapshot.phase == .cancelled ? "cancelled" : "failed",
                counts:snapshot.summary,files:snapshot.files,elapsed:snapshot.elapsed,resumed:resumeJob,countsMayDiffer:snapshot.recoveryCountsMayDiffer)
            history.insert(entry,at:0)
            history = Array(history.prefix(30))
            saveHistory()
            busy = false; cancelling = false
            refreshRecovery()
        }
    }

    func runBenchmark(points:Int) {
        guard !DataResetCoordinator.shared.busy,!busy,!benchmarkRunning,!LocationRecorder.shared.isRecording,!LocationRecorder.shared.isFinalizing else { return }
        benchmarkRunning = true; benchmarkResult = nil; benchmarkSample = nil; benchmarkMessage = nil
        let (stream,continuation) = AsyncStream<ImportBenchmark.Sample>.makeStream(bufferingPolicy:.bufferingNewest(1))
        let worker = Task.detached(priority:.utility) {
            defer { continuation.finish() }
            var last = ContinuousClock.now
            return try ImportBenchmark.run(points:points,check:{
                if ImportResourcePolicy.shouldSuspend(availableBytes:ImportService.memoryHeadroom()) { throw ImportService.Failure.memoryPressure }
            }) { sample in
                let now = ContinuousClock.now
                if last.duration(to:now) >= .milliseconds(250) || sample.points==sample.total {
                    continuation.yield(sample); last = now
                }
            }
        }
        benchmarkWorker = worker
        Task {
            for await sample in stream { benchmarkSample = sample }
            do { benchmarkResult = try await worker.value }
            catch { benchmarkMessage = error is CancellationError ? (de ? "Benchmark abgebrochen." : "Benchmark cancelled.") : explain(error) }
            benchmarkWorker = nil; benchmarkRunning = false
        }
    }
    func cancelBenchmark() { benchmarkWorker?.cancel() }

    private func loadHistory() {
        guard !historyLoaded else { return }
        historyLoaded = true
        if let data = UserDefaults.standard.data(forKey:"import.history.v1"),data.count<256*1024,
           let entries = try? JSONDecoder().decode([ImportHistoryEntry].self,from:data) {
            history = Array(entries.prefix(30))
        }
    }
    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) { UserDefaults.standard.set(data,forKey:"import.history.v1") }
    }
    func clearHistory() {
        guard !busy else { return }
        history = []
        UserDefaults.standard.removeObject(forKey:"import.history.v1")
    }
    func cloudEvent(_ notification:Notification) {
        guard AppSettings.iCloudSyncEnabled,
              let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey] as? NSPersistentCloudKitContainer.Event,
              event.type == .export else { return }
        cloudUpdated = .now
        if event.endDate == nil { cloudStatus = de ? "CloudKit-Export läuft" : "CloudKit export in progress" }
        else if event.succeeded { cloudStatus = de ? "CloudKit-Exportereignis erfolgreich" : "CloudKit export event succeeded" }
        else { cloudStatus = de ? "CloudKit-Exportereignis nicht erfolgreich" : "CloudKit export event failed" }
    }

    private func attach(_ task:BGContinuedProcessingTask,token:UUID) {
        guard busy,generation == token,systemIdentifier != nil else { task.setTaskCompleted(success:false); return }
        systemTask = task
        task.progress.totalUnitCount = 10_000
        task.expirationHandler = {
            Task { @MainActor in
                guard Self.shared.generation == token else { return }
                Self.shared.cancel()
            }
        }
        updateSystemProgress()
    }
    private func updateSystemProgress() {
        guard let systemTask else { return }
        systemTask.progress.completedUnitCount = max(systemTask.progress.completedUnitCount,Int64(snapshot.overallFraction*10_000))
    }
    private func finishSystem(success:Bool) {
        if success { systemTask?.progress.completedUnitCount = 10_000 }
        systemTask?.setTaskCompleted(success:success)
        systemTask = nil
        if let identifier = systemIdentifier { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:identifier) }
        systemIdentifier = nil
    }
    func cancel() {
        guard busy,!cancelling,snapshot.phase != .indexing else { return }
        cancelling = true
        worker?.cancel()
    }
    func dismissResult() { if !busy { message = nil } }

    func selectionError() {
        if !busy { message = de ? "Dateiauswahl fehlgeschlagen." : "File selection failed." }
    }
    private func explain(_ error:Error) -> String {
        if error is TimelineArchive.Failure {
            return de ? "ZIP ungültig, mehrdeutig, zu groß oder nicht vollständig lesbar." : "ZIP is invalid, ambiguous, too large or unreadable."
        }
        if let failure = error as? ImportService.Failure {
            switch failure {
            case .noRecords: return de ? "Keine importierbaren Daten gefunden." : "No importable records found."
            case .unsafeReplacement: return de ? "Ersetzen abgebrochen: Einige Einträge konnten nicht gelesen werden. Vorhandene Daten bleiben unverändert." : "Replacement stopped: some entries were unreadable. Existing data remains unchanged."
            case .unsupportedSize: return de ? "Datei leer, nicht verfügbar oder über 2 GiB." : "File empty, unavailable or larger than 2 GiB."
            case .tooManyFiles: return de ? "Maximal 128 Dateien pro Import." : "At most 128 files per import."
            case .recoveryPending: return de ? "Ein vorbereiteter Import ist noch vorhanden." : "A prepared import is pending."
            case .memoryPressure: return de ? "Zu wenig verfügbarer Prozessspeicher. Import angehalten; vorhandener Checkpoint bleibt erhalten." : "Insufficient process memory. Import stopped; any existing checkpoint is retained."
            case .duplicateDay: return de ? "Mehrere vorhandene Datenbanktage mit demselben Datum. Speicherung sicher gestoppt (DB-01)." : "Multiple existing database days share the same date. Saving stopped safely (DB-01)."
            case .invalidFile: return de ? "Nicht unterstütztes Dateiformat." : "Unsupported file format."
            }
        }
        if let failure = error as? ImportStaging.ValidationFailure {
            let code = "VAL-" + failure.reason.rawValue
            return de ? "Integritätsprüfung: ungültiger Datensatz Nr. \(failure.record) im Tagesbatch (\(code)). Keine weiteren Tage gespeichert." :
                        "Integrity check: invalid record #\(failure.record) in day batch (\(code)). No further days saved."
        }
        if let failure = error as? ImportStaging.Failure {
            switch failure {
            case .limits: return de ? "Sicherheitslimit der Importablage erreicht. Teile die Dateien in kleinere Zeiträume auf." : "Import staging limit reached. Split files into smaller date ranges."
            case .diskSpace: return de ? "Zu wenig freier Speicherplatz für die Importablage." : "Insufficient free space for import staging."
            case .corrupt: return de ? "Importablage oder Checkpoint konnte nicht eindeutig geprüft werden (STG-01). Keine weiteren Tage gespeichert." : "Staging or checkpoint could not be verified (STG-01). No further days saved."
            }
        }
        let ns = error as NSError
        // Only a numeric error code; localizedDescription/userInfo may contain private paths.
        return de ? "Datei oder Speicherung fehlgeschlagen (IO-\(ns.code)). Bereits gespeicherte Tage bleiben erhalten." : "File or database save failed (IO-\(ns.code)). Previously saved days are retained."
    }
}


nonisolated struct ImportHistoryEntry: Codable, Identifiable, Sendable {
    var id = UUID()
    let date:Date
    let status:String
    let counts:ImportSummary
    let files:Int
    let elapsed:Double
    let resumed:Bool
    let countsMayDiffer:Bool?
}
