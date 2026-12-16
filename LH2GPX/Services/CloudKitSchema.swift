import CoreData
import Foundation
import SwiftData

/// Legt das CloudKit-Schema (CD_Day, CD_Track, CD_Visit mit allen Feldern) an.
/// Funktioniert nur, wenn der Build die Development-Umgebung nutzt. Danach wird
/// das Schema in der CloudKit Console nach Production übertragen.
/// Nur in Debug-Builds aus Xcode sichtbar: TestFlight-/App-Store-Builds laufen
/// immer auf Production, der Export setzt die Umgebung fest (CKError 12/2006).
/// Läuft beim nächsten App-Start, solange der SwiftData-Sync für diesen Start
/// aus ist, damit sich zwei CloudKit-Spiegelungen nicht in die Quere kommen.
nonisolated enum CloudKitSchema {
    static var environment: String {
        Bundle.main.object(forInfoDictionaryKey: "LH2GPXCloudKitEnvironment") as? String ?? "Production"
    }

    static var isDevelopment: Bool { environment == "Development" }

    static let pendingKey = "cloudKitSchemaPending"
    static let resultKey = "cloudKitSchemaResult"

    /// Beim Start gelesen: Ist eine Einrichtung angefordert, startet SwiftData ohne Sync.
    static var isPending: Bool {
        isDevelopment && UserDefaults.standard.bool(forKey: pendingKey)
    }

    /// Führt eine angeforderte Einrichtung aus und legt das Ergebnis in den UserDefaults ab.
    static func runIfPending() async {
        guard isPending else { return }
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: pendingKey)
        defaults.set(String(localized: "Schema wird angelegt …"), forKey: resultKey)
        let result: String = await Task.detached {
            do {
                try initialize()
                return String(localized: "Schema angelegt. Jetzt in der CloudKit Console „Deploy Schema Changes“.")
            } catch {
                return String(localized: "Fehler: \(describe(error))")
            }
        }.value
        defaults.set(result, forKey: resultKey)
    }

    /// Fehler mit Domain, Code und allen verschachtelten Ursachen, damit man ihn melden kann.
    static func describe(_ error: Error, depth: Int = 0) -> String {
        let ns = error as NSError
        let indent = String(repeating: "  ", count: depth)
        var lines = ["\(indent)\(ns.domain) \(ns.code): \(ns.localizedDescription)"]
        for (key, value) in ns.userInfo.sorted(by: { $0.key < $1.key }) {
            switch value {
            case let nested as NSError:
                lines.append("\(indent)\(key):")
                if depth < 4 { lines.append(describe(nested, depth: depth + 1)) }
            case let list as [NSError]:
                lines.append("\(indent)\(key): \(list.count)")
                if depth < 4 { lines += list.prefix(5).map { describe($0, depth: depth + 1) } }
            default:
                lines.append("\(indent)\(key) = \(String(describing: value).prefix(400))")
            }
        }
        return lines.joined(separator: "\n")
    }

    enum Failure: LocalizedError {
        case noModel
        var errorDescription: String? { "SwiftData-Modell konnte nicht umgewandelt werden." }
    }

    /// Blockiert, bis CloudKit geantwortet hat: nicht auf dem Main Thread aufrufen.
    static func initialize() throws {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: [Day.self, Track.self, Visit.self]) else {
            throw Failure.noModel
        }
        let url = URL.temporaryDirectory.appending(path: "cloudkit-schema-\(UUID().uuidString).store")
        let description = NSPersistentStoreDescription(url: url)
        description.shouldAddStoreAsynchronously = false
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
            containerIdentifier: DataStore.cloudKitContainerID
        )
        let container = NSPersistentCloudKitContainer(name: "LH2GPXSchema", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]

        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }

        defer {
            let coordinator = container.persistentStoreCoordinator
            for store in coordinator.persistentStores {
                try? coordinator.remove(store)
            }
            try? coordinator.destroyPersistentStore(at: url, type: .sqlite)
        }
        try container.initializeCloudKitSchema()
    }
}
