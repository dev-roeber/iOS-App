import LH2GPXCore
import SwiftUI

struct MotionBenchmarkView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.motionPolicy) private var motion
    @State private var request: UUID?
    @State private var result: RouteReplayBenchmark.Result?
    @State private var failed = false

    private var blocked: Bool {
        ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning ||
        LocationRecorder.shared.isRecording || LocationRecorder.shared.isFinalizing || scenePhase != .active ||
        ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
    }

    var body: some View {
        Form {
            Section {
                Button("Wiedergabe-Benchmark starten") {
                    result = nil; failed = false; request = UUID()
                }.disabled(blocked || request != nil)
                if request != nil {
                    MotionLoadingLabel(title: "Benchmark läuft …")
                    Button("Abbrechen", role: .cancel) { request = nil }
                }
                if let result {
                    LabeledContent("Synthetische Punkte", value: result.points.formatted())
                    LabeledContent("Positionsabfragen", value: result.lookups.formatted())
                    LabeledContent("Vorbereitung", value: (result.preparationSeconds * 1000).formatted(.number.precision(.fractionLength(2))) + " ms")
                    LabeledContent("Positionssuche", value: (result.lookupSeconds * 1000).formatted(.number.precision(.fractionLength(2))) + " ms")
                } else if failed {
                    Text("Benchmark fehlgeschlagen").foregroundStyle(.secondary)
                }
                if blocked { Text("Während Import, Aufnahme, Hintergrund oder hoher Temperatur nicht verfügbar.").font(.caption) }
            } footer: {
                Text("Misst Laufzeit des Wiedergabe-Kerns mit 50.000 synthetischen Punkten und 20.000 Abfragen. Kein FPS-, RAM- oder Energiebenchmark; keine persönlichen Daten.")
            }
        }
        .screenBackground()
        .navigationTitle("Motion-Diagnose")
        .task(id: request) {
            guard let request, !blocked else { return }
            do {
                let worker = Task.detached(priority: .utility) { try RouteReplayBenchmark.run() }
                let value = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                guard self.request == request else { return }
                result = value
                self.request = nil
            } catch {
                if !Task.isCancelled, self.request == request { failed = true; self.request = nil }
            }
        }
        .onChange(of: blocked) { _, value in if value { request = nil } }
        .onChange(of: motion.level) { _, value in if value == .off { request = nil } }
        .onDisappear { request = nil }
    }
}
