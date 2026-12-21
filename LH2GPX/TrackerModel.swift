import SwiftUI
@preconcurrency import CoreLocation
import Foundation
import UIKit

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Configurable tracking profiles balancing battery life and live update frequency.
enum TrackingProfile: String, CaseIterable, Identifiable, Codable {
    case eco, balanced, live, walking, vehicle, precision, individual
    var id: String { rawValue }
    var title: String {
        switch self {
        case .eco: return "Energiesparend"
        case .balanced: return "Alltag"
        case .live: return "Sport"
        case .walking: return "Spaziergang"
        case .vehicle: return "Fahrzeug"
        case .precision: return "Präzision"
        case .individual: return "Individuell"
        }
    }
    var subtitle: String { "Alle \(intervalSeconds) s · Live alle \(liveUploadSeconds) s" }
    var intervalSeconds: Int {
        switch self {
        case .eco: return 30
        case .balanced, .individual: return 10
        case .walking: return 3
        case .live: return 5
        case .vehicle: return 2
        case .precision: return 1
        }
    }
    var distanceFilter: CLLocationDistance {
        switch self {
        case .eco: return 25
        case .balanced, .individual: return 10
        case .walking: return 3
        case .vehicle: return 5
        case .live, .precision: return kCLDistanceFilterNone
        }
    }
    var desiredAccuracy: CLLocationAccuracy {
        switch self {
        case .eco, .balanced, .individual: return kCLLocationAccuracyNearestTenMeters
        default: return kCLLocationAccuracyBest
        }
    }
    var liveUploadSeconds: UInt64 {
        switch self {
        case .eco: return 45
        case .balanced, .individual: return 15
        case .walking, .live: return 5
        case .vehicle, .precision: return 3
        }
    }
}

@MainActor
final class TrackerModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var tracking = false
    @Published var profile: TrackingProfile {
        didSet {
            UserDefaults.standard.set(profile.rawValue, forKey: "tracker.profile")
            recordingInterval = profile == .individual ? Self.individualInterval : profile.intervalSeconds
            if tracking { applyLocationPolicy() }
        }
    }
    @Published private(set) var recordingInterval = 10
    @Published var legacyServerEnabled = UserDefaults.standard.bool(forKey: "tracker.legacyServer") {
        didSet { UserDefaults.standard.set(legacyServerEnabled, forKey: "tracker.legacyServer") }
    }
    @Published private(set) var authStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var requestingPermission = false
    @Published private(set) var sending = false
    @Published private(set) var pending = 0
    @Published private(set) var lastPoint: GPSPoint?
    @Published private(set) var sessionPoints: [GPSPoint] = []
    @Published private(set) var sessionStart: Date?
    @Published private(set) var sessionEnd: Date?
    @Published private(set) var sessionDistanceMetres: Double = 0
    @Published private(set) var acceptedThisSession = 0
    @Published private(set) var status = "Bereit"
    @Published private(set) var transferStatus = "Noch keine Übertragung"
    @Published private(set) var storageReady = false

    @Published private(set) var liveSince: Date?
    @Published private(set) var liveStatus = "Live-Senden ist aus."
    @Published private(set) var measuring = false
    @Published private(set) var singlePoint: GPSPoint?
    @Published private(set) var singleStatus = "Einmal messen, prüfen und bei Bedarf senden."
    @Published private(set) var singleSending = false
    @Published private(set) var singleSent = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var synced = 0
    @Published private(set) var lastDelivery = "Noch keine Serverbestätigung"
    @Published private(set) var livePoints: [GPSPoint] = []

    /// Bridges recorded points to SyncModel. `sentViaLive` prevents duplicate track creation.
    var savePending: (([GPSPoint], Bool) throws -> Void)?
    var onRecordingStateChanged: ((Bool) -> Void)?

    private let location = CLLocationManager()
    private var backgroundActivity: CLBackgroundActivitySession?
    private var queue: PointQueue?
    private var liveQueueURL: URL?
    private var startRequested = false
    private var liveRequestedOnStart = false
    private var singleBatch: LiveBatch?
    private var singleStart: Date?
    private var measureTimeout: Task<Void, Never>?
    private var liveTask: Task<Void, Never>?

    var liveWaiting: Int { livePoints.count }
    var hasAlwaysPermission: Bool { authStatus == .authorizedAlways }

    override init() {
        let savedProfile = UserDefaults.standard.string(forKey: "tracker.profile")
            .flatMap(TrackingProfile.init(rawValue:)) ?? .balanced
        self.profile = savedProfile
        self.recordingInterval = savedProfile == .individual ? Self.individualInterval : savedProfile.intervalSeconds
        super.init()
        location.delegate = self
        location.activityType = .other
        location.pausesLocationUpdatesAutomatically = false
        authStatus = location.authorizationStatus
        applyLocationPolicy()

        if let support = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) {
            let file = support.appendingPathComponent("LivePendingV1.json")
            liveQueueURL = file
            if FileManager.default.fileExists(atPath: file.path) {
                do { livePoints = try JSONDecoder().decode([GPSPoint].self, from: Data(contentsOf: file)) }
                catch { status = "GPS-Puffer nicht lesbar. Datei bleibt erhalten."; return }
            }
        } else { status = "GPS-Speicher nicht verfügbar."; return }
        do {
            let store = try PointQueue()
            pending = try store.count()
            queue = store
            storageReady = true
        } catch { status = "Lokaler Speicher nicht verfügbar. App nach Entsperrung neu öffnen." }
    }

    /// Hands any restored unsent live points (from a previous killed session) over to SyncStore.
    func drainRestoredLivePoints() {
        guard !tracking, liveSince == nil, !livePoints.isEmpty else { return }
        if transferPending() { onRecordingStateChanged?(false) }
    }

    @discardableResult
    private func transferPending() -> Bool {
        guard !livePoints.isEmpty else { return true }
        do {
            guard let savePending, let url = liveQueueURL else { throw CocoaError(.fileWriteUnknown) }
            try savePending(livePoints, true)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            livePoints.removeAll()
            return true
        } catch {
            liveStatus = "GPS-Punkte ausstehend. Speicher prüfen und Übernahme erneut versuchen."
            status = liveStatus
            return false
        }
    }

    private static var individualInterval: Int {
        let saved = UserDefaults.standard.integer(forKey: "tracker.individualInterval")
        return saved > 0 ? min(300, saved) : 10
    }

    func setRecordingInterval(_ seconds: Int) {
        guard !tracking, !requestingPermission else { return }
        recordingInterval = min(300, max(1, seconds))
        if profile == .individual { UserDefaults.standard.set(recordingInterval, forKey: "tracker.individualInterval") }
    }

    func requestAlwaysPermission() {
        switch location.authorizationStatus {
        case .notDetermined:
            location.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            location.requestAlwaysAuthorization()
        default:
            break
        }
    }

    private func applyLocationPolicy() {
        location.distanceFilter = profile.distanceFilter
        location.desiredAccuracy = profile.desiredAccuracy
    }

    @discardableResult private func persistLivePoints() -> Bool {
        guard let url = liveQueueURL else { return false }
        if livePoints.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return true
        }
        if let data = try? JSONEncoder().encode(livePoints) {
            do { try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
            catch { return false }
            var target = url
            var vals = URLResourceValues()
            vals.isExcludedFromBackup = true
            try? target.setResourceValues(vals)
            return true
        }
        return false
    }

    // MARK: - Single point measurement

    func measure() {
        guard liveSince == nil, !requestingPermission, !measuring, !singleSending else { return }
        measuring = true
        singlePoint = nil
        singleSent = false
        singleBatch = nil
        singleStart = Date()
        singleStatus = "Ermittle aktuelle Position …"
        measureTimeout = Task {
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            if !Task.isCancelled && measuring { endMeasurement("Keine aktuelle Messung. Bitte erneut versuchen.") }
        }
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: beginFreshUpdates()
        default: endMeasurement("Bitte Standortzugriff in den Einstellungen erlauben.")
        }
    }

    private func beginFreshUpdates() {
        location.distanceFilter = kCLDistanceFilterNone
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.startUpdatingLocation()
    }

    private func endMeasurement(_ text: String) {
        measureTimeout?.cancel()
        measuring = false
        if !tracking { location.stopUpdatingLocation() }
        applyLocationPolicy()
        singleStatus = text
    }

    private func capture(_ locations: [CLLocation]) {
        guard let since = singleStart else { return }
        for item in locations.sorted(by: { $0.timestamp > $1.timestamp }) {
            let point = GPSPoint(id: UUID(), recordedAt: item.timestamp,
                latitude: item.coordinate.latitude, longitude: item.coordinate.longitude,
                horizontalAccuracy: item.horizontalAccuracy,
                altitude: item.verticalAccuracy >= 0 ? item.altitude : nil, speed: nil)
            guard TrackerPolicy.accepts(point, after: nil, now: Date()),
                  let batch = LiveBatch(points: [point], consentSince: since, batteryPercent: currentBatteryPercent()) else { continue }
            singlePoint = point
            singleBatch = batch
            endMeasurement("Gemessen. Bereit zum Senden.")
            return
        }
        singleStatus = "Warte auf eine frische Position mit höchstens 100 m Ungenauigkeit …"
    }

    func sendSingle() async {
        guard !singleSending, !singleSent, liveSince == nil, let batch = singleBatch else { return }
        guard let key = DeviceKey.read() else { singleStatus = "Zuerst Gerät koppeln."; return }
        singleSending = true
        defer { singleSending = false }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        singleStatus = "Sende Standort …"
        do {
            let (data, response) = try await session.data(for: batch.request(key: key))
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200:
                let receipt = try JSONDecoder().decode(LiveBatch.Receipt.self, from: data)
                accepted(receipt, count: 1)
                singleSent = true
                singleStatus = receipt.duplicate ? "Bereits im Webkonto gespeichert." : "Standort im Webkonto gespeichert."
            case 401, 403: singleStatus = "Gerät bestätigen und Empfang auf der Website freigeben."
            case 413: singleStatus = "Speicherkontingent erschöpft."
            case 429: singleStatus = "Zu viele Anfragen. Bitte später erneut versuchen."
            default: singleStatus = "Server hat die Anfrage abgelehnt."
            }
        } catch { singleStatus = "Keine Antwort. Du kannst denselben Punkt erneut senden." }
    }

    private func accepted(_ receipt: LiveBatch.Receipt, count: Int) {
        lastSync = Date()
        synced += count
        lastDelivery = receipt.duplicate ? "Bereits gespeichert" : "Vom Server bestätigt"
    }

    // MARK: - Live background streaming

    func stopLive(_ message: String = "Live-Senden ist aus.", keepPending: Bool = false) {
        liveSince = nil
        applyLocationPolicy()
        liveTask?.cancel()
        liveTask = nil
        liveStatus = message
        if !keepPending { transferPending() }
    }

    func startLive() {
        guard tracking, liveSince == nil, !measuring, !singleSending else { return }
        guard let key = DeviceKey.read() else {
            liveStatus = "Verbinde dein iPhone zuerst mit der Website."
            return
        }
        // Prompt for Always authorization when currently only WhenInUse so background sessions survive lock/suspend.
        if location.authorizationStatus == .authorizedWhenInUse {
            location.requestAlwaysAuthorization()
        }
        guard transferPending() else { return }
        let since = Date()
        liveSince = since
        applyLocationPolicy()
        liveStatus = "Live aktiv (\(profile.title)) · warte auf GPS …"

        liveTask = Task { [weak self] in
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.urlCache = nil
            config.waitsForConnectivity = true
            let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            var batch: LiveBatch?
            var backoff: UInt64 = 0
            while !Task.isCancelled {
                guard let self, self.liveSince == since else { return }
                let baseDelay = self.profile.liveUploadSeconds
                if batch == nil && !self.livePoints.isEmpty {
                    let chunk = Array(self.livePoints.prefix(128))
                    let earliest = chunk.map(\.recordedAt).min() ?? since
                    batch = LiveBatch(points: chunk, consentSince: min(since, earliest), batteryPercent: currentBatteryPercent())
                }
                if let outgoing = batch {
                    // Keychain is AfterFirstUnlockThisDeviceOnly, so read() stays available with locked screen.
                    guard DeviceKey.read() == key else {
                        self.stopLive("Geräteschlüssel entfernt. Live-Senden beendet.", keepPending: true)
                        return
                    }
                    var bgID: UIBackgroundTaskIdentifier = .invalid
                    bgID = UIApplication.shared.beginBackgroundTask(withName: "lh2gpx.live.upload") {
                        if bgID != .invalid {
                            UIApplication.shared.endBackgroundTask(bgID)
                            bgID = .invalid
                        }
                    }
                    defer {
                        if bgID != .invalid {
                            UIApplication.shared.endBackgroundTask(bgID)
                            bgID = .invalid
                        }
                    }
                    do {
                        let (data, response) = try await session.data(for: outgoing.request(key: key))
                        guard !Task.isCancelled, self.liveSince == since else { return }
                        let http = response as? HTTPURLResponse
                        switch http?.statusCode {
                        case 200:
                            let receipt = try JSONDecoder().decode(LiveBatch.Receipt.self, from: data)
                            self.accepted(receipt, count: outgoing.points.count)
                            let removeCount = min(outgoing.points.count, self.livePoints.count)
                            self.livePoints.removeFirst(removeCount)
                            self.persistLivePoints()
                            self.liveStatus = self.livePoints.isEmpty
                                ? "Live bestätigt (\(Date().formatted(date: .omitted, time: .shortened)))"
                                : "Bestätigt · \(self.livePoints.count) warten"
                            batch = nil
                            backoff = 0
                        case 401, 403:
                            self.stopLive("Auf der Website unter „Meine Daten → Geräte“ Empfang erlauben.", keepPending: true)
                            return
                        case 413:
                            self.stopLive("Webkonto-Speicher voll. Live-Senden gestoppt.", keepPending: true)
                            return
                        case 429:
                            let retryAfter = http?.value(forHTTPHeaderField: "Retry-After").flatMap(UInt64.init) ?? 30
                            backoff = max(retryAfter, min(120, max(15, backoff * 2)))
                            self.liveStatus = "Server-Limit · neuer Versuch in \(backoff) s"
                        case 404, 422:
                            self.stopLive("Server hat das Paket abgelehnt (HTTP \(http?.statusCode ?? 0)).", keepPending: true)
                            return
                        default:
                            throw URLError(.badServerResponse)
                        }
                    } catch {
                        guard !Task.isCancelled, self.liveSince == since else { return }
                        backoff = backoff == 0 ? 10 : min(120, backoff * 2)
                        self.liveStatus = "Offline · \(self.livePoints.count) zwischengespeichert · Versuch in \(backoff) s"
                    }
                }
                let waitSeconds = backoff > 0 ? backoff : baseDelay
                try? await Task.sleep(nanoseconds: waitSeconds * 1_000_000_000)
            }
        }
    }

    private func currentBatteryPercent() -> Int? {
        #if canImport(UIKit)
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        return level >= 0 ? Int((level * 100).rounded()) : nil
        #else
        return nil
        #endif
    }

    private func updateLiveActivity() {
        guard tracking else { return }
        let dist = sessionDistanceMetres
        let dur = max(0, Int(Date().timeIntervalSince(sessionStart ?? Date())))
        LiveActivityBridge.update(
            distanceMetres: dist,
            durationSeconds: dur,
            pointCount: acceptedThisSession,
            liveActive: liveSince != nil,
            profileTitle: profile.title
        )
    }

    func start(withLive: Bool = false) {
        guard storageReady, !measuring, !singleSending, !tracking, !requestingPermission else { return }
        guard transferPending() else { return }
        startRequested = true
        liveRequestedOnStart = withLive
        switch location.authorizationStatus {
        case .notDetermined:
            requestingPermission = true
            status = "Standortfreigabe erforderlich"
            location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            begin()
        default:
            startRequested = false
            liveRequestedOnStart = false
            status = "Standortzugriff in den iOS-Einstellungen erlauben."
        }
    }

    private func begin() {
        guard startRequested, !tracking else { return }
        startRequested = false
        requestingPermission = false
        acceptedThisSession = 0
        synced = 0
        sessionPoints = []
        sessionDistanceMetres = 0
        sessionStart = Date()
        sessionEnd = nil
        lastPoint = nil
        applyLocationPolicy()
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        backgroundActivity = CLBackgroundActivitySession()
        tracking = true
        status = "Aufnahme läuft (\(profile.title))"
        location.startUpdatingLocation()
        onRecordingStateChanged?(true)
        if liveRequestedOnStart {
            liveRequestedOnStart = false
            if DeviceKey.present { startLive() }
        }
        LiveActivityBridge.start(profileTitle: profile.title, liveActive: liveSince != nil)
    }

    func stop() {
        LiveActivityBridge.end()
        if measuring { endMeasurement("Messung beendet.") }
        let hadLive = liveSince != nil
        stopLive(hadLive && !livePoints.isEmpty ? "Aufnahme beendet · \(livePoints.count) Punkte werden synchronisiert." : "Live-Senden ist aus.",
                 keepPending: !livePoints.isEmpty)
        startRequested = false
        liveRequestedOnStart = false
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        backgroundActivity?.invalidate()
        backgroundActivity = nil
        let wasTracking = tracking
        tracking = false
        if sessionStart != nil { sessionEnd = Date() }
        status = "Aufnahme beendet"
        // Hand over any unsent live points to SyncStore so nothing is lost if live ended while offline.
        transferPending()
        if wasTracking { onRecordingStateChanged?(false) }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.handleAuthorizationChange(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in
            self.handleLocations(locations)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.handleLocationError(error)
        }
    }

    private func handleAuthorizationChange(_ newStatus: CLAuthorizationStatus) {
        authStatus = newStatus
        switch newStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if measuring { beginFreshUpdates() } else if startRequested { begin() }
        case .denied, .restricted:
            if measuring { endMeasurement("Standortzugriff verweigert.") }
            stop()
            status = "Standortzugriff nicht erlaubt."
        case .notDetermined: break
        @unknown default:
            stop()
            status = "Unbekannter Berechtigungsstatus."
        }
    }

    private func handleLocations(_ locations: [CLLocation]) {
        if measuring { capture(locations) }
        guard tracking else { return }
        for item in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            let point = GPSPoint(id: UUID(), recordedAt: item.timestamp,
                latitude: item.coordinate.latitude, longitude: item.coordinate.longitude,
                horizontalAccuracy: item.horizontalAccuracy,
                altitude: item.verticalAccuracy >= 0 && item.altitude.isFinite ? item.altitude : nil,
                speed: item.speed >= 0 && item.speed.isFinite ? item.speed : nil)
            let interval = TimeInterval(recordingInterval)
            if let since = liveSince {
                guard TrackerPolicy.acceptsLive(point, since: since, previous: lastPoint, now: Date(), interval: interval) else { continue }
            } else if !TrackerPolicy.accepts(point, after: lastPoint, now: Date(), interval: interval) {
                continue
            }

            if let prev = lastPoint {
                let d = TrackAnalytics.haversine(lat1: prev.latitude, lon1: prev.longitude, lat2: point.latitude, lon2: point.longitude)
                let dt = point.recordedAt.timeIntervalSince(prev.recordedAt)
                if dt >= 0 && dt <= 300 && (dt == 0 || d / dt <= 1200.0 / 3.6) {
                    sessionDistanceMetres += d
                }
            }
            sessionPoints.append(point)
            if sessionPoints.count > 10_000 { sessionPoints.removeFirst(sessionPoints.count - 10_000) }
            updateLiveActivity()

            let sentViaLive: Bool
            if let since = liveSince, point.recordedAt >= since {
                if livePoints.count < TrackerPolicy.capacity {
                    if livePoints.isEmpty { liveStatus = "Neuer Punkt erfasst · Übertragung läuft" }
                    livePoints.append(point)
                    guard persistLivePoints() else {
                        stop()
                        status = "GPS-Puffer konnte nicht gespeichert werden. Aufnahme gestoppt."
                        return
                    }
                    sentViaLive = true
                } else {
                    sentViaLive = false
                }
            } else {
                sentViaLive = false
            }

            // Optional legacy external server queue — only populated when explicitly enabled.
            if legacyServerEnabled, let queue, (try? queue.count()) ?? 0 < TrackerPolicy.capacity {
                try? queue.append(point)
                pending = (try? queue.count()) ?? pending
            }

            lastPoint = point
            acceptedThisSession += 1
            status = liveSince != nil ? "Aufnahme & Live aktiv" : "Aufnahme läuft"
            if !sentViaLive {
                do {
                    guard let savePending else { throw CocoaError(.fileWriteUnknown) }
                    try savePending([point], false)
                } catch {
                    livePoints.append(point)
                    persistLivePoints()
                    stop()
                    status = "Speicherfehler. Aufnahme gestoppt. GPS-Puffer prüfen."
                    return
                }
            }
        }
    }

    private func handleLocationError(_ error: Error) {
        if measuring {
            if (error as? CLError)?.code == .locationUnknown { return }
            endMeasurement("GPS nicht verfügbar. Bitte erneut messen.")
            if !tracking { return }
        }
        if tracking {
            let code = (error as? CLError)?.code
            if code == .denied {
                stop()
                status = "Standortzugriff verweigert."
            } else {
                // Transient GPS loss in tunnels/indoors must not kill background tracking.
                status = "Warte auf GPS-Signal …"
            }
        }
    }

    // MARK: - Optional legacy third-party server upload

    func send(endpoint: String, token: String) async {
        guard !sending, let queue else { return }
        sending = true
        defer { sending = false; if let count = try? queue.count() { pending = count } }
        do {
            let url = try TrackerPolicy.endpoint(endpoint)
            let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, clean.utf8.allSatisfy({ (33...126).contains($0) })
            else { throw TrackerError.missingToken }
            let batch = try queue.batch()
            guard !batch.isEmpty else { transferStatus = "Keine offenen Punkte."; return }
            var req = URLRequest(url: url, timeoutInterval: 30)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer " + clean, forHTTPHeaderField: "Authorization")
            req.httpBody = try TrackerPolicy.encoder().encode(UploadBatch(points: batch))
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieStorage = nil
            config.urlCache = nil
            let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            transferStatus = "Übertrage \(batch.count) Punkte …"
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw TrackerError.invalidResponse }
            guard (200...299).contains(http.statusCode) else { throw TrackerError.http(http.statusCode) }
            guard data.count <= 64 * 1024,
                  let receipt = try? JSONDecoder().decode(UploadReceipt.self, from: data)
            else { throw TrackerError.invalidResponse }
            let accepted = try receipt.verified(for: batch)
            try queue.acknowledge(accepted)
            transferStatus = "\(accepted.count) von \(batch.count) Punkten bestätigt."
        } catch let error as TrackerError {
            transferStatus = error.localizedDescription
        } catch {
            transferStatus = "Übertragung unvollständig. Übrige Punkte bleiben lokal erhalten."
        }
    }

    func clear() {
        guard !singleSending, !measuring, !tracking, !sending, let queue else { return }
        do {
            try queue.clear()
            lastPoint = nil
            sessionPoints = []
            sessionDistanceMetres = 0
            acceptedThisSession = 0
            singlePoint = nil
            singleBatch = nil
            singleStatus = "Einzelner Standort gelöscht"
            status = "Lokaler Fremdserver-Puffer gelöscht"
        } catch { status = "Lokales Löschen fehlgeschlagen." }
        if let count = try? queue.count() { pending = count }
    }
}
