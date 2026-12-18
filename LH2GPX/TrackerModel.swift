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
    @Published private(set) var liveStatus = "Automatisches Senden ist aus."
    @Published private(set) var measuring = false
    @Published private(set) var singlePoint: GPSPoint?
    @Published private(set) var singleStatus = "Einmal messen, prüfen und bei Bedarf senden."
    @Published private(set) var singleSending = false
    @Published private(set) var singleSent = false
    @Published private(set) var lastSync: Date?
    @Published private(set) var synced = 0
    @Published private(set) var lastDelivery = "Noch keine Serverbestätigung"
    private var singleBatch: LiveBatch?
    private var singleStart: Date?
    private var measureTimeout: Task<Void, Never>?
    var liveWaiting: Int { livePoints.count }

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

    private func restoreLocalPolicy() {
        location.distanceFilter = 10
        location.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    private func endMeasurement(_ text: String) {
        measureTimeout?.cancel()
        measuring = false
        if !tracking { location.stopUpdatingLocation() }
        restoreLocalPolicy()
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
                  let batch = LiveBatch(points: [point], consentSince: since) else { continue }
            singlePoint = point
            singleBatch = batch
            endMeasurement("Nur auf diesem Bildschirm. Noch nicht gesendet.")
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
        singleStatus = "Warte auf Bestätigung …"
        do {
            let (data, response) = try await session.data(for: batch.request(key: key))
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200:
                let receipt = try JSONDecoder().decode(LiveBatch.Receipt.self, from: data)
                accepted(receipt, count: 1)
                singleSent = true
                singleStatus = receipt.duplicate ? "Bereits im Web gespeichert." : "Einzelner Standort im Web gespeichert."
            case 401, 403: singleStatus = "Gerät bestätigen und Empfang im Web freigeben."
            case 413: singleStatus = "Speicherkontingent erschöpft."
            case 429: singleStatus = "Zu viele Anfragen. Bitte später erneut versuchen."
            default: singleStatus = "Server hat die Anfrage abgelehnt."
            }
        } catch { singleStatus = "Keine Antwort. Du kannst denselben Punkt noch einmal senden. Er wird nur einmal gespeichert." }
    }

    private func accepted(_ receipt: LiveBatch.Receipt, count: Int) {
        lastSync = Date()
        synced += count
        lastDelivery = receipt.duplicate ? "Bereits gespeichert" : "Vom Server gespeichert"
    }
    @Published private var livePoints: [GPSPoint] = []
    private var liveTask: Task<Void, Never>?

    func stopLive(_ message: String = "Automatisches Senden ist aus.") {
        liveSince = nil
        restoreLocalPolicy()
        liveTask?.cancel()
        liveTask = nil
        livePoints.removeAll()
        liveStatus = message
    }

    func startLive() {
        guard tracking, liveSince == nil, !measuring, !singleSending else { return }
        guard let key = DeviceKey.read() else {
            liveStatus = "Verbinde dein iPhone zuerst mit der Website."
            return
        }
        let since = Date()
        liveSince = since
        beginFreshUpdates()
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
                            let receipt = try JSONDecoder().decode(LiveBatch.Receipt.self, from: data)
                            accepted(receipt, count: outgoing.points.count)
                            livePoints.removeFirst(outgoing.points.count)
                            liveStatus = "Vom Web bestätigt · noch \(livePoints.count) ausstehend"
                            batch = nil
                            delay = 5
                        case 401, 403:
                            stopLive("Öffne auf der Website „Meine Daten“ und erlaube den Empfang für dein iPhone.")
                            return
                        case 413:
                            stopLive("Speicherlimit erreicht. Versand beendet.")
                            return
                        case 404, 422:
                            stopLive("Die Website konnte die Standorte nicht annehmen.")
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
        guard storageReady, !measuring, !singleSending, !tracking, !requestingPermission else { return }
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
        if measuring { endMeasurement("Messung beendet.") }
        stopLive()
        startRequested = false
        requestingPermission = false
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        tracking = false
        status = "Aufnahme beendet"
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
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

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if measuring { capture(locations) }
        guard tracking, let queue else { return }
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
            do {
                try queue.append(point)
                if let since = liveSince, point.recordedAt >= since {
                    if livePoints.count < TrackerPolicy.capacity {
                        if livePoints.isEmpty { liveStatus = "Neuer Punkt erfasst · Übertragung folgt" }
                        livePoints.append(point)
                    }
                    else { stopLive("Zu viele Punkte warten auf eine Verbindung. Das Senden wurde gestoppt.") }
                }
                pending = try queue.count()
                lastPoint = point
                acceptedThisSession += 1
                status = "Du zeichnest deinen Weg auf"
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
        if measuring {
            if (error as? CLError)?.code == .locationUnknown { return }
            endMeasurement("GPS nicht verfügbar. Bitte erneut messen.")
            if !tracking { return }
        }
        if tracking {
            if (error as? CLError)?.code == .locationUnknown {
                status = "GPS vorübergehend nicht verfügbar."
            } else {
                stop()
                status = "Kein GPS-Empfang. Starte die Aufnahme erneut."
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
            transferStatus = "Die Übertragung ist unvollständig. Prüfe die übrigen Punkte auf deinem iPhone."
        }
    }

    func clear() {
        guard !singleSending, !measuring, !tracking, !sending, let queue else { return }
        do {
            try queue.clear()
            lastPoint = nil
            acceptedThisSession = 0
            singlePoint = nil
            singleBatch = nil
            singleStatus = "Einzelner Standort gelöscht"
            status = "Lokaler Puffer gelöscht"
        } catch { status = "Lokales Löschen nicht vollständig erfolgreich." }
        if let count = try? queue.count() { pending = count }
    }
}
