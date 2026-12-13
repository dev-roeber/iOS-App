import SwiftData
import SwiftUI

/// Ein Tag: Karte mit allen Wegen und Aufenthalten, darüber eine Glas-Karte mit Kennzahlen.
struct DayDetailView: View {
    let day: Day
    @Environment(\.modelContext) private var context

    var body: some View {
        DayMap(tracks: day.displayTracks, visits: day.visits ?? [])
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: Theme.Spacing.m) {
                    DaySummaryCard(day: day)
                    summary
                }
                .padding(Theme.Spacing.l)
            }
            .navigationTitle(day.date.formatted(.dateTime.day().month(.wide).year()))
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
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Theme.weather)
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
        TerrainMapView(tracks: tracks, visits: visits)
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
