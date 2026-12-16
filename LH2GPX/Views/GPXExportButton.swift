import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct GPXExportButton: View {
    let days: [Day]
    @Environment(\.modelContext) private var context
    @State private var preparing = false
    @State private var worker: Task<Void,Never>?
    @State private var prepared: GPXFile?
    @State private var masked = false
    @State private var saving = false
    @State private var failed = false
    @State private var reviewing = false
    @State private var acceptPartial = false

    var body: some View {
        Button {
            guard !DataResetCoordinator.shared.busy,!preparing, !ImportCoordinator.shared.busy, !ImportCoordinator.shared.benchmarkRunning,
                  let start = days.map(\.date).min(), let end = days.map(\.date).max() else { return }
            do {
                let policy = try ExportPolicy.load()
                let ids = Set(days.map(\.persistentModelID)), name = GPXExport.fileName(for:days)
                preparing = true
                worker = Task {
                    defer { preparing = false; worker = nil }
                    do {
                        let file = try await GPXExport.file(container:context.container,ids:ids,range:start...end,policy:policy,name:name)
                        guard !Task.isCancelled, (try? ExportPolicy.load()) == policy else {
                            try? FileManager.default.removeItem(at:file.url); return
                        }
                        prepared = file; masked = policy.active; acceptPartial = false; reviewing = true
                    } catch { if !Task.isCancelled { failed = true } }
                }
            } catch { failed = true }
        } label: {
            if preparing { MotionLoadingLabel(title:"GPX wird erstellt …") }
            else { Label("GPX-Datei erstellen", systemImage: "square.and.arrow.up") }
        }
        .accessibilityIdentifier("gpx.prepare")
        .disabled(days.isEmpty || preparing || ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning)
        .onDisappear { worker?.cancel() }
        .onChange(of:DataResetCoordinator.shared.busy) { _, busy in if busy { worker?.cancel(); reviewing = false } }
        .onChange(of:ImportCoordinator.shared.busy) { _, busy in if busy { worker?.cancel() } }
        .onChange(of:ImportCoordinator.shared.benchmarkRunning) { _, busy in if busy { worker?.cancel() } }
        .sheet(isPresented: $reviewing, onDismiss: { if let prepared { try? FileManager.default.removeItem(at:prepared.url) }; prepared = nil }) {
            if let prepared {
                NavigationStack {
                    Form {
                        Section {
                            if masked {
                                Text("Schutz aktiv. Die übrigen Koordinaten bleiben sichtbar.")
                                    .accessibilityIdentifier("gpx.review")
                            } else {
                                Text("Ohne Schutz. Die Datei kann genaue Orte, Namen und Zeiten enthalten.")
                                    .accessibilityIdentifier("gpx.review")
                            }
                        }
                        if prepared.skippedTracks > 0 {
                            Section {
                                Label("\(prepared.skippedTracks) beschädigte Wege wurden ausgelassen.",systemImage:"exclamationmark.triangle")
                                Toggle("Unvollständigen Export ausdrücklich bestätigen",isOn:$acceptPartial)
                            }
                        }
                        Section {
                            Button("Datei sichern") {
                                guard (try? ExportPolicy.load()) == prepared.policy else {
                                    failed = true; reviewing = false; return
                                }
                                saving = true
                            }
                            ShareLink(item: prepared, preview: SharePreview(prepared.fileName)) {
                                Label("Als GPX teilen", systemImage: "square.and.arrow.up")
                            }
                        }.disabled(prepared.skippedTracks > 0 && !acceptPartial)
                    }
                    .navigationTitle("GPX prüfen")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Abbrechen") { reviewing = false }.accessibilityIdentifier("gpx.cancel")
                        }
                    }
                    .fileExporter(isPresented: $saving, item: prepared, contentTypes: [.gpx],
                                  defaultFilename: prepared.fileName) { result in
                        if case .failure = result { failed = true }
                        reviewing = false
                    }
                }
            }
        }
        .alert("Export nicht möglich", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Prüfe die Privatsphäre-Einstellungen, den freien Speicher und ob exportierbare Daten übrig bleiben. Erstelle die Datei nach einer Änderung der Schutzeinstellungen neu.")
        }
    }
}
