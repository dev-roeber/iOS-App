import LH2GPXCore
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
    private let recorder = LocationRecorder.shared

    @State private var options = false
    @State private var period = 0
    @State private var anchor = Date.now
    @AppStorage("overview.tracks") private var showTracks = true
    @AppStorage("overview.visits") private var showVisits = true
    @AppStorage(AppSettings.mapStyleKey) private var style = MapStyle.terrain
    @AppStorage(AppSettings.contoursKey) private var contours = true
    private var de: Bool { Locale.current.language.languageCode == .german }

    private var bounds: Range<Date>? {
        let cal = Calendar.current
        if period == 0 { return nil }
        if period < 0 {
            guard let span = cal.dateInterval(of: period == -1 ? .day : .month, for: anchor) else { return nil }
            return span.start..<span.end
        }
        let today = cal.startOfDay(for: .now)
        guard let start = cal.date(byAdding: .day, value: 1-period, to: today),
              let end = cal.date(byAdding: .day, value: 1, to: today) else { return nil }
        return start..<end
    }

    var body: some View {
        let range = bounds
        let recent = range.map { span in days.filter { span.contains($0.date) } } ?? Array(days.prefix(30))
        let actual = range ?? recent.last.flatMap { first in
            Calendar.current.date(byAdding: .day, value: 1, to: recent.first?.date ?? first.date).map { first.date..<$0 }
        }
        let totals = recent.reduce(into: StatsRollup()) { $0.addDay(date: $1.date, meters: $1.distanceMeters) }
        let label = actual.map { HistoryFilter(interval: $0).caption } ?? (de ? "Keine Daten" : "No data")
        // Only the map extends under the tab bar. Controls keep the safe layout.
        GeometryReader { geometry in
            TerrainMapView(
                tracks: showTracks ? recent.flatMap(\.displayTracks) : [],
                visits: showVisits ? recent.flatMap { $0.visits ?? [] } : [],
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
            Button { options = true } label: {
                Image(systemName: "square.3.layers.3d").frame(width: 40, height: 40)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(de ? "Zeitraum und Ebenen" : "Period and layers")
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.s)
        }
        .overlay(alignment: .bottomLeading) {
            Button { options = true } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Label(label, systemImage: "calendar").font(.caption.bold())
                    Text(String(totals.days.count) + (de ? " Tage · " : " days · ") + (totals.measuredMeters.map { Formatting.distance($0) } ?? "—"))
                        .font(.caption).monospacedDigit()
                }
                .padding(10)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.roundedRectangle(radius: 18))
            .padding(.leading, 14)
            .padding(.trailing, 96)
            .padding(.bottom, recorder.isRecording ? 98 : 20)
        }
        .sheet(isPresented: $options) {
            NavigationStack {
                Form {
                    Section {
                        Picker(de ? "Zeitraum" : "Period", selection: $period) {
                            Text(de ? "Letzte 30 Datentage" : "Last 30 recorded days").tag(0)
                            Text(de ? "Heute" : "Today").tag(1)
                            Text(de ? "Letzte 7 Tage" : "Last 7 days").tag(7)
                            Text(de ? "Letzte 30 Tage" : "Last 30 days").tag(30)
                            Text(de ? "Kalendertag" : "Calendar day").tag(-1)
                            Text(de ? "Kalendermonat" : "Calendar month").tag(-2)
                        }
                        if period < 0 {
                            DatePicker(de ? "Datum" : "Date", selection: $anchor, displayedComponents: .date)
                        }
                        if let actual {
                            NavigationLink {
                                HistoryMapResult(filter: HistoryFilter(interval: actual))
                            } label: { Text(label) }
                        }
                    }
                    Section(de ? "Ebenen" : "Layers") {
                        Picker(de ? "Kartenstil" : "Map style", selection: $style) {
                            ForEach(MapStyle.allCases) { item in Text(item.title).tag(item) }
                        }
                        Toggle(de ? "Strecken" : "Tracks", isOn: $showTracks)
                        Toggle(de ? "Aufenthalte und Wegpunkte" : "Visits and waypoints", isOn: $showVisits)
                        Toggle("Höhenlinien auf der Karte", isOn: $contours)
                        if weatherEnabled { Toggle(de ? "Aktuelles Wetter" : "Current weather", isOn: $showMapWeather) }
                    }
                    NavigationLink {
                        OfflineAreasView(rect: OfflineAreaStore.shared.visibleRect)
                    } label: { Label("Gebiet offline laden", systemImage: "arrow.down.circle") }
                }
                .navigationTitle(de ? "Karte" : "Map")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(de ? "Fertig" : "Done") { options = false } } }
            }
            .presentationDetents([.medium, .large])
        }
        .overlay(alignment: .bottomTrailing) {
            RecordControl(recorder: recorder)
                .padding(Theme.Spacing.l)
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
