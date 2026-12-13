import CoreData
import Foundation
import SwiftData

/// Legt das CloudKit-Schema (CD_Day, CD_Track, CD_Visit mit allen Feldern) an.
/// Funktioniert nur, wenn der Build die Development-Umgebung nutzt. Danach wird
/// das Schema in der CloudKit Console nach Production übertragen. So geht das
/// ohne Mac: ein TestFlight-Build mit LH2GPX_CLOUDKIT_ENV=Development reicht.
nonisolated enum CloudKitSchema {
    static var environment: String {
        Bundle.main.object(forInfoDictionaryKey: "LH2GPXCloudKitEnvironment") as? String ?? "Production"
    }

    static var isDevelopment: Bool { environment == "Development" }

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
