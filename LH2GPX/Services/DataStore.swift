import Foundation
import SwiftData

/// Baut den SwiftData-Container. Mit aktivem Sync landen alle Daten
/// automatisch im privaten CloudKit-Container des Nutzers.
enum DataStore {
    nonisolated static let cloudKitContainerID = "iCloud.de.roeber.LH2GPXWrapper"
    static let schema = Schema([Day.self, Track.self, Visit.self])

    /// Ein Container für App und Kurzbefehle. Während einer angeforderten
    /// Schema-Einrichtung startet er ohne Sync.
    static let shared: ModelContainer = makeContainer(
        syncEnabled: AppSettings.iCloudSyncEnabled && !CloudKitSchema.isPending
    )

    static func makeContainer(syncEnabled: Bool) -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            cloudKitDatabase: syncEnabled ? .private(cloudKitContainerID) : .none
        )
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // Ohne lokale Datenbank ist die App nicht nutzbar. Der Fehler soll
            // in der Entwicklung sofort auffallen statt still Daten zu verlieren.
            fatalError("SwiftData-Container konnte nicht erstellt werden: \(error)")
        }
    }

    /// Einzeln löschen statt Batch-Delete: nur so übernimmt der CloudKit-Sync die Löschung.
    static func deleteAll(in context: ModelContext) {
        for day in (try? context.fetch(FetchDescriptor<Day>())) ?? [] {
            context.delete(day) // Wege und Orte folgen per Cascade
        }
        for track in (try? context.fetch(FetchDescriptor<Track>(predicate: #Predicate { $0.day == nil }))) ?? [] {
            context.delete(track)
        }
        try? context.save()
    }
}

/// Einstellungen (UserDefaults). Schlüssel sind nonisolated, weil auch
/// Hintergrund-Code (Formatierung, Aufnahme, Intents) sie liest.
nonisolated enum AppSettings {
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
