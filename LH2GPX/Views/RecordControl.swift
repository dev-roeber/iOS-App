import LH2GPXCore
import SwiftData
import SwiftUI

/// Kontrastreicher Aufnahme-Knopf mit Live-Werten während der Aufnahme.
struct RecordControl: View {
    @Environment(\.motionPolicy) private var motion
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    let recorder: LocationRecorder
    @State private var confirmStop = false
    @State private var confirmDiscard = false

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            if recorder.isFinalizing {
                MotionLoadingLabel(title:"Aufnahme wird gespeichert …")
                    .padding(8).mapChrome(in:.capsule)
            } else if recorder.recoveryPending && !recorder.isRecording {
                Menu {
                    Button("Entwurf wiederherstellen") { Task { await recorder.recoverDraft(in:context) } }
                    Button("Entwurf verwerfen", role: .destructive) { confirmDiscard = true }
                } label: { Label("Aufnahme-Entwurf", systemImage: "exclamationmark.triangle").padding(8).mapChrome(in: .capsule) }
            }
            if recorder.isRecording, let start = recorder.startDate {
                HStack(spacing: Theme.Spacing.l) {
                    StatValue(title: "Strecke", value: Formatting.distance(recorder.distanceMeters))
                        .contentTransition(motion.level >= .balanced ? .numericText() : .identity)
                        .animation(motion.animation(.numeric), value: Formatting.distance(recorder.distanceMeters))
                    if let speed = recorder.currentSpeed {
                        StatValue(title: "Tempo", value: Formatting.speed(speed))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Label(recorder.isPaused ? "Pause" : "Bewegt", systemImage: recorder.isPaused ? "pause.circle.fill" : "record.circle.fill")
                            .motionSymbol(recorder.isPaused, policy: motion)
                            .font(.caption)
                            .foregroundStyle(recorder.isPaused ? Theme.weather : Theme.ink2)
                        Text(timerInterval: (recorder.movingTimerStart ?? start)...Date.distantFuture,
                             pauseTime: recorder.pauseStart,
                             countsDown: false)
                            .font(.display(.headline))
                            .monospacedDigit()
                            .foregroundStyle(recorder.isPaused ? Theme.ink2 : Theme.ink)
                        if let accuracy = recorder.horizontalAccuracy {
                            Text("GPS ±\(Int(min(accuracy, 99999).rounded())) m")
                                .font(.caption2).monospacedDigit().foregroundStyle(accuracy > 50 ? Theme.weather : Theme.ink2)
                        }
                    }
                }
                .contentTransition(.numericText())
                .animation(motion.animation(.numeric), value: recorder.isPaused)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.m)
                .mapChrome(in:.capsule)
            }

            if recorder.isRecording {
                Button {
                    recorder.addWaypoint()
                } label: {
                    Image(systemName: "flag.fill")
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .frame(width:48,height:48)
                        .mapChrome(in:.circle)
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
                .buttonStyle(MotionPressStyle())
                .accessibilityLabel(Text("Wegpunkt setzen"))
                .motionFeedback(.impact, trigger: recorder.waypoints.count, enabled: motion.haptics) { old, new in new > old }
            }

            Button {
                if recorder.isRecording {
                    confirmStop = true
                } else {
                    recorder.start()
                }
            } label: {
                Image(systemName: recorder.isRecording ? "stop.fill" : "record.circle")
                    .motionSymbol(recorder.isRecording, policy: motion)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(recorder.isRecording ? Color.red : MapChrome.ink(scheme))
                    .frame(width:56,height:56)
                    .mapChrome(in:.circle)
            }
            .buttonStyle(MotionPressStyle())
            .disabled(recorder.isFinalizing || (ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning) && !recorder.isRecording)
            .accessibilityLabel(recorder.isRecording ? Text("Aufnahme beenden") : Text("Aufnahme starten"))
            .motionFeedback(.start, trigger: recorder.isRecording, enabled: motion.haptics) { _, new in new }
            .motionFeedback(.stop, trigger: recorder.isRecording, enabled: motion.haptics) { _, new in !new }
        }
        .confirmationDialog("Entwurf endgültig verwerfen?", isPresented: $confirmDiscard) {
            Button("Entwurf verwerfen", role: .destructive) { recorder.discardDraft() }
        }
        .confirmationDialog("Aufnahme beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Beenden und speichern") {
                Task { _ = await recorder.stop(in:context) }
            }
            Button("Weiter aufnehmen", role: .cancel) {}
        }
    }
}
