import BackgroundTasks
import Foundation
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
    @ObservationIgnored private var worker:Task<ImportSummary,Error>?
    @ObservationIgnored private var systemTask:BGContinuedProcessingTask?
    @ObservationIgnored private var systemIdentifier:String?
    @ObservationIgnored private var generation = UUID()
    private var de:Bool { Locale.current.language.languageCode == .german }

    func start(urls:[URL],google:Bool,replace:Bool,container:ModelContainer) {
        guard !busy,!urls.isEmpty else { return }
        guard !LocationRecorder.shared.isRecording else {
            message = de ? "Bitte beende zuerst die laufende Aufnahme. Der Import wurde nicht gestartet." : "Finish the active recording first. The import did not start."
            return
        }
        busy = true; cancelling = false; message = nil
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
            return try await ImportService.run(urls:urls,google:google,replace:replace,container:container) {
                continuation.yield($0)
            }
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
                snapshot.phase = .done
                message = de ? "Import abgeschlossen. Alle angezeigten Speicherungen sind lokal bestätigt." : "Import complete. Reported saves are confirmed locally."
                finishSystem(success:true)
                // No parallel indexing during the write phase.
                snapshot.phase = .indexing
                await SpotlightService.reindexRecent()
                snapshot.phase = .done
            } catch {
                if error is CancellationError {
                    snapshot.phase = .cancelled
                    message = de ? "Import abgebrochen. Bereits gespeicherte Tage bleiben erhalten." : "Import cancelled. Previously saved days are retained."
                } else {
                    snapshot.phase = .failed
                    message = explain(error)
                }
                finishSystem(success:false)
            }
            self.worker = nil
            busy = false; cancelling = false
        }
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
        // File completion (first half) + locally committed days (second).
        // A GPX stream has no exact byte offset; use completed files only.
        let part:Double
        switch snapshot.phase {
        case .preparing: part = (snapshot.fraction ?? 0)*0.25
        case .extracting: part = 0.25+(snapshot.fraction ?? 0)*0.25
        case .scanning: part = 0.5+(snapshot.fraction ?? 0)*0.5
        default: part = 1
        }
        let fileFraction = (Double(max(0,snapshot.file-1))+part)/Double(max(1,snapshot.files))
        let progress:Double
        switch snapshot.phase {
        case .preparing,.extracting,.scanning: progress = min(0.5,fileFraction*0.5)
        case .saving,.indexing: progress = 0.5+0.5*(snapshot.fraction ?? 0)
        case .done: progress = 1
        case .failed,.cancelled: return
        }
        systemTask.progress.completedUnitCount = max(systemTask.progress.completedUnitCount,Int64(progress*10_000))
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
            case .invalidFile: return de ? "Nicht unterstütztes Dateiformat." : "Unsupported file format."
            }
        }
        if let failure = error as? ImportStaging.Failure {
            switch failure {
            case .limits: return de ? "Sicherheitslimit der Importablage erreicht. Teile die Dateien in kleinere Zeiträume auf." : "Import staging limit reached. Split files into smaller date ranges."
            case .diskSpace: return de ? "Zu wenig freier Speicherplatz für die Importablage." : "Insufficient free space for import staging."
            case .corrupt: return de ? "Importablage oder Datenbank nicht eindeutig lesbar. Keine weiteren Tage gespeichert." : "Staging or database could not be read unambiguously. No further days saved."
            }
        }
        return de ? "Datei oder Speicherung fehlgeschlagen. Bereits gespeicherte Tage bleiben erhalten." : "File or database save failed. Previously saved days are retained."
    }
}
