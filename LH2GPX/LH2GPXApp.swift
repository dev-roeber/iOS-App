import SwiftData
import SwiftUI

@main
struct LH2GPXApp: App {
    let container: ModelContainer

    init() {
        container = DataStore.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .task { await CloudKitSchema.runIfPending() }
        }
        .modelContainer(container)
    }
}
