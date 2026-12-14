import SwiftUI

struct RootView: View {
    @Bindable private var navigation = AppNavigation.shared
    @AppStorage(AppSettings.onboardingDoneKey) private var onboardingDone = false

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
        .fullScreenCover(isPresented: Binding(get: { !onboardingDone }, set: { onboardingDone = !$0 })) {
            OnboardingView()
        }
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

/// Leerer Zustand mit den zwei Wegen zu ersten Daten.
struct NoDataView: View {
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: symbol)
        } description: {
            Text("Importiere deine Google-Zeitachse oder GPX-Dateien, oder nimm deinen ersten Weg selbst auf.")
        } actions: {
            Button {
                AppNavigation.shared.tab = .more
            } label: {
                Label("Daten importieren", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.glassProminent)
            Button {
                AppNavigation.shared.tab = .map
            } label: {
                Label("Weg aufnehmen", systemImage: "record.circle")
            }
            .buttonStyle(.glass)
        }
    }
}
