import Foundation
import SwiftData

/// Baut den SwiftData-Container. Mit aktivem Sync landen alle Daten
/// automatisch im privaten CloudKit-Container des Nutzers.
enum DataStore {
    static let cloudKitContainerID = "iCloud.de.roeber.LH2GPXWrapper"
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
}

/// Einstellungen, die vor dem Erstellen des Containers gelesen werden müssen.
enum AppSettings {
    static let iCloudSyncKey = "iCloudSyncEnabled"
    static let contoursKey = "showContours"

    static var iCloudSyncEnabled: Bool {
        UserDefaults.standard.object(forKey: iCloudSyncKey) as? Bool ?? true
    }
}
