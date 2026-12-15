import CoreLocation
import Foundation
import LH2GPXCore
import Observation
import SwiftData

/// Zeichnet einen Weg auf, auch im Hintergrund (Berechtigung „Beim Verwenden“ reicht
/// dank CLBackgroundActivitySession). Die Punkte werden laufend in eine Datei
/// geschrieben, damit nach einem Absturz nichts verloren geht.
@Observable
final class LocationRecorder {
    static let shared = LocationRecorder()

    private(set) var isRecording = false
    private(set) var points: [TrackPoint] = []
    private(set) var distanceMeters: Double = 0
    private(set) var startDate: Date?
    /// Aktuelle Geschwindigkeit in m/s, falls Core Location sie liefert.
    private(set) var currentSpeed: Double?
    private(set) var horizontalAccuracy: Double?
    /// Auto-Pause: steht man länger still, läuft die Bewegungszeit nicht weiter.
    private(set) var isPaused = false
    private(set) var pauseStart: Date?
    private(set) var pausedSeconds: TimeInterval = 0
    /// Während der Aufnahme gesetzte Wegpunkte.
    private(set) var waypoints: [TrackPoint] = []
    var message: String?

    /// Beginn für die Anzeige der Bewegungszeit (Start plus Pausen).
    var movingTimerStart: Date? {
        startDate?.addingTimeInterval(pausedSeconds)
    }

    @ObservationIgnored private var lastLocation: CLLocation?
    @ObservationIgnored private var lastMovement: Date?
    private static let pauseAfter: TimeInterval = 45
    private static let pauseSpeed: Double = 0.4

    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var unsavedCount = 0

    /// Punkte schlechter als 50 m oder näher als der eingestellte Abstand werden verworfen.
    private static let maxAccuracy: Double = 50
    @ObservationIgnored private var minSpacing: Double = 5

    func start() {
        guard !isRecording else { return }
        guard !ImportCoordinator.shared.busy,!ImportCoordinator.shared.benchmarkRunning else {
            message = String(localized:"Während des Imports kann keine neue Aufnahme gestartet werden.")
            return
        }
        isRecording = true
        points = []
        distanceMeters = 0
        startDate = .now
        message = nil
        isPaused = false
        pauseStart = nil
        pausedSeconds = 0
        waypoints = []
        horizontalAccuracy = nil
        lastLocation = nil
        lastMovement = .now
        UserDefaults.standard.set(startDate, forKey: Self.draftStartKey)

        minSpacing = AppSettings.recordingSpacing
        let configuration: CLLocationUpdate.LiveConfiguration = switch AppSettings.recordingMode {
        case .fitness: .fitness
        case .car: .automotiveNavigation
        case .other: .otherNavigation
        case .airborne: .airborne
        }

        serviceSession = CLServiceSession(authorization: .whenInUse)
        backgroundSession = CLBackgroundActivitySession()
        updatesTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(configuration) {
                    guard let self, self.isRecording else { return }
                    if update.authorizationDenied || update.authorizationDeniedGlobally {
                        self.message = String(localized: "Kein Zugriff auf den Standort. Erlaube ihn in den Einstellungen unter Datenschutz → Ortungsdienste.")
                    }
                    if let location = update.location { self.add(location) }
                }
            } catch {
                self?.message = String(localized: "Die Standortabfrage wurde beendet.")
            }
        }
    }

    /// Beendet die Aufnahme und speichert den Weg. Gibt nil zurück, wenn zu wenig Punkte da sind.
    @discardableResult
    func stop(in context: ModelContext) -> Track? {
        guard isRecording else { return nil }
        isRecording = false
        updatesTask?.cancel()
        updatesTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
        serviceSession?.invalidate()
        serviceSession = nil

        let track = Self.save(points: points, start: startDate ?? .now, name: nil, waypoints: waypoints, in: context)
        Self.clearDraft()
        points = []
        waypoints = []
        distanceMeters = 0
        startDate = nil
        currentSpeed = nil
        horizontalAccuracy = nil
        isPaused = false
        pauseStart = nil
        pausedSeconds = 0
        if let track {
            // Ortsbasierten Titel ermitteln, danach Spotlight aktualisieren.
            Task {
                await TitleService.titleIfNeeded(track)
                if let day = track.day { await TitleService.titleIfNeeded(day) }
                await SpotlightService.reindexRecent()
            }
        }
        return track
    }

    /// Setzt einen Wegpunkt an der aktuellen Position.
    func addWaypoint() {
        guard isRecording else { return }
        let point = lastLocation.map {
            TrackPoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude, timestamp: .now,
                       elevation: $0.verticalAccuracy >= 0 ? $0.altitude : nil)
        } ?? points.last
        guard let point else {
            message = String(localized: "Noch keine Position – warte einen Moment.")
            return
        }
        waypoints.append(point)
    }

    private func updatePause(moving: Bool, at time: Date) {
        guard AppSettings.autoPauseEnabled else { return }
        if moving {
            lastMovement = time
            if isPaused, let pauseStart {
                pausedSeconds += time.timeIntervalSince(pauseStart)
                isPaused = false
                self.pauseStart = nil
            }
        } else if !isPaused, let lastMovement, time.timeIntervalSince(lastMovement) > Self.pauseAfter {
            isPaused = true
            pauseStart = lastMovement
        }
    }

    private func add(_ location: CLLocation) {
        horizontalAccuracy = location.horizontalAccuracy.isFinite && location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= Self.maxAccuracy else { return }
        currentSpeed = location.speed >= 0 ? location.speed : nil
        lastLocation = location
        let point = TrackPoint(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            timestamp: location.timestamp,
            elevation: location.verticalAccuracy >= 0 ? location.altitude : nil
        )
        if let last = points.last {
            let step = TrackStats.distance(last, point)
            let isSlow = location.speed >= 0 && location.speed < Self.pauseSpeed
            guard step >= minSpacing, !(isSlow && step < max(minSpacing, location.horizontalAccuracy)) else {
                updatePause(moving: false, at: location.timestamp)
                return
            }
            distanceMeters += step
        }
        updatePause(moving: true, at: location.timestamp)
        points.append(point)
        unsavedCount += 1
        if unsavedCount >= 20 {
            writeDraft()
        }
    }

    // MARK: Zwischenspeicher

    private static let draftStartKey = "recordingDraftStart"

    private static var draftURL: URL {
        URL.applicationSupportDirectory.appending(path: "recording-draft.bin")
    }

    private func writeDraft() {
        unsavedCount = 0
        let url = Self.draftURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? PointCodec.encode(points).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private static func clearDraft() {
        try? FileManager.default.removeItem(at: draftURL)
        UserDefaults.standard.removeObject(forKey: draftStartKey)
    }

    /// Nach einem Absturz: übrig gebliebene Aufnahme als Weg speichern.
    func recoverDraft(in context: ModelContext) {
        guard !ImportCoordinator.shared.busy else { return }
        guard !isRecording,
              let data = try? Data(contentsOf: Self.draftURL),
              let points = try? PointCodec.decode(data) else { return }
        let start = UserDefaults.standard.object(forKey: Self.draftStartKey) as? Date ?? points.first?.timestamp ?? .now
        if Self.save(points: points, start: start, name: String(localized: "Wiederhergestellte Aufnahme"), waypoints: [], in: context) != nil {
            message = String(localized: "Eine unterbrochene Aufnahme wurde gespeichert.")
        }
        Self.clearDraft()
    }

    private static func save(points: [TrackPoint], start: Date, name: String?, waypoints: [TrackPoint], in context: ModelContext) -> Track? {
        guard points.count >= 2 else { return nil }
        let dayStart = Calendar.current.startOfDay(for: start)
        let descriptor = FetchDescriptor<Day>(predicate: #Predicate { $0.date == dayStart })
        let day = (try? context.fetch(descriptor).first) ?? {
            let day = Day(date: dayStart)
            context.insert(day)
            return day
        }()
        let time = start.formatted(date: .omitted, time: .shortened)
        let title = name ?? String(localized: "Aufnahme \(time)")
        let track = Track(name: title, source: .recording, points: points)
        context.insert(track)
        track.day = day
        for (index, waypoint) in waypoints.enumerated() {
            let time = (waypoint.timestamp ?? .now).formatted(date: .omitted, time: .shortened)
            let visit = Visit(
                name: String(localized: "Wegpunkt \(index + 1) · \(time)"),
                latitude: waypoint.latitude,
                longitude: waypoint.longitude,
                startDate: waypoint.timestamp,
                endDate: waypoint.timestamp,
                placeID: Visit.waypointMarker
            )
            context.insert(visit)
            visit.day = day
        }
        day.recalculateDistance()
        try? context.save()
        return track
    }
}
