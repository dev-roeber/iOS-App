import SwiftUI

/// Alle Wege eines Zeitraums auf einer Karte. Jede Linie ist halbtransparent,
/// sodass oft gefahrene Strecken kräftiger leuchten.
struct HeatmapView: View {
    let days: [Day]
    let title: String

    var body: some View {
        let tracks = days.flatMap(\.displayTracks).filter { !$0.isGoogleActivity }
        Group {
            if tracks.isEmpty {
                ContentUnavailableView(
                    "Keine Wege",
                    systemImage: "flame",
                    description: Text("Für die Heatmap braucht es aufgezeichnete oder importierte Wege mit Verlauf.")
                )
            } else {
                TerrainMapView(tracks: tracks, visits: [], bottomPadding: 60, heatmap: true)
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .bottom) {
                        Text("\(tracks.count) Wege · \(Formatting.distance(tracks.reduce(0) { $0 + $1.distanceMeters }))")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                            .padding(.horizontal, Theme.Spacing.l)
                            .padding(.vertical, Theme.Spacing.s)
                            .glassEffect(.regular, in: .capsule)
                            .padding(.bottom, Theme.Spacing.l)
                    }
            }
        }
        .background(Theme.background)
        .navigationTitle(Text("Heatmap \(title)"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
