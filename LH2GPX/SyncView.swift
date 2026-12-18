import Charts
import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Webkonto sync: status, settings and the synced data (map with photo layer, stats, tracks, zones).
struct SyncScreen: View {
    @EnvironmentObject private var sync: SyncModel
    @State private var camera = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Status", value: sync.message)
                if let last = sync.state.lastSync {
                    LabeledContent("Letzter Abgleich", value: last.formatted(date: .abbreviated, time: .shortened))
                }
                LabeledContent("Wartet auf Übertragung", value: "\(sync.waiting)")
                Button {
                    Task { await sync.sync(manual: true) }
                } label: {
                    Label(sync.running ? "Abgleich läuft …" : "Jetzt abgleichen", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(sync.running)
                .accessibilityIdentifier("sync.now")
            } footer: {
                Text(sync.paired
                     ? "Das Webkonto ist maßgeblich. Erlaube den Abgleich einmal auf der Website beim Gerät („App-Abgleich erlauben“)."
                     : "Verbinde die App zuerst mit der Website.")
            }
            Section("Daten") {
                NavigationLink { SyncMapView() } label: { Label("Karte", systemImage: "map") }
                NavigationLink { SyncStatsView() } label: { Label("Statistik", systemImage: "chart.bar") }
                NavigationLink { SyncTracksView() } label: {
                    LabeledContent { Text("\(sync.state.tracks.count)") } label: { Label("Strecken", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
                }
                NavigationLink { SyncZonesView() } label: {
                    LabeledContent { Text("\(sync.state.zones.count)") } label: { Label("Privatzonen", systemImage: "eye.slash") }
                }
                Button { camera = true } label: { Label("Foto aufnehmen", systemImage: "camera") }
                    .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            }
            Section {
                Toggle("Große Datenmengen auch über Mobilfunk", isOn: $sync.allowCellular)
                Picker("Einheiten", selection: Binding(
                    get: { if case .string(let unit)? = sync.state.settings["units"] { return unit } else { return "km" } },
                    set: { sync.setSetting("units", .string($0)) })) {
                    Text("Kilometer").tag("km")
                    Text("Meilen").tag("mi")
                }
            } header: { Text("Einstellungen") } footer: {
                Text("Strecken und Fotos werden sonst nur im WLAN übertragen. Löschen, Privatzonen und Einstellungen gehen immer sofort.")
            }
        }
        .navigationTitle("Webkonto-Abgleich")
        .refreshable { await sync.sync(manual: true) }
        .sheet(isPresented: $camera) {
            CameraPicker { image in Task { await sync.addPhoto(image) } }.ignoresSafeArea()
        }
    }
}

struct SyncMapView: View {
    @EnvironmentObject private var sync: SyncModel
    struct Line: Identifiable { let id: UUID; let coordinates: [CLLocationCoordinate2D] }
    struct Picked: Identifiable { let url: URL; var id: URL { url } }
    @State private var lines: [Line] = []
    @State private var selected: Picked?

    var body: some View {
        Map {
            ForEach(lines) { line in
                MapPolyline(coordinates: line.coordinates).stroke(Color(red: 0.1, green: 0.39, blue: 0.26), lineWidth: 3)
            }
            if sync.showPhotos {
                ForEach(sync.mapPhotos) { photo in
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: photo.lat, longitude: photo.lon)) {
                        Button { selected = Picked(url: photo.file) } label: { Thumbnail(file: photo.file, size: 44) }
                            .accessibilityLabel("Foto")
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic))
        .toolbar {
            Toggle(isOn: $sync.showPhotos) { Label("Fotos", systemImage: "photo") }
                .toggleStyle(.button)
                .accessibilityIdentifier("map.photos")
        }
        .navigationTitle("Karte")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: sync.state.tracks.count) { load() }
        .sheet(item: $selected) { picked in
            Thumbnail(file: picked.url, size: nil).padding().presentationDetents([.medium, .large])
        }
    }

    /// The 100 most recent tracks; older ones stay in the list and on the website.
    private func load() {
        guard let store = sync.store else { return }
        let recent = sync.state.tracks.filter(\.value.loaded)
            .sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }.prefix(100)
        lines = recent.map { id, _ in
            Line(id: id, coordinates: store.points(id).compactMap { row -> CLLocationCoordinate2D? in
                guard row.count >= 5, let lat = row[3], let lon = row[4] else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            })
        }
    }
}

struct Thumbnail: View {
    let file: URL
    let size: CGFloat?

    var body: some View {
        if let image = UIImage(contentsOfFile: file.path) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size == nil ? 12 : 8))
                .overlay(RoundedRectangle(cornerRadius: size == nil ? 12 : 8).stroke(.white, lineWidth: size == nil ? 0 : 2))
        } else {
            Image(systemName: "photo").frame(width: size ?? 44, height: size ?? 44)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

struct SyncStatsView: View {
    @EnvironmentObject private var sync: SyncModel
    @State private var all = false

    private var current: [String: JSONValue] { all ? sync.allStats : sync.stats }

    private func number(_ key: String) -> Double? {
        if case .number(let v)? = current[key] { return v }
        return nil
    }

    private var months: [Double] {
        if case .array(let list)? = current["months"], !all {
            return list.map { if case .number(let v) = $0 { return v } else { return 0 } }
        }
        return []
    }

    private var miles: Bool { sync.state.settings["units"] == .string("mi") }

    private func distance(_ metres: Double) -> String {
        let value = miles ? metres / 1609.344 : metres / 1000
        return value.formatted(.number.precision(.fractionLength(0...1))) + (miles ? " mi" : " km")
    }

    var body: some View {
        List {
            Picker("Zeitraum", selection: $all) {
                Text("Dieses Jahr").tag(false)
                Text("Alle Daten").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("stats.span")
            if current.isEmpty {
                Text("Noch keine Statistik. Gleiche einmal mit dem Webkonto ab.").foregroundStyle(.secondary)
            } else {
                Section(all ? "Alle Daten" : "Dieses Jahr") {
                    LabeledContent("Strecke", value: distance(number("metres") ?? 0))
                    LabeledContent("Aktive Tage", value: "\(Int(number("active_days") ?? 0))")
                    LabeledContent("Aufstieg", value: "\(Int(number("climb") ?? 0)) m")
                    LabeledContent("Pro aktivem Tag", value: distance(number("per_active_day") ?? 0))
                    LabeledContent("Längste Serie", value: "\(Int(number("streak") ?? 0)) Tage")
                    LabeledContent("Aktuelle Serie", value: "\(Int(number("current_streak") ?? 0)) Tage")
                }
                if months.count == 12 {
                    Section("Monate") {
                        Chart(Array(months.enumerated()), id: \.offset) { item in
                            BarMark(x: .value("Monat", Calendar.current.shortMonthSymbols[item.offset]),
                                    y: .value("km", item.element / 1000))
                                .foregroundStyle(Color(red: 0.1, green: 0.39, blue: 0.26))
                        }
                        .frame(height: 180)
                    }
                }
            }
        }
        .navigationTitle("Statistik")
        .refreshable { await sync.sync(manual: true) }
    }
}

struct SyncTracksView: View {
    @EnvironmentObject private var sync: SyncModel

    var body: some View {
        let tracks = sync.state.tracks.sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
        List {
            ForEach(tracks, id: \.key) { id, track in
                VStack(alignment: .leading) {
                    Text(track.first?.formatted(date: .abbreviated, time: .shortened) ?? "Ohne Zeit").font(.headline)
                    Text("\(track.points) Punkte" + (track.loaded ? "" : " · wird geladen")).font(.caption).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Löschen", role: .destructive) { sync.delete(track: id) }
                }
            }
        }
        .overlay { if tracks.isEmpty { Text("Keine Strecken").foregroundStyle(.secondary) } }
        .navigationTitle("Strecken")
    }
}

struct SyncZonesView: View {
    @EnvironmentObject private var sync: SyncModel
    @State private var radius = 200.0
    @State private var adding = false

    var body: some View {
        List {
            Section {
                Stepper("Radius \(Int(radius)) m", value: $radius, in: 50...2000, step: 50)
                Button(adding ? "Standort wird bestimmt …" : "Privatzone hier anlegen") {
                    adding = true
                    Task {
                        if let here = await sync.currentLocation() {
                            sync.addZone(lat: here.coordinate.latitude, lon: here.coordinate.longitude, radius: Int(radius))
                        }
                        adding = false
                    }
                }.disabled(adding)
            } footer: {
                Text("Punkte in Privatzonen bleiben gespeichert, werden aber nirgends gezeigt oder geteilt.")
            }
            ForEach(sync.state.zones.sorted { $0.key.uuidString < $1.key.uuidString }, id: \.key) { id, zone in
                Text("\(zone.lat.formatted(.number.precision(.fractionLength(3)))), \(zone.lon.formatted(.number.precision(.fractionLength(3)))) · \(zone.radius) m")
                    .swipeActions { Button("Löschen", role: .destructive) { sync.delete(zone: id) } }
            }
        }
        .navigationTitle("Privatzonen")
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.done(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
