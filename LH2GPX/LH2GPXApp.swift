import SwiftData
import SwiftUI

@main
struct LH2GPXApp: App {
    let container: ModelContainer

    init() {
        container = DataStore.makeContainer(syncEnabled: AppSettings.iCloudSyncEnabled)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}
