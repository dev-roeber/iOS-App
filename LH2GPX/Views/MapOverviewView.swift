import SwiftData
import SwiftUI

/// Karte mit den Wegen der letzten 30 erfassten Tage und dem Aufnahme-Knopf.
struct MapOverviewView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]
    @Environment(\.modelContext) private var context
    private let recorder = LocationRecorder.shared

    var body: some View {
        let recent = days.prefix(30)
        TerrainMapView(
            tracks: recent.flatMap(\.displayTracks),
            visits: recent.flatMap { $0.visits ?? [] },
            livePoints: recorder.points,
            showsUserLocation: recorder.isRecording
        )
        .ignoresSafeArea(edges: .top)
        .overlay(alignment: .bottomTrailing) {
            RecordControl(recorder: recorder)
                .padding(Theme.Spacing.l)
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
    }
}
