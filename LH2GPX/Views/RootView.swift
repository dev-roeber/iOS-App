import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            Tab("Karte", systemImage: "map") {
                MapOverviewView()
            }
            Tab("Tage", systemImage: "calendar") {
                HistoryView()
            }
            Tab("Statistik", systemImage: "chart.bar") {
                StatsView()
            }
            Tab("Mehr", systemImage: "ellipsis.circle") {
                SettingsView()
            }
        }
        .tint(Theme.accent)
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
