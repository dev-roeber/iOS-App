import SwiftUI

struct RootView: View {
    @Bindable private var navigation = AppNavigation.shared

    var body: some View {
        TabView(selection: $navigation.tab) {
            Tab("Karte", systemImage: "map", value: AppNavigation.Tab.map) {
                MapOverviewView()
            }
            Tab("Tage", systemImage: "calendar", value: AppNavigation.Tab.days) {
                HistoryView()
            }
            Tab("Statistik", systemImage: "chart.bar", value: AppNavigation.Tab.stats) {
                StatsView()
            }
            Tab("Mehr", systemImage: "ellipsis.circle", value: AppNavigation.Tab.more) {
                SettingsView()
            }
        }
        .tint(Theme.accent)
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $navigation.showAssistant, onDismiss: { navigation.assistantQuestion = nil }) {
            AssistantView(initialQuestion: navigation.assistantQuestion)
                .presentationDetents([.large])
        }
    }
}

/// Knopf für den Assistenten in Werkzeugleisten.
struct AssistantToolbarButton: View {
    var body: some View {
        if DaySummaryService.status == .available {
            Button {
                AppNavigation.shared.ask()
            } label: {
                Label("Frag deine Wege", systemImage: "sparkles")
            }
        }
    }
}
