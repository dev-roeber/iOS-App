import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Reading the photo library of the phone. Nothing leaves it here.
enum PhotoLibrary {
    static func located() -> [PhotoCandidate] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = false
        var list: [PhotoCandidate] = []
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            guard let place = asset.location?.coordinate, let taken = asset.creationDate, CLLocationCoordinate2DIsValid(place),
                  place.latitude != 0 || place.longitude != 0, !asset.mediaSubtypes.contains(.photoScreenshot) else { return }
            list.append(PhotoCandidate(id: asset.localIdentifier, taken: taken, lat: place.latitude, lon: place.longitude))
        }
        return list
    }

    /// `quick`: a small picture from the phone. Otherwise the best one, if need be from iCloud.
    static func image(_ id: String, size: CGSize, quick: Bool) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        // Exactly one answer.
        options.deliveryMode = quick ? .fastFormat : .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = !quick
        return await withCheckedContinuation { done in
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: quick ? .aspectFill : .aspectFit, options: options) { image, _ in
                done.resume(returning: image)
            }
        }
    }
}

/// "Fotos aus Mediathek": finds photos with a place, one chooses, and only then they go to the account.
@MainActor
struct PhotoImportView: View {
    @State var span: MapSpan
    @EnvironmentObject private var sync: SyncModel
    @State private var access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @State private var onWays = false
    @State private var found: PhotoChoice.Result?
    @State private var all: [PhotoCandidate]?
    @State private var book: MapBook?
    @State private var chosen: Set<String> = []
    @State private var asks = false
    @State private var done: Int?
    @State private var note = ""

    private var allowed: Bool { access == .authorized || access == .limited }

    var body: some View {
        Group {
            if allowed { grid } else {
                ContentUnavailableView {
                    Label("Fotos mit Ort", systemImage: "photo.on.rectangle.angled")
                } description: {
                    Text("LH2GPX sucht auf diesem iPhone nach Fotos mit Ortsangabe. Du wählst aus, was auf deine Karte kommt. Vorher verlässt nichts das Gerät.")
                } actions: {
                    Button(access == .notDetermined ? "Fotos suchen" : "Zugriff in den Einstellungen erlauben") {
                        if access == .notDetermined {
                            Task { access = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
                        } else if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.borderedProminent).foregroundStyle(LHTheme.onAccent)
                }
            }
        }
        .background(LHTheme.bg)
        .navigationTitle("Fotos aus Mediathek")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(access.rawValue) \(span) \(onWays) \(sync.revision)") { await search() }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
                Section {
                    ForEach(found?.photos ?? []) { photo in
                        LibraryCell(photo: photo, chosen: chosen.contains(photo.id)) {
                            if chosen.remove(photo.id) == nil, chosen.count < PhotoChoice.limit { chosen.insert(photo.id) }
                        }
                    }
                } header: { filters }
            }
            .padding(12)
        }
        .overlay {
            if found == nil { ProgressView("Suche Fotos mit Ort …") } else if found?.photos.isEmpty == true {
                ContentUnavailableView("Keine neuen Fotos mit Ort", systemImage: "photo", description: Text("Wähle einen anderen Zeitraum oder schalte „Nur an meinen Wegen“ aus."))
                    .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let done {
                    ProgressView(value: Double(done), total: Double(max(1, chosen.count))) { Text("\(done) von \(chosen.count) übernommen").font(.caption) }
                } else {
                    if !note.isEmpty { Text(note).font(.caption) }
                    Button { asks = true } label: {
                        Text(chosen.isEmpty ? "Fotos auswählen" : chosen.count == 1 ? "1 Foto übernehmen" : "\(chosen.count) Fotos übernehmen").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large).foregroundStyle(LHTheme.onAccent)
                    .disabled(chosen.isEmpty)
                }
            }
            .padding()
            .background(.bar)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(chosen.isEmpty ? "Alle" : "Keine") {
                    chosen = chosen.isEmpty ? Set((found?.photos ?? []).prefix(PhotoChoice.limit).map(\.id)) : []
                }
                .disabled(done != nil || found?.photos.isEmpty != false)
                .accessibilityLabel(chosen.isEmpty ? "Alle auswählen" : "Auswahl aufheben")
            }
        }
        .interactiveDismissDisabled(done != nil)
        .confirmationDialog(sync.paired ? "Diese Fotos gehen verkleinert, mit Zeit und Ort, in dein Webkonto."
                                        : "Die Fotos erscheinen auf deiner Karte. Mit Zeit und Ort gehen sie in dein Webkonto, sobald du eines verbindest.",
                            isPresented: $asks, titleVisibility: .visible) {
            Button("Übernehmen", action: take)
            Button("Abbrechen", role: .cancel) {}
        }
        .sensoryFeedback(.selection, trigger: chosen.count)
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            Menu {
                Picker("Zeitraum", selection: $span) {
                    Text("Gesamte Mediathek").tag(MapSpan.all)
                    if span.interval(.current) != nil { Text(span.label).tag(span) }
                    ForEach(years, id: \.self) { Text(String($0)).tag(MapSpan.year($0)) }
                }
            } label: {
                HStack {
                    Text("Zeitraum").foregroundStyle(LHTheme.ink)
                    Spacer()
                    Text(span.interval(.current) == nil ? "Gesamte Mediathek" : span.label)
                    Image(systemName: "chevron.up.chevron.down").font(.caption)
                }
            }
            Toggle(isOn: $onWays) { Explained("Nur an meinen Wegen", "Am selben Tag und höchstens 500 m entfernt.") }
            if access == .limited {
                Button("Weitere Fotos freigeben", systemImage: "plus.circle") {
                    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
                    var top = scene?.keyWindow?.rootViewController
                    while let next = top?.presentedViewController { top = next }
                    if let top {
                        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { _ in
                            Task { @MainActor in all = nil; await search() }
                        }
                    }
                }
            }
            if let found {
                let skipped = [found.inZones > 0 ? (found.inZones == 1 ? "1 Foto" : "\(found.inZones) Fotos") + " in Privatzonen ausgelassen" : nil,
                               found.known > 0 ? "\(found.known) schon übernommen" : nil].compactMap { $0 }.joined(separator: " · ")
                Text("\(found.photos.count.formatted()) mit Ort\(skipped.isEmpty ? "" : " · " + skipped). Höchstens \(PhotoChoice.limit) auf einmal.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .trackerCard()
        .disabled(done != nil)
        .padding(.bottom, 6)
    }

    private var years: [Int] { Set((all ?? []).map { Calendar.current.component(.year, from: $0.taken) }).subtracting(own).sorted(by: >) }
    private var own: Set<Int> { if case .year(let year) = span { return [year] } else { return [] } }

    private func search() async {
        guard allowed, done == nil, let store = sync.store else { return }
        if all == nil {
            let list = await Task.detached(priority: .userInitiated) { PhotoLibrary.located() }.value
            guard !Task.isCancelled else { return }
            all = list
        }
        if onWays, book == nil {
            found = nil
            let list = await Task.detached(priority: .userInitiated) { MapBook.read(from: store, running: nil, calendar: .current) }.value
            guard !Task.isCancelled else { return }
            book = list
        }
        let list = all ?? [], range = span.interval(.current), ways = onWays, known = book ?? MapBook(), state = sync.state
        let result = await Task.detached(priority: .userInitiated) { () -> PhotoChoice.Result in
            var existing = state.photos.values.compactMap { photo in photo.taken.flatMap { time in photo.lat.flatMap { lat in photo.lon.map { (taken: time, lat: lat, lon: $0) } } } }
            var zones = Array(state.zones.values)
            for item in state.outbox {
                if case .photo(_, let taken, let lat?, let lon?, _) = item { existing.append((taken, lat, lon)) }
                if case .zone(let lat, let lon, let radius) = item { zones.append(SyncZone(lat: lat, lon: lon, radius: radius)) }
            }
            return PhotoChoice.make(list, range: range, onWays: ways, book: known, existing: existing, zones: zones, calendar: .current)
        }.value
        guard !Task.isCancelled else { return }
        found = result
        chosen.formIntersection(result.photos.map(\.id))
    }

    private func take() {
        let list = (found?.photos ?? []).filter { chosen.contains($0.id) }
        done = 0
        note = ""
        Task {
            let saved = await sync.takeOver(list) { done = $0 }
            done = nil
            chosen = []
            note = saved == list.count ? (saved == 1 ? "1 Foto ist auf deiner Karte." : "\(saved) Fotos sind auf deiner Karte.")
                : "\(saved) von \(list.count) übernommen. Der Rest war nicht ladbar, prüfe iCloud und Internet."
            await search()
        }
    }
}

private struct LibraryCell: View {
    let photo: PhotoCandidate
    let chosen: Bool
    let tap: () -> Void
    @State private var image: UIImage?

    var body: some View {
        Button(action: tap) {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } else { LHTheme.surface2 } }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay { if chosen { RoundedRectangle(cornerRadius: 10).strokeBorder(LHTheme.accent, lineWidth: 4) } }
                .overlay(alignment: .topTrailing) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle").font(.title3).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, chosen ? LHTheme.accent : .black.opacity(0.3)).padding(6)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Foto vom \(photo.taken.formatted(date: .long, time: .shortened))")
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .task(id: photo.id) { image = await PhotoLibrary.image(photo.id, size: CGSize(width: 320, height: 320), quick: true) }
    }
}
