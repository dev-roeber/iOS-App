import BackgroundTasks
import Combine
import CoreLocation
import Foundation
import ImageIO
import Network
import UIKit

/// App side of the Webkonto sync: local copy, triggers (open, button, background refresh/processing),
/// network policy, photo downscaling + EXIF extraction, and import/export.
@MainActor
final class SyncModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let taskID = "de.roeber.lh2gpx.sync"
    static let processingTaskID = "de.roeber.lh2gpx.sync.processing"

    @Published private(set) var state = SyncState()
    @Published private(set) var running = false
    @Published private(set) var message = "Noch kein Abgleich"
    @Published private(set) var statsByYear: [Int: [String: JSONValue]] = [:]
    @Published private(set) var loadingStatsYear: Int?
    @Published private(set) var onWiFi = false
    @Published private(set) var revision = 0
    @Published var allowCellular = UserDefaults.standard.bool(forKey: "sync.cellular") {
        didSet { UserDefaults.standard.set(allowCellular, forKey: "sync.cellular") }
    }
    @Published var showPhotos = UserDefaults.standard.object(forKey: "sync.photos") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showPhotos, forKey: "sync.photos") }
    }
    @Published var showZones = UserDefaults.standard.object(forKey: "sync.zones") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showZones, forKey: "sync.zones") }
    }

    var stats: [String: JSONValue] { statsByYear[Calendar.current.component(.year, from: Date())] ?? [:] }
    var allStats: [String: JSONValue] { statsByYear[0] ?? [:] }

    var availableYears: [Int] {
        var years = Set<Int>([Calendar.current.component(.year, from: Date())])
        if case .object(let map)? = allStats["years"] {
            for key in map.keys { if let y = Int(key) { years.insert(y) } }
        }
        return years.sorted(by: >)
    }

    private(set) var store: SyncStore?
    private let monitor = NWPathMonitor()
    private var activeRecording: UUID?
    private var attached = false
    private var retryTask: Task<Void, Never>?
    private let locator = CLLocationManager()
    private var locationWait: CheckedContinuation<CLLocation?, Never>?
    private var waitingForAuth = false

    override init() {
        super.init()
        if let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) {
            let dir = support.appendingPathComponent("WebkontoSyncV1", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes:
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            store = try? SyncStore(root: dir)
        }
        state = store?.state ?? SyncState()
        message = state.lastError ?? (state.lastSync == nil ? "Noch kein Abgleich" : "Abgeglichen")
        loadCachedStats()
        monitor.pathUpdateHandler = { [weak self] path in
            let cheap = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            Task { @MainActor in self?.onWiFi = cheap }
        }
        monitor.start(queue: DispatchQueue(label: "de.roeber.lh2gpx.sync.path"))
        locator.delegate = self
    }

    var paired: Bool { DeviceKey.present }
    var bulkAllowed: Bool { onWiFi || allowCellular }
    var waiting: Int { state.outbox.count }
    var usesMiles: Bool { state.settings["units"] == .string("mi") }

    /// Connects TrackerModel to SyncStore without duplicating points already sent via live ingest.
    func attach(_ tracker: TrackerModel) {
        guard !attached else { return }
        attached = true
        tracker.onRecordingStateChanged = { [weak self] isOn in
            guard let self else { return }
            if isOn {
                self.activeRecording = UUID()
            } else {
                self.activeRecording = nil
                Task { await self.sync() }
            }
        }
        tracker.onPointRecorded = { [weak self] point, sentViaLive in
            guard let self, !sentViaLive, let store = self.store else { return }
            let rec = self.activeRecording ?? UUID()
            self.activeRecording = rec
            try? store.record(point, recording: rec)
            self.state = store.state
        }
    }

    func sync(manual: Bool = false) async {
        guard !running, let store else { return }
        guard let key = DeviceKey.read(), let api = SyncAPI(key: key) else {
            if manual { message = "Verbinde die App zuerst mit der Website." }
            return
        }
        retryTask?.cancel()
        retryTask = nil
        running = true
        message = "Abgleich läuft …"

        let bgID = UIApplication.shared.beginBackgroundTask(withName: "lh2gpx.sync")
        defer {
            if bgID != .invalid { UIApplication.shared.endBackgroundTask(bgID) }
        }

        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        let engine = SyncEngine(api: api, store: store, transport: session)
        let year = Calendar.current.component(.year, from: Date())
        do {
            let result = try await engine.run(
                allowBulk: bulkAllowed,
                year: year,
                timeZone: TimeZone.current.identifier,
                activeRecording: activeRecording
            )
            if result.throttled {
                let open = store.state.tracks.values.filter { !$0.loaded }.count
                message = "Abgleich pausiert (Server-Limit) · noch \(open) Strecken offen"
                retrySoon(seconds: result.retryAfterSeconds ?? 65)
            } else if let rejected = result.rejectedReason {
                message = rejected
            } else if result.waitingForWiFi > 0 {
                message = "Abgeglichen · \(result.waitingForWiFi) große Pakete warten auf WLAN"
            } else {
                message = "Abgeglichen"
            }
        } catch SyncError.rateLimited(let retry) {
            message = SyncError.rateLimited(retry).localizedDescription
            retrySoon(seconds: retry ?? 65)
        } catch {
            message = error.localizedDescription
        }
        session.finishTasksAndInvalidate()
        state = store.state
        loadCachedStats()
        revision += 1
        running = false
    }

    /// Server is always source of truth: clear local cursor/cache and pull everything cleanly.
    func forceFullSync() async {
        guard !running, let store else { return }
        try? store.resetForFullSync()
        state = store.state
        revision += 1
        await sync(manual: true)
    }

    func loadStats(for year: Int, force: Bool = false) async {
        if !force, statsByYear[year] != nil { return }
        guard let store, let key = DeviceKey.read(), let api = SyncAPI(key: key) else { return }
        loadingStatsYear = year
        defer { loadingStatsYear = nil }
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let engine = SyncEngine(api: api, store: store, transport: session)
        if let data = try? await engine.fetchStats(year: year, timeZone: TimeZone.current.identifier),
           let decoded = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
            statsByYear[year] = decoded
        }
    }

    private func retrySoon(seconds: Int) {
        retryTask?.cancel()
        let wait = UInt64(max(10, min(180, seconds)))
        retryTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await self.sync()
        }
    }

    private var processingRegistered = false

    /// Registers the BGProcessingTask handler once at launch (SwiftUI's .backgroundTask only covers appRefresh).
    func registerProcessingTask() {
        guard !processingRegistered else { return }
        processingRegistered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.processingTaskID, using: nil) { [weak self] task in
            guard let processing = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor [weak self] in
                guard let self else {
                    processing.setTaskCompleted(success: false)
                    return
                }
                let job = Task { @MainActor in
                    await self.sync()
                    self.scheduleBackground()
                }
                processing.expirationHandler = {
                    job.cancel()
                }
                await job.value
                processing.setTaskCompleted(success: !job.isCancelled)
            }
        }
    }

    func scheduleBackground() {
        let refresh = BGAppRefreshTaskRequest(identifier: Self.taskID)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(refresh)

        // Schedule a longer processing task when bulk items are queued or tracks still need downloading.
        let needsProcessing = !state.outbox.isEmpty || state.tracks.values.contains(where: { !$0.loaded })
        if needsProcessing {
            let proc = BGProcessingTaskRequest(identifier: Self.processingTaskID)
            proc.requiresNetworkConnectivity = true
            proc.requiresExternalPower = false
            proc.earliestBeginDate = Date(timeIntervalSinceNow: 5 * 60)
            try? BGTaskScheduler.shared.submit(proc)
        }
    }

    // MARK: - Changes made in the app (server is updated on the next sync)

    func delete(track: UUID) { enqueue(.deleteTrack(track)) }
    func delete(photo: UUID) { enqueue(.deletePhoto(photo)) }
    func delete(zone: UUID) { enqueue(.deleteZone(zone)) }
    func addZone(lat: Double, lon: Double, radius: Int) { enqueue(.zone(lat: lat, lon: lon, radius: radius)) }

    /// Sends only the modified key as a patch so concurrent website settings are preserved.
    func setSetting(_ key: String, _ value: JSONValue) {
        enqueue(.settings([key: value]))
    }

    func dropOutboxItem(at index: Int) {
        guard let store, state.outbox.indices.contains(index) else { return }
        let item = state.outbox[index]
        try? store.update { $0.outbox.remove(at: index) }
        if case .photo(let client, _, _, _, _) = item {
            try? FileManager.default.removeItem(at: store.existingOutgoingFile(client))
        }
        state = store.state
        revision += 1
    }

    private func enqueue(_ item: SyncOutgoing) {
        guard let store else { return }
        try? store.enqueue(item)
        state = store.state
        revision += 1
        Task { await sync() }
    }

    // MARK: - Photos (downscaled <= 1600 px, EXIF time & GPS extracted)

    struct PhotoUploadResult {
        let saved: Bool
        let hasLocation: Bool
        let note: String
    }

    func addPhoto(image: UIImage, rawData: Data? = nil, fallbackPoint: GPSPoint? = nil, name: String? = nil) async -> PhotoUploadResult {
        guard let store else { return PhotoUploadResult(saved: false, hasLocation: false, note: "Speicher nicht bereit.") }

        let exif = rawData.flatMap(Self.extractEXIF)
        let taken = exif?.taken ?? Date()
        var lat = exif?.lat
        var lon = exif?.lon

        if lat == nil || lon == nil {
            if let recent = fallbackPoint, abs(Date().timeIntervalSince(recent.recordedAt)) <= 120 {
                lat = recent.latitude
                lon = recent.longitude
            } else if let here = await currentLocation() {
                lat = here.coordinate.latitude
                lon = here.coordinate.longitude
            }
        }

        let resized = Self.downscale(image, maxDimension: 1600)
        guard let jpeg = resized.jpegData(compressionQuality: 0.85) else {
            return PhotoUploadResult(saved: false, hasLocation: false, note: "Bild konnte nicht verarbeitet werden.")
        }
        let cleanName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try store.addPhoto(jpeg, taken: taken, lat: lat, lon: lon, name: cleanName?.isEmpty == true ? nil : cleanName)
            state = store.state
            revision += 1
            await sync()
            let located = lat != nil && lon != nil
            return PhotoUploadResult(
                saved: true,
                hasLocation: located,
                note: located ? "Foto mit Aufnahmeort in Sync-Warteschlange." : "Foto ohne GPS-Ort gespeichert."
            )
        } catch {
            return PhotoUploadResult(saved: false, hasLocation: false, note: error.localizedDescription)
        }
    }

    private static func downscale(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(1.0, maxDimension / max(size.width, size.height))
        let target = CGSize(width: max(1, (size.width * scale).rounded()),
                            height: max(1, (size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private struct EXIFMeta { let taken: Date?; let lat: Double?; let lon: Double? }

    private static func extractEXIF(_ data: Data) -> EXIFMeta? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        var taken: Date?
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let raw = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String) {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String,
               let tz = Self.parseOffset(offset) {
                df.timeZone = tz
            } else {
                df.timeZone = TimeZone.current
            }
            taken = df.date(from: raw)
        }
        var lat: Double?, lon: Double?
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let rawLat = gps[kCGImagePropertyGPSLatitude] as? Double,
           let rawLon = gps[kCGImagePropertyGPSLongitude] as? Double {
            let latRef = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() ?? "N"
            let lonRef = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() ?? "E"
            let signedLat = latRef == "S" ? -abs(rawLat) : abs(rawLat)
            let signedLon = lonRef == "W" ? -abs(rawLon) : abs(rawLon)
            if (-90...90).contains(signedLat), (-180...180).contains(signedLon) {
                lat = signedLat
                lon = signedLon
            }
        }
        return EXIFMeta(taken: taken, lat: lat, lon: lon)
    }

    private static func parseOffset(_ text: String) -> TimeZone? {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard s.count == 6, let sign = s.first, (sign == "+" || sign == "-"),
              let h = Int(s.dropFirst().prefix(2)), let m = Int(s.suffix(2)) else { return nil }
        let secs = (h * 3600 + m * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: secs)
    }

    // MARK: - Import & Export (server stays source of truth)

    func importFile(url: URL) async -> Result<(tracks: Int, points: Int), Error> {
        guard let store else { return .failure(ImportError.parseFailed("Lokaler Speicher nicht bereit.")) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let tracks = try TrackImporter.parse(data: data, filename: url.lastPathComponent)
            var totalPoints = 0
            for trk in tracks {
                totalPoints += try store.importFixes(trk.fixes, recording: UUID())
            }
            state = store.state
            revision += 1
            await sync(manual: true)
            return .success((tracks: tracks.count, points: totalPoints))
        } catch {
            return .failure(error)
        }
    }

    func exportTracks(_ trackIDs: [UUID]? = nil, format: ExportFormat) -> URL? {
        guard let store else { return nil }
        let ids: [UUID]
        if let trackIDs {
            ids = trackIDs
        } else {
            ids = state.tracks
                .filter(\.value.loaded)
                .sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
                .map(\.key)
        }
        let items: [ExportableTrack] = ids.compactMap { id in
            let pts = store.points(id).compactMap(TrackPoint.init)
            guard !pts.isEmpty else { return nil }
            let label = state.tracks[id]?.first?.formatted(date: .abbreviated, time: .shortened) ?? id.uuidString.lowercased()
            return ExportableTrack(id: id, name: "LH2GPX \(label)", points: pts)
        }
        guard !items.isEmpty else { return nil }
        let payload = TrackExporter.export(items, format: format)
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd-HHmm"
        let name = items.count == 1
            ? "lh2gpx-strecke-\(df.string(from: items[0].points[0].time)).\(format.fileExtension)"
            : "lh2gpx-export-\(df.string(from: Date())).\(format.fileExtension)"
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try payload.write(to: out, options: .atomic)
            return out
        } catch {
            return nil
        }
    }

    // MARK: - Photos view helpers

    struct GalleryPhoto: Identifiable {
        let id: UUID
        let serverID: UUID?
        let taken: Date?
        let name: String?
        let lat: Double?
        let lon: Double?
        let file: URL
        let pendingUpload: Bool
    }

    var allPhotos: [GalleryPhoto] {
        guard let store else { return [] }
        var out: [GalleryPhoto] = state.photos.map { id, p in
            let file = p.loaded ? store.existingPhotoFile(id)
                : (p.client.map(store.existingOutgoingFile) ?? store.existingPhotoFile(id))
            return GalleryPhoto(id: id, serverID: id, taken: p.taken, name: p.name,
                                lat: p.lat, lon: p.lon, file: file, pendingUpload: false)
        }
        for case .photo(let client, let taken, let lat, let lon, let name) in state.outbox {
            out.append(GalleryPhoto(id: client, serverID: nil, taken: taken, name: name,
                                    lat: lat, lon: lon, file: store.existingOutgoingFile(client), pendingUpload: true))
        }
        return out.sorted { ($0.taken ?? .distantPast) > ($1.taken ?? .distantPast) }
    }

    var mapPhotos: [GalleryPhoto] {
        allPhotos.filter { $0.lat != nil && $0.lon != nil }
    }

    // MARK: - On-demand single location

    func currentLocation() async -> CLLocation? {
        guard locationWait == nil else { return nil }
        let status = locator.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        return await withCheckedContinuation { continuation in
            locationWait = continuation
            locator.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            if status == .notDetermined {
                waitingForAuth = true
                locator.requestWhenInUseAuthorization()
            } else {
                locator.requestLocation()
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                self.finishLocation(nil)
            }
        }
    }

    private func finishLocation(_ location: CLLocation?) {
        waitingForAuth = false
        locationWait?.resume(returning: location)
        locationWait = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard self.waitingForAuth else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.waitingForAuth = false
                self.locator.requestLocation()
            case .denied, .restricted:
                self.finishLocation(nil)
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in
            self.finishLocation(last)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.finishLocation(nil)
        }
    }

    private func loadCachedStats() {
        guard let dir = store?.root.appendingPathComponent("stats"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        var loaded: [Int: [String: JSONValue]] = [:]
        for file in files where file.pathExtension == "json" {
            if let year = Int(file.deletingPathExtension().lastPathComponent),
               let data = try? Data(contentsOf: file),
               let obj = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
                loaded[year] = obj
            }
        }
        statsByYear = loaded
    }
}
