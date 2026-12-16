import Foundation
import SwiftData

/// Baut den SwiftData-Container. Mit aktivem Sync landen alle Daten
/// automatisch im privaten CloudKit-Container des Nutzers.
enum DataStore {
    nonisolated static let cloudKitContainerID = "iCloud.de.roeber.LH2GPXWrapper"
    static let schema = Schema([Day.self, Track.self, Visit.self])

    /// Ein Container für App und Kurzbefehle. Während einer angeforderten
    /// Schema-Einrichtung startet er ohne Sync.
    private static var opened: ModelContainer?
    static var shared: ModelContainer? { opened }

    static func require() throws -> ModelContainer {
        if let opened { return opened }
        #if DEBUG && targetEnvironment(simulator)
        if AppSettings.uiTestMode {
            let config = ModelConfiguration(schema:schema,isStoredInMemoryOnly:true,cloudKitDatabase:.none)
            let container = try ModelContainer(for:schema,configurations:config)
            if ProcessInfo.processInfo.arguments.contains("--seed-synthetic") { SampleData.insert(into:container.mainContext) }
            opened = container
            return container
        }
        #endif
        let container = try makeContainer(syncEnabled: AppSettings.iCloudSyncEnabled && !CloudKitSchema.isPending)
        opened = container
        return container
    }

    static func makeContainer(syncEnabled: Bool) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema,
            cloudKitDatabase: syncEnabled ? .private(cloudKitContainerID) : .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    /// No implicit fallback store or destructive repair. Report every error.
    static func deleteAll(in context: ModelContext) throws {
        let writer = ModelContext(context.container)
        writer.autosaveEnabled = false
        do {
            for day in try writer.fetch(FetchDescriptor<Day>()) { writer.delete(day) }
            for track in try writer.fetch(FetchDescriptor<Track>(predicate: #Predicate { $0.day == nil })) { writer.delete(track) }
            for visit in try writer.fetch(FetchDescriptor<Visit>(predicate: #Predicate { $0.day == nil })) { writer.delete(visit) }
            try writer.save()
        } catch { writer.rollback(); throw error }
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
