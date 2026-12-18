import BackgroundTasks
import Combine
import CoreLocation
import Foundation
import Network
import UIKit

/// App side of the Webkonto sync: local copy, triggers (open, button, background refresh),
/// network policy and recorded points/photos. The engine itself lives in SyncCore.swift.
@MainActor
final class SyncModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let taskID = "de.roeber.lh2gpx.sync"

    @Published private(set) var state = SyncState()
    @Published private(set) var running = false
    @Published private(set) var message = "Noch kein Abgleich"
    @Published private(set) var stats: [String: JSONValue] = [:]
    @Published private(set) var allStats: [String: JSONValue] = [:]
    @Published private(set) var onWiFi = false
    @Published var allowCellular = UserDefaults.standard.bool(forKey: "sync.cellular") {
        didSet { UserDefaults.standard.set(allowCellular, forKey: "sync.cellular") }
    }
    @Published var showPhotos = UserDefaults.standard.object(forKey: "sync.photos") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showPhotos, forKey: "sync.photos") }
    }

    private(set) var store: SyncStore?
    private let monitor = NWPathMonitor()
    private var recording: UUID?
    private var bag = Set<AnyCancellable>()
    private let locator = CLLocationManager()
    private var locationWait: CheckedContinuation<CLLocation?, Never>?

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
        loadStats()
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

    /// Every recording (start → stop) becomes one track in the Webkonto.
    func attach(_ tracker: TrackerModel) {
        guard bag.isEmpty else { return }
        tracker.$tracking.removeDuplicates().sink { [weak self] on in
            self?.recording = on ? UUID() : nil
        }.store(in: &bag)
        tracker.$lastPoint.compactMap { $0 }.removeDuplicates().sink { [weak self] point in
            guard let self, let recording = self.recording, let store = self.store else { return }
            try? store.record(point, recording: recording)
            self.state = store.state
        }.store(in: &bag)
    }

    func sync(manual: Bool = false) async {
        guard !running, let store else { return }
        guard let key = DeviceKey.read(), let api = SyncAPI(key: key) else {
            if manual { message = "Verbinde die App zuerst mit der Website." }
            return
        }
        running = true
        message = "Abgleich läuft …"
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        let engine = SyncEngine(api: api, store: store, transport: session)
        let year = Calendar.current.component(.year, from: Date())
        do {
            let result = try await engine.run(allowBulk: bulkAllowed, year: year, timeZone: TimeZone.current.identifier)
            if result.throttled {
                let open = store.state.tracks.values.filter { !$0.loaded }.count
                message = "Erster Abgleich läuft: noch \(open) Strecken werden geladen."
                retrySoon()
            } else {
                message = result.waitingForWiFi > 0
                    ? "Abgeglichen. \(result.waitingForWiFi) große Übertragungen warten auf WLAN."
                    : "Abgeglichen"
            }
        } catch SyncError.rateLimited {
            message = SyncError.rateLimited.localizedDescription
            retrySoon()
        } catch {
            message = error.localizedDescription
        }
        session.finishTasksAndInvalidate()
        state = store.state
        loadStats()
        running = false
    }

    /// Continues after the server's rate-limit window (one minute) while the app is open.
    private func retrySoon() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 65_000_000_000)
            await self.sync()
        }
    }

    func scheduleBackground() {
        let request = BGAppRefreshTaskRequest(identifier: Self.taskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Changes made in the app (server is updated on the next sync)

    func delete(track: UUID) { enqueue(.deleteTrack(track)) }
    func delete(photo: UUID) { enqueue(.deletePhoto(photo)) }
    func delete(zone: UUID) { enqueue(.deleteZone(zone)) }
    func addZone(lat: Double, lon: Double, radius: Int) { enqueue(.zone(lat: lat, lon: lon, radius: radius)) }

    func setSetting(_ key: String, _ value: JSONValue) {
        var data = state.settings
        data[key] = value
        enqueue(.settings(data))
    }

    private func enqueue(_ item: SyncOutgoing) {
        guard let store else { return }
        try? store.enqueue(item)
        state = store.state
        Task { await sync() }
    }

    func addPhoto(_ image: UIImage) async {
        guard let store, let jpeg = image.jpegData(compressionQuality: 0.85) else { return }
        let place = await currentLocation()
        _ = try? store.addPhoto(jpeg, taken: Date(), lat: place?.coordinate.latitude, lon: place?.coordinate.longitude)
        state = store.state
        await sync()
    }

    /// Photos for the map: synced ones and those still waiting for upload.
    struct MapPhoto: Identifiable { let id: UUID; let lat: Double; let lon: Double; let file: URL }

    var mapPhotos: [MapPhoto] {
        guard let store else { return [] }
        var out: [MapPhoto] = state.photos.compactMap { id, p -> MapPhoto? in
            guard let lat = p.lat, let lon = p.lon else { return nil }
            let file = p.loaded ? store.photoFile(id) : p.client.map(store.outgoingFile) ?? store.photoFile(id)
            return MapPhoto(id: id, lat: lat, lon: lon, file: file)
        }
        for case .photo(let client, _, let lat?, let lon?) in state.outbox {
            out.append(MapPhoto(id: client, lat: lat, lon: lon, file: store.outgoingFile(client)))
        }
        return out
    }

    func currentLocation() async -> CLLocation? {
        let status = locator.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways, locationWait == nil else { return nil }
        return await withCheckedContinuation { continuation in
            locationWait = continuation
            locator.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            locator.requestLocation()
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                self.finishLocation(nil)
            }
        }
    }

    private func finishLocation(_ location: CLLocation?) {
        locationWait?.resume(returning: location)
        locationWait = nil
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finishLocation(locations.last)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finishLocation(nil)
    }

    private func loadStats() {
        func read(_ year: Int) -> [String: JSONValue]? {
            guard let file = store?.statsFile(year), let data = try? Data(contentsOf: file) else { return nil }
            return try? JSONDecoder().decode([String: JSONValue].self, from: data)
        }
        if let value = read(Calendar.current.component(.year, from: Date())) { stats = value }
        if let value = read(0) { allStats = value }
    }
}
