import SwiftUI
import SwiftData
import LH2GPXCore

struct HeatmapView: View {
    let year: Int?
    @Environment(\.modelContext) private var context
    @State private var data: HeatmapIndex?
    @State private var retry = 0
    @State private var failed = false

    var body: some View {
        let title = year.map { String($0) } ?? String(localized: "Alle Jahre")
        Group {
            if failed {
                Button("Erneut versuchen") { retry += 1 }
            } else if let data, data.count > 0 {
                TerrainMapView(tracks: [], visits: [], bottomPadding: 60, heatmap: data)
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .bottom) {
                        Text("\(data.count) Wege · \(Formatting.distance(data.meters))")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                            .padding(.horizontal, Theme.Spacing.l)
                            .padding(.vertical, Theme.Spacing.s)
                            .glassEffect(.regular, in: .capsule)
                            .padding(.bottom, Theme.Spacing.l)
                    }
            } else if data == nil {
                DeferredMapStatsProgress()
            } else {
                ContentUnavailableView(
                    "Keine Wege", systemImage: "flame",
                    description: Text("Für die Heatmap braucht es aufgezeichnete oder importierte Wege mit Verlauf.")
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(Text("Heatmap \(title)"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: retry) {
            guard data == nil else { return }
            failed = false
            do {
                let index = try await Self.load(context.container, year: year)
                try Task.checkCancellation()
                data = index
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    @concurrent
    static func load(_ container: ModelContainer, year: Int?, days: [PersistentIdentifier]? = nil) async throws -> HeatmapIndex {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let calendar = Calendar.current
        var descriptor = FetchDescriptor<Day>()
        if let days {
            descriptor.predicate = #Predicate { days.contains($0.persistentModelID) }
        } else if let year, let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
           let end = calendar.date(byAdding: .year, value: 1, to: start) {
            descriptor.predicate = #Predicate { $0.date >= start && $0.date < end }
        }
        descriptor.relationshipKeyPathsForPrefetching = [\Day.tracks]
        var index = HeatmapIndex()
        try context.enumerate(descriptor, batchSize: 32) { day in
            try Task.checkCancellation()
            for track in day.tracks ?? [] where !track.isGoogleActivity {
                try index.add(track.points, distance: track.distanceMeters)
            }
        }
        return index
    }
}
