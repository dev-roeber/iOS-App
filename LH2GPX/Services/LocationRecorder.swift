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
    private(set) var isFinalizing = false
    private(set) var recoveryPending = false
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

    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var serviceSession: CLServiceSession?
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?
    @ObservationIgnored private var unsavedCount = 0
    @ObservationIgnored private var lastDraftWrite = Date.distantPast

    /// Punkte schlechter als 50 m oder näher als der eingestellte Abstand werden verworfen.
    private static let maxAccuracy: Double = 50
    @ObservationIgnored private var minSpacing: Double = 5

    func start() {
        guard !isRecording,!isFinalizing else { return }
        guard !Self.hasDraft, !recoveryPending else {
            message = String(localized: "Bitte zuerst die unterbrochene Aufnahme wiederherstellen.")
            return
        }
        guard !DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy,!ImportCoordinator.shared.benchmarkRunning else {
            message = String(localized:"Während des Imports kann keine neue Aufnahme gestartet werden.")
            return
        }
        unsavedCount = 0
        lastDraftWrite = .distantPast
        currentSpeed = nil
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
        let token = UUID(); generation = token
        updatesTask = Task { [weak self] in
            do {
                for try await update in CLLocationUpdate.liveUpdates(configuration) {
                    guard let self, self.isRecording, self.generation == token, !Task.isCancelled else { return }
                    if update.authorizationDenied || update.authorizationDeniedGlobally {
                        self.suspendWithDraft(String(localized:"Kein Zugriff auf den Standort. Erlaube ihn in den Einstellungen unter Datenschutz → Ortungsdienste."))
                        return
                    }
                    if let location = update.location { self.add(location) }
                }
                if let self, self.generation == token, self.isRecording, !Task.isCancelled {
                    self.suspendWithDraft(String(localized:"Die Standortabfrage wurde beendet."))
                }
            } catch {
                if let self, self.generation == token, self.isRecording, !Task.isCancelled {
                    self.suspendWithDraft(String(localized:"Die Standortabfrage wurde beendet."))
                }
            }
        }
    }

    private func suspendWithDraft(_ reason:String) {
        if !points.isEmpty || !waypoints.isEmpty {
            writeDraft(); recoveryPending = true
        }
        isRecording = false; generation = UUID()
        if points.isEmpty && waypoints.isEmpty {
            do { try Self.clearDraft() } catch { recoveryPending = true }
        }
        updatesTask?.cancel(); updatesTask = nil
        backgroundSession?.invalidate(); backgroundSession = nil
        serviceSession?.invalidate(); serviceSession = nil
        currentSpeed = nil; horizontalAccuracy = nil
        message = reason
    }

    /// Beendet die Aufnahme. Erfolg erst nach bestätigtem Save und Entwurf-Löschung.
    @discardableResult
    func stop(in context: ModelContext) async -> Bool {
        guard isRecording,!isFinalizing else { return false }
        isFinalizing = true
        defer { isFinalizing = false }
        isRecording = false
        generation = UUID()
        updatesTask?.cancel()
        updatesTask = nil
        backgroundSession?.invalidate()
        backgroundSession = nil
        serviceSession?.invalidate()
        serviceSession = nil

        guard !points.isEmpty || !waypoints.isEmpty else {
            do { try Self.clearDraft() } catch { recoveryPending = true }
            message = String(localized: "Keine GPS-Punkte aufgenommen.")
            return false
        }
        let trackID: PersistentIdentifier?
        do {
            try persistDraft()
            trackID = try await Self.save(points:points,start:startDate ?? .now,name:nil,waypoints:waypoints,container:context.container)
            try Self.clearDraft()
            recoveryPending = false
        } catch {
            recoveryPending = true
            message = String(localized: "Aufnahme nicht vollständig bestätigt. Entwurf bleibt zur Wiederherstellung erhalten.")
            return false
        }
        points = []
        waypoints = []
        distanceMeters = 0
        startDate = nil
        currentSpeed = nil
        horizontalAccuracy = nil
        isPaused = false
        pauseStart = nil
        pausedSeconds = 0
        message = String(localized: "Aufnahme gespeichert.")
        Task {
            if let trackID, !DataResetCoordinator.shared.busy,
               let track = try? context.fetch(FetchDescriptor<Track>(predicate:#Predicate { $0.persistentModelID == trackID })).first {
                await TitleService.titleIfNeeded(track)
                if let day = track.day { await TitleService.titleIfNeeded(day) }
            }
            await SpotlightService.reindexRecent()
        }
        return true
    }

    /// Setzt einen Wegpunkt an der aktuellen Position.
    func addWaypoint() {
        guard isRecording else { return }
        let now = Date.now
        // Do not turn a stale recorded coordinate into a new location claim.
        let point = lastLocation.flatMap { location -> TrackPoint? in
            guard abs(now.timeIntervalSince(location.timestamp)) <= 30 else { return nil }
            return TrackPoint(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                              timestamp: location.timestamp,
                              elevation: location.verticalAccuracy >= 0 && location.altitude.isFinite ? location.altitude : nil)
        }
        guard let point else {
            message = String(localized: "Noch keine Position – warte einen Moment.")
            return
        }
        guard !waypoints.contains(point) else { return }
        waypoints.append(point)
        writeDraft()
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
        guard location.timestamp.timeIntervalSinceNow > -60,
              location.timestamp.timeIntervalSinceNow < 10,
              CLLocationCoordinate2DIsValid(location.coordinate) else { return }
        currentSpeed = location.speed.isFinite && location.speed >= 0 ? location.speed : nil
        // An accepted stationary fix is useful for a waypoint, even when it
        // does not satisfy minimum track spacing.
        let point = TrackPoint(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            timestamp: location.timestamp,
            elevation: location.verticalAccuracy >= 0 && location.altitude.isFinite ? location.altitude : nil
        )
        if let last = points.last {
            guard let before = last.timestamp, let after = point.timestamp, after > before else { return }
            let step = TrackStats.distance(last, point)
            let dt = after.timeIntervalSince(before)
            let maxSpeed:Double = switch AppSettings.recordingMode { case .fitness: 100; case .car: 300; case .other: 600; case .airborne: 1200 }
            guard step.isFinite, dt > 300 || step / dt <= maxSpeed / 3.6 else { return }
            if dt > 300 {
                if !isPaused { pausedSeconds += dt }
                lastLocation = location
                points.append(point); unsavedCount += 1
                updatePause(moving:true,at:location.timestamp); writeDraft()
                return
            }
            lastLocation = location
            let isSlow = location.speed >= 0 && location.speed < Self.pauseSpeed
            guard step >= minSpacing, !(isSlow && step < max(minSpacing, location.horizontalAccuracy)) else {
                updatePause(moving: false, at: location.timestamp)
                return
            }
            distanceMeters += step
        }
        updatePause(moving: true, at: location.timestamp)
        lastLocation = location
        points.append(point)
        unsavedCount += 1
        if unsavedCount >= 10 || Date.now.timeIntervalSince(lastDraftWrite) >= 10 {
            writeDraft()
        }
    }

    // MARK: Zwischenspeicher

    private nonisolated static let draftStartKey = "recordingDraftStart"

    private nonisolated static var draftURL: URL {
        URL.applicationSupportDirectory.appending(path: "recording-draft.bin")
    }

    private nonisolated struct Draft: Codable {
        let start: Date
        let points: Data
        let waypoints: Data
    }
    private nonisolated static var envelopeURL: URL { draftURL.deletingLastPathComponent().appending(path: "recording-draft-v2.json") }
    private nonisolated static var journalURL: URL { URL.applicationSupportDirectory.appending(path:"recording-journal-v3",directoryHint:.isDirectory) }
    static var hasDraft: Bool {
        FileManager.default.fileExists(atPath: journalURL.path) || FileManager.default.fileExists(atPath: envelopeURL.path) || FileManager.default.fileExists(atPath: draftURL.path)
    }
    func checkpoint() { if isRecording { writeDraft() } }
    private func persistDraft() throws {
        guard let startDate else { throw CocoaError(.fileWriteUnknown) }
        var directory = Self.journalURL
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:directory.path)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        try RecordingJournal.append(folder:directory,start:startDate,points:points,waypoints:waypoints)
        unsavedCount = 0; lastDraftWrite = .now
    }
    private func writeDraft() {
        do { try persistDraft() }
        catch { message = String(localized: "Zwischenspeicherung fehlgeschlagen. Prüfe den freien Speicher.") }
    }
    private static func clearDraft() throws {
        for url in [draftURL, envelopeURL, journalURL] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        UserDefaults.standard.removeObject(forKey: draftStartKey)
    }
    @concurrent
    private static func loadDraft() async throws -> (Date,[TrackPoint],[TrackPoint]) {
        if FileManager.default.fileExists(atPath:journalURL.path) {
            let snapshot = try RecordingJournal.load(folder:journalURL)
            return (snapshot.start,snapshot.points,snapshot.waypoints)
        }
        if FileManager.default.fileExists(atPath:envelopeURL.path) {
            let draft = try JSONDecoder().decode(Draft.self,from:Data(contentsOf:envelopeURL))
            return (draft.start,try PointCodec.decode(draft.points),try PointCodec.decode(draft.waypoints))
        }
        let points = try PointCodec.decode(Data(contentsOf:draftURL))
        return (UserDefaults.standard.object(forKey:draftStartKey) as? Date ?? points.first?.timestamp ?? .now,points,[])
    }

    func recoverDraft(in context: ModelContext) async {
        guard !DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy,!isRecording,!isFinalizing else { return }
        guard Self.hasDraft || recoveryPending else { return }
        isFinalizing = true; recoveryPending = true
        defer { isFinalizing = false }
        do {
            if !self.points.isEmpty || !self.waypoints.isEmpty { try persistDraft() }
            let (start,points,waypoints) = try await Self.loadDraft()
            try Task.checkCancellation()
            guard !points.isEmpty || !waypoints.isEmpty else {
                try Self.clearDraft(); recoveryPending = false
                message = String(localized: "Keine GPS-Punkte aufgenommen.")
                return
            }
            _ = try await Self.save(points:points,start:start,name:String(localized:"Wiederhergestellte Aufnahme"),waypoints:waypoints,container:context.container)
            try Self.clearDraft()
            recoveryPending = false; self.points = []; self.waypoints = []
            distanceMeters = 0; startDate = nil
            message = String(localized: "Eine unterbrochene Aufnahme wurde gespeichert.")
            Task { await SpotlightService.reindexRecent() }
        } catch {
            recoveryPending = true
            message = String(localized: "Wiederherstellung fehlgeschlagen. Entwurf bleibt erhalten.")
        }
    }
    func deleteDraftForDataReset() throws {
        guard !isRecording,!isFinalizing else { throw CocoaError(.fileWriteUnknown) }
        try Self.clearDraft()
        recoveryPending = false; points = []; waypoints = []; startDate = nil; distanceMeters = 0
    }

    func discardDraft() {
        guard !isRecording,!isFinalizing else { return }
        do { try Self.clearDraft(); recoveryPending = false; points = []; waypoints = []; startDate = nil; distanceMeters = 0 }
        catch { message = String(localized: "Entwurf konnte nicht gelöscht werden.") }
    }

    @concurrent
    private static func save(points:[TrackPoint],start:Date,name:String?,waypoints:[TrackPoint],container:ModelContainer) async throws -> PersistentIdentifier? {
        guard !points.isEmpty || !waypoints.isEmpty,
              waypoints.allSatisfy(\.isValid) else { throw CocoaError(.fileWriteUnknown) }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let calendar = Calendar.current
        var days: [Date:Day] = [:]
        func day(for date:Date) throws -> Day {
            let key = calendar.startOfDay(for:date)
            if let cached = days[key] { return cached }
            let matches = try context.fetch(FetchDescriptor<Day>(predicate:#Predicate { $0.date == key }))
            guard matches.count <= 1 else { throw CocoaError(.fileWriteUnknown) }
            let result = matches.first ?? Day(date:key)
            if matches.isEmpty { context.insert(result) }
            days[key] = result
            return result
        }
        let segments = points.isEmpty ? [] : try RecordingSegments.split(points, fallback:start, calendar:calendar)
        var firstTrack: Track?
        do {
            for segment in segments {
                try Task.checkCancellation()
                let target = try day(for:segment.day)
                let payload = PointCodec.encode(segment.points)
                if let existing = target.tracks?.first(where:{ $0.source == .recording && $0.pointData == payload }) {
                    if firstTrack == nil { firstTrack = existing }
                    continue
                }
                let time = (segment.points.first?.timestamp ?? start).formatted(date:.omitted,time:.shortened)
                let title = name ?? String(localized:"Aufnahme \(time)")
                let track = Track(name:title,source:.recording,points:segment.points)
                context.insert(track); track.day = target
                if firstTrack == nil { firstTrack = track }
            }
            for (index,waypoint) in waypoints.enumerated() {
                try Task.checkCancellation()
                let target = try day(for:waypoint.timestamp ?? start)
                if (target.visits ?? []).contains(where:{
                    $0.placeID == Visit.waypointMarker && $0.latitude == waypoint.latitude &&
                    $0.longitude == waypoint.longitude && $0.startDate == waypoint.timestamp
                }) { continue }
                let time = (waypoint.timestamp ?? start).formatted(date:.omitted,time:.shortened)
                let visit = Visit(name:String(localized:"Wegpunkt \(index + 1) · \(time)"),
                    latitude:waypoint.latitude,longitude:waypoint.longitude,startDate:waypoint.timestamp,
                    endDate:waypoint.timestamp,placeID:Visit.waypointMarker)
                context.insert(visit); visit.day = target
            }
            for day in days.values { day.recalculateDistance(); day.aiSummary = nil }
            try Task.checkCancellation()
            try context.save()
            return firstTrack?.persistentModelID
        } catch { context.rollback(); throw error }

    }
}
