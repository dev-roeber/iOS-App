import LH2GPXCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Import der Google-Zeitachse (JSON) und von GPX-Dateien.
struct ImportSection: View {
    @Environment(\.modelContext) private var context

    @State private var showingGoogleImporter = false
    @State private var showingGPXImporter = false
    @State private var isImporting = false
    @State private var resultMessage: String?
    @State private var showingHelp = false

    var body: some View {
        Section {
            Button {
                showingGoogleImporter = true
            } label: {
                Label("Google-Zeitachse importieren", systemImage: "square.and.arrow.down")
            }
            .fileImporter(isPresented: $showingGoogleImporter, allowedContentTypes: [.json, .zip]) { result in
                guard case .success(let url) = result else { return }
                run { try await $0.importGoogleTimeline(from: url) }
            }

            Button {
                showingGPXImporter = true
            } label: {
                Label("GPX importieren", systemImage: "doc.badge.plus")
            }
            .fileImporter(isPresented: $showingGPXImporter, allowedContentTypes: [.gpx], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result, !urls.isEmpty else { return }
                run { try await $0.importGPX(from: urls) }
            }

            Button {
                showingHelp = true
            } label: {
                Label("So exportierst du deine Zeitachse", systemImage: "questionmark.circle")
            }

            if isImporting {
                HStack {
                    ProgressView()
                    Text("Importiere …")
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Import")
        } footer: {
            Text("Ein erneuter Import der Zeitachse ersetzt die Google-Daten der betroffenen Tage. Eigene Aufnahmen bleiben erhalten.")
        }
        .disabled(isImporting)
        .alert("Import", isPresented: Binding(
            get: { resultMessage != nil },
            set: { if !$0 { resultMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
        .sheet(isPresented: $showingHelp) {
            ExportHelpView()
                .presentationDetents([.medium, .large])
        }
    }

    private func run(_ work: @escaping @Sendable (ImportService) async throws -> ImportSummary) {
        let container = context.container
        isImporting = true
        Task {
            do {
                // Eigener Task, damit der Import nicht auf dem Main Thread läuft.
                let summary = try await Task.detached(priority: .userInitiated) {
                    try await work(ImportService(modelContainer: container))
                }.value
                resultMessage = String(localized: "\(summary.days) Tage, \(summary.tracks) Wege und \(summary.visits) Orte importiert.")
                await SpotlightService.reindexRecent()
            } catch is TimelineArchive.Failure {
                resultMessage = String(localized: "ZIP ungültig, mehrdeutig oder zu groß. Wähle eine einzelne Timeline-JSON-Datei.")
            } catch {
                resultMessage = String(localized: "Die Datei konnte nicht gelesen werden. Ist es ein Export der Google-Zeitachse oder eine GPX-Datei?")
            }
            isImporting = false
        }
    }
}

private struct ExportHelpView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("iPhone") {
                    Text("1. Öffne Google Maps und tippe auf dein Profilbild.")
                    Text("2. Wähle „Deine Zeitachse“, dann oben rechts „⋯“.")
                    Text("3. Tippe auf „Standort- und Datenschutzeinstellungen“ → „Zeitachsendaten exportieren“.")
                    Text("4. Speichere die Datei in „Dateien“ und importiere sie hier.")
                }
                Section("Android") {
                    Text("Einstellungen → Standort → Standortdienste → Zeitachse → „Zeitachsendaten exportieren“. Die Datei heißt meist „Timeline.json“.")
                }
                Section("Älterer Google-Takeout-Export") {
                    Text("Öffne das ZIP direkt oder wähle die entpackte JSON-Datei.")
                }
            }
            .navigationTitle("Zeitachse exportieren")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
