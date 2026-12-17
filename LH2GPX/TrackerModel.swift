import SwiftUI
@preconcurrency import CoreLocation
import Foundation

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

@MainActor
final class TrackerModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var tracking = false
    @Published private(set) var recordingInterval = 10
    func setRecordingInterval(_ seconds: Int) {
        guard !tracking, !requestingPermission else { return }
        recordingInterval = min(300, max(1, seconds))
    }
    @Published private(set) var requestingPermission = false
    @Published private(set) var sending = false
    @Published private(set) var pending = 0
    @Published private(set) var lastPoint: GPSPoint?
    @Published private(set) var acceptedThisSession = 0
    @Published private(set) var status = "Bereit"
    @Published private(set) var transferStatus = "Noch keine Übertragung"
    @Published private(set) var storageReady = false
    private let location = CLLocationManager()
    private var queue: PointQueue?
    private var startRequested = false
    @Published private(set) var liveSince: Date?
    @Published private(set) var liveStatus = "Live-Versand aus"
    private var livePoints: [GPSPoint] = []
    private var liveTask: Task<Void, Never>?

    func stopLive(_ message: String = "Live-Versand aus") {
        liveSince = nil
        liveTask?.cancel()
        liveTask = nil
        livePoints.removeAll()
        liveStatus = message
    }

    func startLive() {
        guard tracking, liveSince == nil else { return }
        guard let key = DeviceKey.read() else {
            liveStatus = "Gerät zuerst koppeln und im Web bestätigen."
            return
        }
        let since = Date()
        liveSince = since
        liveStatus = "Warte auf einen neuen GPS-Punkt …"
        liveTask = Task {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.urlCache = nil
            let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            var batch: LiveBatch?
            var delay: UInt64 = 5
            while !Task.isCancelled && liveSince == since {
                if batch == nil && !livePoints.isEmpty {
                    batch = LiveBatch(points: Array(livePoints.prefix(128)), consentSince: since)
                }
                if let outgoing = batch {
                    guard DeviceKey.read() == key else {
                        stopLive("Schlüssel nicht verfügbar. Versand beendet.")
                        return
                    }
                    do {
                        let (data, response) = try await session.data(for: outgoing.request(key: key))
                        guard !Task.isCancelled, liveSince == since else { return }
                        switch (response as? HTTPURLResponse)?.statusCode {
                        case 200:
                            _ = try JSONDecoder().decode(LiveBatch.Receipt.self, from: data)
                            livePoints.removeFirst(outgoing.points.count)
                            liveStatus = "Vom Web bestätigt · noch \(livePoints.count) ausstehend"
                            batch = nil
                            delay = 5
                        case 401, 403:
                            stopLive("Bitte Gerät und Empfang in Meine Daten freigeben.")
                            return
                        case 413:
                            stopLive("Speicherlimit erreicht. Versand beendet.")
                            return
                        case 404, 422:
                            stopLive("Live-Endpunkt nicht verfügbar oder Daten abgelehnt.")
                            return
                        default: throw URLError(.badServerResponse)
                        }
                    } catch {
                        guard !Task.isCancelled && liveSince == since else { return }
                        delay = min(60, delay * 2)
                        liveStatus = "Keine Bestätigung · neuer Versuch in \(delay) s"
                    }
                }
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            }
        }
    }

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        location.distanceFilter = 10
        location.activityType = .other
        location.pausesLocationUpdatesAutomatically = false
        do {
            let store = try PointQueue()
            pending = try store.count()
            queue = store
            storageReady = true
        } catch { status = "Lokaler Speicher nicht verfügbar. App nach Entsperrung neu öffnen." }
    }

    func start() {
        guard storageReady, !tracking, !requestingPermission else { return }
        guard pending < TrackerPolicy.capacity else {
            status = TrackerError.queueFull.localizedDescription
            return
        }
        startRequested = true
        switch location.authorizationStatus {
        case .notDetermined:
            requestingPermission = true
            status = "Standortfreigabe erforderlich"
            location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            begin()
        default:
            startRequested = false
            status = "Standortzugriff in den iOS-Einstellungen erlauben."
        }
    }

    private func begin() {
        guard startRequested, !tracking else { return }
        startRequested = false
        requestingPermission = false
        acceptedThisSession = 0
        lastPoint = nil
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        tracking = true
        status = "Warte auf GPS-Messung"
        location.startUpdatingLocation()
    }

    func stop() {
        stopLive()
        startRequested = false
        requestingPermission = false
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        tracking = false
        status = "Tracking beendet"
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if startRequested { begin() }
        case .denied, .restricted:
            stop()
            status = "Standortzugriff nicht erlaubt."
        case .notDetermined: break
        @unknown default:
            stop()
            status = "Unbekannter Berechtigungsstatus."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard tracking, let queue else { return }
        for item in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            let point = GPSPoint(id: UUID(), recordedAt: item.timestamp,
                latitude: item.coordinate.latitude, longitude: item.coordinate.longitude,
                horizontalAccuracy: item.horizontalAccuracy,
                altitude: item.verticalAccuracy >= 0 && item.altitude.isFinite ? item.altitude : nil,
                speed: item.speed >= 0 && item.speed.isFinite ? item.speed : nil)
            guard TrackerPolicy.accepts(point, after: lastPoint, now: Date(), interval: TimeInterval(recordingInterval)) else { continue }
            do {
                try queue.append(point)
                if let since = liveSince, point.recordedAt >= since {
                    if livePoints.count < TrackerPolicy.capacity { livePoints.append(point) }
                    else { stopLive("Live-Puffer voll. Versand beendet.") }
                }
                pending = try queue.count()
                lastPoint = point
                acceptedThisSession += 1
                status = "GPS-Aufzeichnung aktiv"
                if pending >= TrackerPolicy.capacity {
                    stop()
                    status = TrackerError.queueFull.localizedDescription
                    break
                }
            } catch {
                stop()
                status = "Aufzeichnung gestoppt: \(error.localizedDescription)"
                break
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if tracking {
            if (error as? CLError)?.code == .locationUnknown {
                status = "GPS vorübergehend nicht verfügbar."
            } else {
                stop()
                status = "GPS-Fehler. Bitte Tracking erneut starten."
            }
        }
    }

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
            transferStatus = "Übertragung oder lokale Bestätigungsverarbeitung fehlgeschlagen. Nicht entfernte Punkte bleiben lokal."
        }
    }

    func clear() {
        guard !tracking, !sending, let queue else { return }
        do {
            try queue.clear()
            lastPoint = nil
            acceptedThisSession = 0
            status = "Lokaler Puffer gelöscht"
        } catch { status = "Lokales Löschen nicht vollständig erfolgreich." }
        if let count = try? queue.count() { pending = count }
    }
}
