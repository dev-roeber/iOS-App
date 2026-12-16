import SwiftData
import SwiftUI

@main
struct LH2GPXApp: App {
    @State private var container: ModelContainer?
    @State private var failed = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let container {
                    RootView()
                        .modifier(MotionEnvironment())
                        // XCTest records the simulator screen. Its isolated DEBUG store
                        // contains synthetic data only. Production protection is unchanged.
                        .background {
                            if !AppSettings.uiTestMode { PrivacyAnchor().frame(width: 0, height: 0) }
                        }
                        .modelContainer(container)
                        .task {
                            guard !AppSettings.uiTestMode else { return }
                            await CloudKitSchema.runIfPending()
                            LH2GPXShortcuts.updateAppShortcutParameters()
                            await SpotlightService.reindexRecent()
                        }
                } else if failed {
                    ContentUnavailableView {
                        Label("Datenbank nicht verfügbar", systemImage: "externaldrive.badge.exclamationmark").accessibilityIdentifier("startup.databaseError")
                    } description: {
                        Text("Die vorhandenen Daten werden nicht gelöscht oder durch eine leere Datenbank ersetzt. Prüfe den freien Speicher und versuche es erneut.")
                    } actions: {
                        Button("Erneut versuchen") { open() }.buttonStyle(.borderedProminent)
                    }
                } else { ProgressView() }
            }.task { if container == nil { open() } }
        }
    }

    private func open() {
        do { container = try DataStore.require(); failed = false }
        catch { failed = true }
    }
}
