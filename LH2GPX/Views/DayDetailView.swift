import SwiftData
import SwiftUI

/// Ein Tag: Karte oben, darunter Kennzahlen, Rückblick, Wetter, Profile und Zeitleiste.
struct DayDetailView: View {
    let day: Day
    @Environment(\.modelContext) private var context
    @State private var weather: DayWeatherDetail?
    @State private var mapExpanded = false

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.m) {
                DayMap(tracks: day.displayTracks, visits: day.visits ?? [])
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

                summary
                DaySummaryCard(day: day)
                if let weather {
                    DayWeatherCard(detail: weather)
                }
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
            await DayWeatherService.loadIfNeeded(for: day)
            weather = await WeatherDetailService.detail(for: day)
            await PlaceNameService.fillNames(for: day, in: context)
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

    var body: some View {
        TerrainMapView(tracks: tracks, visits: visits, bottomPadding: 40)
    }
}

/// Tagesrückblick per Apple Intelligence. Wird nur angezeigt, wenn das Modell verfügbar ist
/// oder schon ein Rückblick gespeichert wurde.
private struct DaySummaryCard: View {
    let day: Day
    @State private var isGenerating = false
    @State private var errorText: String?

    var body: some View {
        if let text = day.aiSummary {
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
