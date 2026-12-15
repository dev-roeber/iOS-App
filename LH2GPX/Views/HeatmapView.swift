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
                        VStack(alignment:.leading,spacing:4) {
                            Text("\(data.count) Wege · \(Formatting.distance(data.meters))")
                                .font(.subheadline.weight(.medium))
                            HeatmapLegend()
                        }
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

/// Fixed density scale; cell size and screen-space halo depend on zoom.
struct HeatmapLegend: View {
    @Environment(\.colorScheme) private var colorScheme
    private var de:Bool { Locale.current.language.languageCode == .german }
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            RoundedRectangle(cornerRadius:3)
                .fill(LinearGradient(colors:colorScheme == .dark ?
                    [Color(red:1,green:190/255,blue:75/255),Color(red:1,green:104/255,blue:30/255),Color(red:1,green:66/255,blue:133/255)] :
                    [Color(red:208/255,green:133/255,blue:16/255),Color(red:222/255,green:66/255,blue:17/255),Color(red:163/255,green:19/255,blue:88/255)],
                    startPoint:.leading,endPoint:.trailing))
                .frame(width:112,height:5)
            Text(de ? "1 – ≥64 Wege je Rasterzelle" : "1 – ≥64 tracks per cell")
                .font(.caption2)
            Text(de ? "Dichte je Zoomstufe · Übersicht ohne Besuchsmarker" : "Density per zoom level · overview hides visits")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children:.combine)
    }
}
