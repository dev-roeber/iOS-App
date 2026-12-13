import SwiftData
import SwiftUI

@main
struct LH2GPXApp: App {
    let container: ModelContainer

    init() {
        // Während einer angeforderten Schema-Einrichtung ohne Sync starten.
        container = DataStore.makeContainer(syncEnabled: AppSettings.iCloudSyncEnabled && !CloudKitSchema.isPending)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .task { await CloudKitSchema.runIfPending() }
        }
        .modelContainer(container)
    }
}
