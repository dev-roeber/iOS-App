import SwiftUI
import UniformTypeIdentifiers

struct GPXExportButton: View {
    let days: [Day]
    @State private var prepared: GPXFile?
    @State private var masked = false
    @State private var saving = false
    @State private var failed = false
    @State private var reviewing = false

    var body: some View {
        Button {
            do {
                let policy = try ExportPolicy.load()
                guard let file = GPXExport.file(for: days, policy: policy) else {
                    failed = true
                    return
                }
                prepared = file
                masked = policy.active
                reviewing = true
            } catch { failed = true }
        } label: {
            Label("GPX-Datei erstellen", systemImage: "square.and.arrow.up")
        }
        .disabled(days.isEmpty)
        .sheet(isPresented: $reviewing, onDismiss: { prepared = nil }) {
            if let prepared {
                NavigationStack {
                    Form {
                        Section {
                            if masked {
                                Text("Schutz aktiv. Die übrigen Koordinaten bleiben sichtbar.")
                            } else {
                                Text("Ohne Schutz. Die Datei kann genaue Orte, Namen und Zeiten enthalten.")
                            }
                        }
                        Section {
                            Button("Datei sichern") { saving = true }
                            ShareLink(item: prepared, preview: SharePreview(prepared.fileName)) {
                                Label("Als GPX teilen", systemImage: "square.and.arrow.up")
                            }
                        }
                    }
                    .navigationTitle("GPX prüfen")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Abbrechen") { reviewing = false }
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
            Text("Prüfe die Privatsphäre-Einstellungen und ob exportierbare Daten übrig bleiben.")
        }
    }
}
