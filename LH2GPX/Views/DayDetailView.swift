import LH2GPXCore
import CoreLocation
import SwiftData
import SwiftUI

/// Ein Tag: Karte oben, darunter Kennzahlen, Rückblick, Wetter, Profile und Zeitleiste.
struct DayDetailView: View {
    @Environment(\.motionPolicy) private var motion
    let day: Day
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(AppSettings.weatherEnabledKey) private var weatherEnabled = true
    @Environment(\.modelContext) private var context
    @State private var weather: DayWeatherDetail?
    @State private var weatherInsight: String?
    @State private var isTitling = false
    @State private var photos: [PhotoService.Photo] = []
    @State private var mapExpanded = false

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.m) {
                DayMap(tracks: day.displayTracks, visits: day.visits ?? [], photos: photos.compactMap(\.coordinate))
                    .frame(height: mapExpanded ? 520 : 300)
                    .clipShape(.rect(cornerRadius: Theme.Radius.card))
                    .overlay(alignment: .topTrailing) {
                        Button {
                            withAnimation(motion.animation(.navigation)) { mapExpanded.toggle() }
                        } label: {
                            Image(systemName: mapExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .motionSymbol(mapExpanded, policy: motion)
                                .padding(Theme.Spacing.s)
                        }
                        .buttonStyle(.glass)
                        .padding(Theme.Spacing.s)
                        .accessibilityLabel(mapExpanded ? Text("Karte verkleinern") : Text("Karte vergrößern"))
                    }

                if day.displayTracks.contains(where: { $0.canPrepareReplay }) {
                    NavigationLink {
                        RouteReplayList(tracks: day.displayTracks)
                    } label: {
                        Label("Streckenwiedergabe", systemImage: "play.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("day.replay")
                    .disabled(ImportCoordinator.shared.busy)
                }
                titleRow
                summary
                if (day.tracks ?? []).contains(where: { $0.isGoogleActivity }) {
                    Label("Tagessumme aus Google-Aktivitäten. GPS-Verläufe können eine andere Länge haben; die Statistik prüft Extremwerte und Mehrfachwege separat.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(Theme.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                }
                DaySummaryCard(day: day)
                if weatherEnabled, let weather {
                    DayWeatherCard(detail: weather, insight: weatherInsight)
                }
                DayPhotosCard(photos: photos) { photos = PhotoService.photos(for: day) }
                DayProfileCard(tracks: day.displayTracks.filter { !$0.isGoogleActivity })
                DayTimelineCard(day: day)
            }
            .padding(Theme.Spacing.l)
        }
        .background(Theme.background)
        .navigationTitle(day.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                GPXExportButton(days: [day])
                .disabled((day.tracks?.isEmpty ?? true) && (day.visits?.isEmpty ?? true))
            }
        }
        .task(id:ImportCoordinator.shared.busy) {
            guard !ImportCoordinator.shared.busy else { return }
            photos = PhotoService.photos(for: day)
            let detail = await WeatherDetailService.detail(for: day)
            guard !Task.isCancelled, !ImportCoordinator.shared.busy else { return }
            weather = detail
            if let detail { DayWeatherService.apply(detail,to:day) }
            else { await DayWeatherService.loadIfNeeded(for:day) }
            guard !Task.isCancelled, !ImportCoordinator.shared.busy else { return }
            await PlaceNameService.fillNames(for: day, in: context)
            weatherInsight = WeatherInsightService.cached(for: day)
            if TitleService.isEnabled {
                isTitling = true
                await TitleService.titleIfNeeded(day, resolveCity: true)
                isTitling = false
            }
        }
    }

    /// Tagestitel mit optionaler Ortsangabe.
    @ViewBuilder
    private var titleRow: some View {
        if let title = day.aiTitle {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.display(.title2, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button {
                        Task {
                            day.aiTitle = nil
                            isTitling = true
                            await TitleService.titleIfNeeded(day, resolveCity: true)
                            isTitling = false
                        }
                    } label: {
                        Label("Neuen Titel vorschlagen", systemImage: "sparkles")
                    }
                    Button(role: .destructive) {
                        day.aiTitle = nil
                        try? context.save()
                    } label: {
                        Label("Titel entfernen", systemImage: "xmark")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(Theme.ink2)
                }
                .disabled(ImportCoordinator.shared.busy)
                .accessibilityLabel(Text("Titel bearbeiten"))
            }
        } else if isTitling {
            HStack(spacing: Theme.Spacing.s) {
                ProgressView()
                Text("Titel wird erstellt …")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink2)
                Spacer()
            }
        }
    }

    private var summary: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading),
                                 count: typeSize.isAccessibilitySize ? 1 : 2), spacing: Theme.Spacing.m) {
            StatValue(title: "Geprüfte Strecke", value: Formatting.distance(StatsModel.checkedDistance(for:day)))
            StatValue(title: "Wege", value: day.displayTracks.count.formatted())
            StatValue(title: "Orteinträge", value: (day.visits ?? []).filter { !$0.isWaypoint }.count.formatted())
            if weatherEnabled, let symbol = day.weatherSymbol {
                VStack(spacing: 2) {
                    Image(systemName: symbol)
                        .symbolRenderingMode(.multicolor)
                        .font(.title2)
                    if let max = day.temperatureMax, let min = day.temperatureMin {
                        Text("\(Formatting.temperature(max)) / \(Formatting.temperature(min))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Theme.ink2)
                    }
                }
            }
        }
        .cardStyle()
    }
}

/// Karte mit Wegen und Aufenthalten im Gelände-Stil (inkl. Höhenlinien).
struct DayMap: View {
    let tracks: [Track]
    let visits: [Visit]
    var photos: [CLLocationCoordinate2D] = []

    var body: some View {
        TerrainMapView(tracks: tracks, visits: visits, bottomPadding: 40, photoLocations: photos)
    }
}

/// Existing summaries remain visible until the user chooses to refresh them.
private struct DaySummaryCard: View {
    let day: Day
    @State private var isGenerating = false
    @State private var errorText: String?

    var body: some View {
        if let text = day.summaryText {
            Label {
                Text(text)
                    .font(.callout)
                    .foregroundStyle(Theme.ink)
            } icon: {
                Image(systemName: "sparkles")
                    .foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
        Button {
            Task { await generate() }
        } label: {
            if isGenerating {
                ProgressView()
            } else if day.summaryText != nil {
                Label("Neu erstellen", systemImage: "arrow.clockwise")
            } else {
                Label("Tagesrückblick erstellen", systemImage: "sparkles")
            }
        }
        .buttonStyle(.glass)
        .disabled(isGenerating)
        if let errorText {
            Text(errorText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func generate() async {
        isGenerating = true
        defer { isGenerating = false }
        do {
            try await DaySummaryService.summarize(day)
            errorText = nil
        } catch {
            errorText = String(localized: "Der Rückblick konnte nicht erstellt werden.")
        }
    }
}
