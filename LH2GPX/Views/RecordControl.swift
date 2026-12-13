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
                        Text(recorder.isPaused ? "Pause" : "Bewegt")
                            .font(.caption)
                            .foregroundStyle(recorder.isPaused ? Theme.weather : Theme.ink2)
                        Text(timerInterval: (recorder.movingTimerStart ?? start)...Date.distantFuture,
                             pauseTime: recorder.pauseStart,
                             countsDown: false)
                            .font(.display(.headline))
                            .monospacedDigit()
                            .foregroundStyle(recorder.isPaused ? Theme.ink2 : Theme.ink)
                    }
                }
                .contentTransition(.numericText())
                .animation(.smooth, value: recorder.isPaused)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.m)
                .glassEffect(.regular, in: .capsule)
            }

            if recorder.isRecording {
                Button {
                    recorder.addWaypoint()
                } label: {
                    Image(systemName: "flag.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 44, height: 44)
                        .overlay(alignment: .topTrailing) {
                            if !recorder.waypoints.isEmpty {
                                Text("\(recorder.waypoints.count)")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Theme.onAccent)
                                    .padding(4)
                                    .background(Theme.accent, in: .circle)
                                    .offset(x: 6, y: -6)
                            }
                        }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel(Text("Wegpunkt setzen"))
                .sensoryFeedback(.impact, trigger: recorder.waypoints.count)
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
