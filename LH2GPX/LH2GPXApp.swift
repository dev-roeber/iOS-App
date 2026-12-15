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
                .modifier(MotionEnvironment())
                .background(PrivacyAnchor().frame(width: 0, height: 0))
                .task {
                    await CloudKitSchema.runIfPending()
                    LH2GPXShortcuts.updateAppShortcutParameters()
                    await SpotlightService.reindexRecent()
                }
        }
        .modelContainer(container)
    }
}
