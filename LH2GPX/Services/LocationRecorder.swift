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
    var message: String?

    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var unsavedCount = 0

    /// Punkte schlechter als 50 m oder näher als der eingestellte Abstand werden verworfen.
    private static let maxAccuracy: Double = 50
    @ObservationIgnored private var minSpacing: Double = 5

    func start() {
        guard !isRecording else { return }
        isRecording = true
        points = []
        distanceMeters = 0
        startDate = .now
        message = nil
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

        let track = Self.save(points: points, start: startDate ?? .now, name: nil, in: context)
        Self.clearDraft()
        points = []
        distanceMeters = 0
        startDate = nil
        currentSpeed = nil
        if let track {
            // Titel wie „Abendrunde am Kanal“ per Apple Intelligence, danach Spotlight aktualisieren.
            Task {
                await TitleService.titleIfNeeded(track)
                if let day = track.day { await TitleService.titleIfNeeded(day) }
                await SpotlightService.reindexRecent()
            }
        }
        return track
    }

    private func add(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= Self.maxAccuracy else { return }
        currentSpeed = location.speed >= 0 ? location.speed : nil
        let point = TrackPoint(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            timestamp: location.timestamp,
            elevation: location.verticalAccuracy >= 0 ? location.altitude : nil
        )
        if let last = points.last {
            let step = TrackStats.distance(last, point)
            guard step >= minSpacing else { return }
            distanceMeters += step
        }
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
        guard !isRecording,
              let data = try? Data(contentsOf: Self.draftURL),
              let points = try? PointCodec.decode(data) else { return }
        let start = UserDefaults.standard.object(forKey: Self.draftStartKey) as? Date ?? points.first?.timestamp ?? .now
        if Self.save(points: points, start: start, name: String(localized: "Wiederhergestellte Aufnahme"), in: context) != nil {
            message = String(localized: "Eine unterbrochene Aufnahme wurde gespeichert.")
        }
        Self.clearDraft()
    }

    private static func save(points: [TrackPoint], start: Date, name: String?, in context: ModelContext) -> Track? {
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
        day.recalculateDistance()
        try? context.save()
        return track
    }
}
