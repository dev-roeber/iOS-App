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
                            .mapChrome(in:.rect(cornerRadius:18))
                            .padding(.bottom, Theme.Spacing.l)
                    }
            } else if data == nil {
                DeferredMapStatsProgress(title: "Heatmap lädt …")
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
                guard let blob = track.pointData else { throw CocoaError(.fileReadCorruptFile) }
                try index.add(try PointCodec.decode(blob), distance:track.distanceMeters)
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
                    [Color(red:1,green:204/255,blue:92/255),Color(red:1,green:112/255,blue:44/255),Color(red:1,green:68/255,blue:142/255)] :
                    [Color(red:195/255,green:117/255,blue:0),Color(red:218/255,green:57/255,blue:19/255),Color(red:156/255,green:16/255,blue:86/255)],
                    startPoint:.leading,endPoint:.trailing))
                .frame(height:5)
            HStack(spacing:4) {
                Text("1")
                Spacer(minLength:2)
                Text("8")
                Spacer(minLength:2)
                Text(de ? "≥64 Wege/Zelle" : "≥64 tracks/cell")
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(MapChrome.muted(colorScheme))
        }
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(de ? "Heatmap: ein bis mindestens 64 unterschiedliche Wege je Rasterzelle. Dichte abhängig von der Zoomstufe." : "Heatmap: one to at least 64 distinct tracks per cell. Density depends on zoom level.")
    }
}
