import Foundation
import SwiftData

/// Baut den SwiftData-Container. Mit aktivem Sync landen alle Daten
/// automatisch im privaten CloudKit-Container des Nutzers.
enum DataStore {
    nonisolated static let cloudKitContainerID = "iCloud.de.roeber.LH2GPXWrapper"
    static let schema = Schema([Day.self, Track.self, Visit.self])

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

/// Einstellungen, die vor dem Erstellen des Containers gelesen werden müssen.
enum AppSettings {
    static let iCloudSyncKey = "iCloudSyncEnabled"
    static let contoursKey = "showContours"

    static var iCloudSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: iCloudSyncKey) as? Bool ?? true
    }
}
