import SwiftUI
import SwiftData
import CoreData

struct RootView: View {
    @Bindable private var navigation = AppNavigation.shared
    @AppStorage(AppSettings.onboardingDoneKey) private var onboardingDone = false
    @State private var showImport = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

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
        .disabled(DataResetCoordinator.shared.busy)
        .overlay {
            if DataResetCoordinator.shared.busy {
                VStack(spacing:16) {
                    ProgressView()
                    Text("Daten werden gelöscht …").font(.headline)
                    Text("Bitte die App geöffnet lassen.").font(.caption)
                }.padding(24).frame(maxWidth:.infinity,maxHeight:.infinity)
                    .background(Theme.background.ignoresSafeArea())
                    .accessibilityElement(children:.combine)
            }
        }
        .tint(Theme.accent)
        .task(id:onboardingDone) {
            if onboardingDone && !AppSettings.uiTestMode { await ImportCoordinator.shared.inspectOnLaunch(container:modelContext.container) }
        }
        .onChange(of:scenePhase) { _,phase in
            if phase == .background { ImportCoordinator.shared.cancelBenchmark(); LocationRecorder.shared.checkpoint() }
        }
        .onReceive(NotificationCenter.default.publisher(for:ModelContext.didSave).receive(on:RunLoop.main)) { _ in
            try? StatsModel.CachedTotals.clear()
        }
        .onReceive(NotificationCenter.default.publisher(for:.NSPersistentStoreRemoteChange).receive(on:RunLoop.main)) { _ in
            try? StatsModel.CachedTotals.clear()
        }
        .onReceive(NotificationCenter.default.publisher(for:NSPersistentCloudKitContainer.eventChangedNotification).receive(on:RunLoop.main)) { event in
            ImportCoordinator.shared.cloudEvent(event)
        }
        .overlay(alignment:.top) {
            if onboardingDone && ImportCoordinator.shared.busy && navigation.tab != .more {
                Button { showImport = true } label: {
                    Label(ImportCoordinator.shared.snapshot.phase == .preview ? "Import · Freigabe nötig" : "Import läuft · Details",systemImage:"arrow.down.circle")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal,12).padding(.vertical,8)
                        .mapChrome(in:.capsule)
                }
                .buttonStyle(MotionPressStyle())
                .padding(.top,64)
            }
        }
        .sheet(isPresented:$showImport) { ImportDashboard().presentationDetents([.large]).presentationDragIndicator(.visible) }
        .tabBarMinimizeBehavior(.never)
        .fullScreenCover(isPresented: Binding(get: { !AppSettings.uiTestMode && !onboardingDone }, set: { onboardingDone = !$0 })) {
            OnboardingView()
        }
        .sheet(isPresented: $navigation.showAssistant, onDismiss: { navigation.assistantQuestion = nil }) {
            AssistantView(initialQuestion: navigation.assistantQuestion)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }
}

/// Knopf für den Assistenten in Werkzeugleisten.
struct AssistantToolbarButton: View {
    var body: some View {
        Group {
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
