import MapKit
import SwiftUI

/// Gebiete offline vorladen: Höhenlinien funktionieren dann auch ohne Netz.
struct OfflineAreasView: View {
    /// Kartenausschnitt, der geladen werden kann (nil = nur Liste).
    var rect: MKMapRect?
    @State private var store = OfflineAreaStore.shared
    @State private var name = ""
    @State private var usage: Int64 = 0

    var body: some View {
        Form {
            if let rect {
                let count = OfflineAreaStore.tileCount(for: rect)
                Section {
                    TextField("Name des Gebiets", text: $name)
                    LabeledContent("Kacheln", value: "\(count)")
                    LabeledContent("Etwa", value: ByteCountFormatter.string(fromByteCount: Int64(count) * 90_000, countStyle: .file))
                    if let progress = store.progress {
                        ProgressView(value: progress) {
                            Text("Wird geladen …")
                        }
                        Button("Abbrechen", role: .cancel) { store.cancel() }
                    } else {
                        Button {
                            store.download(rect: rect, name: name.isEmpty ? String(localized: "Gebiet") : name)
                        } label: {
                            Label("Dieses Gebiet laden", systemImage: "arrow.down.circle")
                        }
                        .disabled(count > OfflineTiles.maxTilesPerArea || !store.indexValid)
                    }
                    if count > OfflineTiles.maxTilesPerArea {
                        Text("Das Gebiet ist zu groß. Zoome auf der Karte weiter hinein.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if let error = store.lastError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Aktueller Kartenausschnitt")
                } footer: {
                    Text("Geladen werden die Höhendaten für die Höhenlinien. Die Apple-Karte selbst lädst du offline in der Karten-App unter Profil → Offline-Karten.")
                }
            }

            Section {
                if !store.indexValid, let error = store.lastError {
                    Label(error,systemImage:"exclamationmark.triangle").foregroundStyle(.secondary)
                }
                if store.areas.isEmpty {
                    Text("Noch keine Gebiete gespeichert.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.areas) { area in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(area.name)
                        Text("\(area.tileCount) Kacheln · \(ByteCountFormatter.string(fromByteCount: area.bytes, countStyle: .file)) · \(area.savedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }.deleteDisabled(store.isDownloading)
                }
                .onDelete { offsets in
                    let selected = offsets.map { store.areas[$0] }
                    for area in selected { store.delete(area) }
                }
            } header: {
                Text("Gespeicherte Gebiete")
            } footer: {
                if usage > 0 {
                    Text("Belegt: \(ByteCountFormatter.string(fromByteCount: usage, countStyle: .file))")
                }
            }
        }
        .screenBackground()
        .navigationTitle("Offline-Gebiete")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.areas.count) {
            usage = await Task.detached { OfflineTiles.diskUsage() }.value
        }
        .task {
            guard let rect, name.isEmpty else { return }
            let center = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
            name = await PlaceNameService.name(latitude: center.latitude, longitude: center.longitude) ?? ""
        }
    }
}
