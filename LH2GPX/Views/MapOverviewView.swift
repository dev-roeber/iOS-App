import CoreLocation
import SwiftData
import SwiftUI

/// Karte mit den Wegen der letzten 30 erfassten Tage, Wetter und Aufnahme-Knopf.
struct MapOverviewView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]
    @Environment(\.modelContext) private var context
    @AppStorage(AppSettings.weatherEnabledKey) private var weatherEnabled = true
    @AppStorage(AppSettings.mapWeatherKey) private var showMapWeather = true
    @State private var weather = LiveWeatherModel()
    @State private var showWeather = false
    @State private var showOffline = false
    private let recorder = LocationRecorder.shared

    var body: some View {
        let recent = days.prefix(30)
        // Only the map extends under the tab bar. Controls keep the safe layout.
        GeometryReader { geometry in
            TerrainMapView(
                tracks: recent.flatMap(\.displayTracks),
                visits: recent.flatMap { $0.visits ?? [] },
                livePoints: recorder.points,
                showsUserLocation: recorder.isRecording,
                attributionInset: geometry.safeAreaInsets.bottom,
                onRegionChange: { OfflineAreaStore.shared.visibleRect = $0 }
            )
            .ignoresSafeArea(.container, edges: .vertical)
        }
        .toolbarBackground(.hidden, for: .tabBar)
        .overlay(alignment: .topLeading) {
            if weatherEnabled && showMapWeather {
                MapWeatherChip(model: weather) { showWeather = true }
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.top, Theme.Spacing.s)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                showOffline = true
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.headline)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, 56)
            .accessibilityLabel(Text("Gebiet offline laden"))
        }
        .overlay(alignment: .bottomTrailing) {
            RecordControl(recorder: recorder)
                .padding(Theme.Spacing.l)
        }
        .sheet(isPresented: $showOffline) {
            NavigationStack {
                OfflineAreasView(rect: OfflineAreaStore.shared.visibleRect)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showWeather) {
            LiveWeatherSheet(model: weather, fallback: fallbackLocation)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert("Aufnahme", isPresented: Binding(
            get: { recorder.message != nil },
            set: { if !$0 { recorder.message = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(recorder.message ?? "")
        }
        .task {
            recorder.recoverDraft(in: context)
        }
        .task(id: weatherEnabled && showMapWeather) {
            guard weatherEnabled && showMapWeather else { return }
            await weather.refresh(fallback: fallbackLocation)
        }
    }

    /// Ohne Standortfreigabe: letzter bekannter Punkt aus den Daten.
    private var fallbackLocation: CLLocation? {
        for day in days.prefix(7) {
            if let location = DayWeatherService.representativeLocation(of: day) { return location }
        }
        return nil
    }
}
