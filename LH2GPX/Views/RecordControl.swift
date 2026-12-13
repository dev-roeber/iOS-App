import SwiftData
import SwiftUI

/// Runder Aufnahme-Knopf auf der Karte (Liquid Glass) mit Live-Werten während der Aufnahme.
struct RecordControl: View {
    @Environment(\.modelContext) private var context
    let recorder: LocationRecorder
    @State private var confirmStop = false

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            if recorder.isRecording, let start = recorder.startDate {
                HStack(spacing: Theme.Spacing.l) {
                    StatValue(title: "Strecke", value: Formatting.distance(recorder.distanceMeters))
                    if let speed = recorder.currentSpeed {
                        StatValue(title: "Tempo", value: Formatting.speed(speed))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Dauer")
                            .font(.caption)
                            .foregroundStyle(Theme.ink2)
                        Text(timerInterval: start...Date.distantFuture, countsDown: false)
                            .font(.display(.headline))
                            .monospacedDigit()
                            .foregroundStyle(Theme.ink)
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.m)
                .glassEffect(.regular, in: .capsule)
            }

            Button {
                if recorder.isRecording {
                    confirmStop = true
                } else {
                    recorder.start()
                }
            } label: {
                Image(systemName: recorder.isRecording ? "stop.fill" : "record.circle")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(recorder.isRecording ? Color.red : Theme.accent)
                    .frame(width: 60, height: 60)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(recorder.isRecording ? Text("Aufnahme beenden") : Text("Aufnahme starten"))
            .sensoryFeedback(.start, trigger: recorder.isRecording) { _, new in new }
            .sensoryFeedback(.stop, trigger: recorder.isRecording) { _, new in !new }
        }
        .confirmationDialog("Aufnahme beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Beenden und speichern") {
                if recorder.stop(in: context) == nil {
                    recorder.message = String(localized: "Zu wenige Punkte – die Aufnahme wurde nicht gespeichert.")
                }
            }
            Button("Weiter aufnehmen", role: .cancel) {}
        }
    }
}
