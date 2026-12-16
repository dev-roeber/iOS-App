import Foundation
import Observation
import SwiftData

/// Baut den SwiftData-Container. Mit aktivem Sync landen alle Daten
/// automatisch im privaten CloudKit-Container des Nutzers.
enum DataStore {
    nonisolated static let cloudKitContainerID = "iCloud.de.roeber.LH2GPXWrapper"
    static let schema = Schema([Day.self, Track.self, Visit.self])

    /// Ein Container für App und Kurzbefehle. Während einer angeforderten
    /// Schema-Einrichtung startet er ohne Sync.
    private static var opened: ModelContainer?
    private(set) static var activeSyncEnabled = false

    static func require() throws -> ModelContainer {
        if let opened { return opened }
        #if DEBUG && targetEnvironment(simulator)
        if AppSettings.uiTestMode {
            let config = ModelConfiguration(schema:schema,isStoredInMemoryOnly:true,cloudKitDatabase:.none)
            let container = try ModelContainer(for:schema,configurations:config)
            if ProcessInfo.processInfo.arguments.contains("--seed-synthetic") { try SampleData.seed(into:container.mainContext) }
            opened = container
            return container
        }
        #endif
        let sync = AppSettings.iCloudSyncEnabled && !CloudKitSchema.isPending
        let container = try makeContainer(syncEnabled:sync)
        activeSyncEnabled = sync
        opened = container
        return container
    }

    static func makeContainer(syncEnabled: Bool) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema,
            cloudKitDatabase: syncEnabled ? .private(cloudKitContainerID) : .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    nonisolated struct DeleteResult: Sendable {
        var days = 0
        var orphanTracks = 0
        var orphanVisits = 0
        var errorCode: Int?
    }

    /// Small independently committed batches, not one huge MainActor transaction.
    /// A failed batch is rolled back; the returned counters describe committed work.
    @concurrent
    static func deleteAll(container: ModelContainer) async -> DeleteResult {
        var result = DeleteResult()
        do {
            while true {
                try Task.checkCancellation()
                let writer = ModelContext(container)
                writer.autosaveEnabled = false
                var descriptor = FetchDescriptor<Day>()
                descriptor.fetchLimit = 64
                let days = try writer.fetch(descriptor)
                if days.isEmpty { break }
                do {
                    for day in days { writer.delete(day) }
                    try writer.save()
                    result.days += days.count
                } catch { writer.rollback(); throw error }
                await Task.yield()
            }
            while true {
                try Task.checkCancellation()
                let writer = ModelContext(container)
                writer.autosaveEnabled = false
                var descriptor = FetchDescriptor<Track>(predicate:#Predicate { $0.day == nil })
                descriptor.fetchLimit = 128
                let tracks = try writer.fetch(descriptor)
                if tracks.isEmpty { break }
                do {
                    for track in tracks { writer.delete(track) }
                    try writer.save(); result.orphanTracks += tracks.count
                } catch { writer.rollback(); throw error }
                await Task.yield()
            }
            while true {
                try Task.checkCancellation()
                let writer = ModelContext(container)
                writer.autosaveEnabled = false
                var descriptor = FetchDescriptor<Visit>(predicate:#Predicate { $0.day == nil })
                descriptor.fetchLimit = 128
                let visits = try writer.fetch(descriptor)
                if visits.isEmpty { break }
                do {
                    for visit in visits { writer.delete(visit) }
                    try writer.save(); result.orphanVisits += visits.count
                } catch { writer.rollback(); throw error }
                await Task.yield()
            }
            // Remote sync may have added records while deleting. Do not claim
            // an empty store unless it has actually been checked.
            let check = ModelContext(container)
            if try check.fetchCount(FetchDescriptor<Day>()) != 0 ||
                check.fetchCount(FetchDescriptor<Track>()) != 0 ||
                check.fetchCount(FetchDescriptor<Visit>()) != 0 { throw CocoaError(.fileWriteUnknown) }
        } catch { result.errorCode = (error as NSError).code }
        return result
    }
}

/// Explicit user-authorized reset, with separate results for independent stores.
@Observable
final class DataResetCoordinator {
    static let shared = DataResetCoordinator()
    private(set) var busy = false
    var report: String? = !AppSettings.uiTestMode && UserDefaults.standard.bool(forKey:"dataReset.pending")
        ? String(localized:"Die vorherige Datenlöschung wurde unterbrochen. Prüfe den Bestand, bevor du erneut löschst.") : nil
    @ObservationIgnored private var worker: Task<Void,Never>?

    func start(container:ModelContainer) {
        guard !busy,!ImportCoordinator.shared.busy,!ImportCoordinator.shared.benchmarkRunning,
              !LocationRecorder.shared.isRecording,!LocationRecorder.shared.isFinalizing else { return }
        busy = true; report = nil
        if !AppSettings.uiTestMode { UserDefaults.standard.set(true,forKey:"dataReset.pending") }
        AppNavigation.shared.showAssistant = false
        if !AppSettings.uiTestMode { ProviderAccess.revoke() }
        worker = Task {
            var results:[String] = []
            func attempt(_ name:String,_ body:() throws -> Void) {
                do { try body(); results.append("✓ " + name) }
                catch { results.append("✗ " + name + " (IO-" + String((error as NSError).code) + ")") }
            }
            let database = await DataStore.deleteAll(container:container)
            let dayLabel = String(localized:"Datenbank · \(database.days) Tage gelöscht")
            results.append((database.errorCode == nil ? "✓ " : "✗ ") + dayLabel +
                (database.errorCode.map { " (IO-\($0))" } ?? ""))
            if !AppSettings.uiTestMode {
                attempt(String(localized:"Import-Zwischenablage")) { try ImportService.discardRecovery() }
                ImportCoordinator.shared.refreshRecovery()
                ImportCoordinator.shared.clearHistory()
                attempt(String(localized:"Gesprächsarchiv")) { try ChatArchive.clear() }
                attempt(String(localized:"Statistik-Cache")) { try StatsModel.CachedTotals.clear() }
                attempt(String(localized:"Wetter-Cache")) { try WeatherDetailService.clearCache(); try WeatherInsightService.clear() }
                attempt(String(localized:"Temporäre GPX-Dateien")) { try GPXExport.clearTemporaryFiles() }
                attempt(String(localized:"Aufnahme-Entwurf")) { try LocationRecorder.shared.deleteDraftForDataReset() }
                attempt(String(localized:"KI-Anbieterdaten")) { try ProviderAccess.clearAll() }
                do { try await SpotlightService.removeAll(); results.append("✓ Spotlight") }
                catch { results.append("✗ Spotlight (IO-" + String((error as NSError).code) + ")") }
            }
            report = results.joined(separator:"\n")
            if !AppSettings.uiTestMode { UserDefaults.standard.removeObject(forKey:"dataReset.pending") }
            busy = false; worker = nil
        }
    }
}

/// Einstellungen (UserDefaults). Schlüssel sind nonisolated, weil auch
/// Hintergrund-Code (Formatierung, Aufnahme, Intents) sie liest.
nonisolated enum AppSettings {
    static var uiTestMode: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--ui-smoke")
        #else
        false
        #endif
    }
    static let iCloudSyncKey = "iCloudSyncEnabled"
    static let contoursKey = "showContours"
    static let unitsKey = "units"
    static let mapStyleKey = "mapStyle"
    static let recordingModeKey = "recordingMode"
    static let recordingSpacingKey = "recordingSpacing"
    static let weatherEnabledKey = "weatherEnabled"
    static let mapWeatherKey = "showMapWeather"
    static let autoTitlesKey = "autoTitles"
    static let weatherInsightKey = "weatherInsight"
    static let spotlightKey = "spotlightIndex"
    static let autoPauseKey = "autoPause"
    static let photosKey = "showPhotos"
    static let onboardingDoneKey = "onboardingDone"

    static var autoPauseEnabled: Bool {
        UserDefaults.standard.object(forKey: autoPauseKey) as? Bool ?? true
    }

    static var iCloudSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: iCloudSyncKey) as? Bool ?? true
    }

    static var weatherEnabled: Bool {
        UserDefaults.standard.object(forKey: weatherEnabledKey) as? Bool ?? true
    }

    static var recordingMode: RecordingMode {
        RecordingMode(rawValue: UserDefaults.standard.string(forKey: recordingModeKey) ?? "") ?? .fitness
    }

    /// Mindestabstand zwischen zwei aufgezeichneten Punkten in Metern.
    static var recordingSpacing: Double {
        let value = UserDefaults.standard.double(forKey: recordingSpacingKey)
        return value > 0 ? value : 5
    }
}

nonisolated enum UnitPreference: String, CaseIterable, Identifiable {
    case system, metric, imperial
    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .system: "Wie System"
        case .metric: "Metrisch (km, °C)"
        case .imperial: "Imperial (mi, °F)"
        }
    }
}

nonisolated enum MapStyle: String, CaseIterable, Identifiable {
    case terrain, hybrid, satellite
    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .terrain: "Gelände"
        case .hybrid: "Hybrid"
        case .satellite: "Satellit"
        }
    }
}

/// Art der Aufnahme: steuert, wie Core Location Positionen filtert und vorhersagt.
nonisolated enum RecordingMode: String, CaseIterable, Identifiable {
    case fitness, car, other, airborne
    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .fitness: "Zu Fuß, Laufen, Rad"
        case .car: "Auto"
        case .other: "Bahn, Schiff, sonstige"
        case .airborne: "Flugzeug"
        }
    }
}
