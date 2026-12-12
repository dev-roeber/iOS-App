import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            Tab("Verlauf", systemImage: "calendar") {
                HistoryView()
            }
            Tab("Karte", systemImage: "map") {
                MapOverviewView()
            }
            Tab("Einstellungen", systemImage: "gearshape") {
                SettingsView()
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
