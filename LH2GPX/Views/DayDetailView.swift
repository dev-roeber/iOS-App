import CoreLocation
import SwiftData
import SwiftUI

/// Ein Tag: Karte oben, darunter Kennzahlen, Rückblick, Wetter, Profile und Zeitleiste.
struct DayDetailView: View {
    let day: Day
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
                            withAnimation(.smooth) { mapExpanded.toggle() }
                        } label: {
                            Image(systemName: mapExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .padding(Theme.Spacing.s)
                        }
                        .buttonStyle(.glass)
                        .padding(Theme.Spacing.s)
                        .accessibilityLabel(mapExpanded ? Text("Karte verkleinern") : Text("Karte vergrößern"))
                    }

                titleRow
                summary
                DaySummaryCard(day: day)
                if let weather {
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
                ShareLink(
                    item: GPXExport.file(for: [day]),
                    preview: SharePreview("GPX für diesen Tag")
                ) {
                    Label("Als GPX teilen", systemImage: "square.and.arrow.up")
                }
                .disabled(day.tracks?.isEmpty ?? true)
            }
        }
        .task {
            photos = PhotoService.photos(for: day)
            await DayWeatherService.loadIfNeeded(for: day)
            weather = await WeatherDetailService.detail(for: day)
            await PlaceNameService.fillNames(for: day, in: context)
            weatherInsight = WeatherInsightService.cached(for: day)
            if day.aiTitle == nil, TitleService.isEnabled {
                isTitling = true
                await TitleService.titleIfNeeded(day)
                isTitling = false
            }
            if weatherInsight == nil, weather != nil {
                weatherInsight = await WeatherInsightService.insight(for: day)
            }
        }
    }

    /// KI-Titel des Tages, z. B. „Radtour zum Ammersee“.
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
                            await TitleService.titleIfNeeded(day)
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
        HStack(spacing: Theme.Spacing.xl) {
            StatValue(title: "Strecke", value: Formatting.distance(day.distanceMeters))
            StatValue(title: "Wege", value: "\(day.displayTracks.count)")
            StatValue(title: "Orte", value: "\(day.visits?.count ?? 0)")
            Spacer()
            if let symbol = day.weatherSymbol {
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

/// Tagesrückblick per Apple Intelligence. Wird nur angezeigt, wenn das Modell verfügbar ist
/// oder schon ein Rückblick gespeichert wurde.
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
        } else if DaySummaryService.status == .available {
            Button {
                Task { await generate() }
            } label: {
                if isGenerating {
                    ProgressView()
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
