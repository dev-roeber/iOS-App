import SwiftUI
@preconcurrency import CoreLocation
import Foundation
import UIKit
import UserNotifications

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
    /// One short sentence, the same as in the Android app.
    var explanation: String {
        switch self {
        case .eco: return "Alle 30 s. Für ganze Tage."
        case .balanced: return "Alle 10 s. Passt fast immer."
        case .live: return "Alle 5 s, sehr genau. Für Laufen und Rad."
        case .walking: return "Alle 3 s. Zeigt auch kleine Wege."
        case .vehicle: return "Alle 2 s. Für Auto und Bahn."
        case .precision: return "Jede Sekunde. Braucht am meisten Akku."
        case .individual: return "Abstand selbst wählen."
        }
    }
    var icon: String {
        switch self {
        case .eco: return "leaf.fill"
        case .balanced: return "sun.max.fill"
        case .live: return "figure.run"
        case .walking: return "figure.walk"
        case .vehicle: return "car.fill"
        case .precision: return "scope"
        case .individual: return "slider.horizontal.3"
        }
    }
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
    /// Checked in RecordingGate, never handed to Core Location (see there).
    var minimumDistance: Double {
        switch self {
        case .eco: return 25
        case .balanced, .individual: return 10
        case .walking: return 3
        case .vehicle: return 5
        case .live, .precision: return 0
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
    @Published private(set) var meter = SessionMeter()
    @Published private(set) var acceptedThisSession = 0
    @Published private(set) var status = "Bereit" {
        didSet {
            #if DEBUG
            if status != oldValue { NSLog("LH2GPX status: %@", status) }
            #endif
        }
    }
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
    @Published private(set) var preciseLocation = true
    @Published private(set) var notificationsAllowed: Bool?

    /// Lower accuracy while the phone stays in one place.
    @Published var savesBattery = UserDefaults.standard.object(forKey: "tracker.savesBattery") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(savesBattery, forKey: "tracker.savesBattery")
            if tracking { applyLocationPolicy(); watchMotion() }
        }
    }
    @Published var detectsModes = UserDefaults.standard.object(forKey: "tracker.detectsModes") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(detectsModes, forKey: "tracker.detectsModes")
            if tracking { watchMotion() }
        }
    }
    @Published var autoStart = AutoStart.Setting(rawValue: UserDefaults.standard.string(forKey: "tracker.autoStart") ?? "") ?? .off {
        didSet {
            UserDefaults.standard.set(autoStart.rawValue, forKey: "tracker.autoStart")
            if autoStart != .off {
                motion.ask()
                requestAlwaysPermission()
                askForNotifications()
            }
            armAutoStart()
        }
    }
    @Published private(set) var modes = ModeMeter()
    @Published private(set) var resting = false
    /// The phone stays in one place; no distance counts until it moves on.
    @Published private(set) var standing = false
    /// Just stopped by hand; shown once.
    @Published var finished: FinishedRecording?
    @Published var remindsForgotten = UserDefaults.standard.object(forKey: "tracker.remindsForgotten") as? Bool ?? true {
        didSet { UserDefaults.standard.set(remindsForgotten, forKey: "tracker.remindsForgotten") }
    }
    /// Set while the user has paused the recording. The app keeps receiving rough locations, so iOS does not suspend it.
    @Published private(set) var pausedAt: Date?
    /// Finished pauses of this recording.
    @Published private(set) var pausedSeconds = 0.0
    /// When it went on; no line is drawn across.
    @Published private(set) var breaks: [Date] = []
    /// Notices for the shared list: key, title, text, and whether it signals at once.
    var onNotice: ((SyncNotice, Bool) -> Void)?
    let logs: RecordingLogStore

    /// Hands points to the outbox of SyncModel as part of the given recording.
    var savePending: (([GPSPoint], UUID) throws -> Void)?
    /// The next point of the recording does not follow the last one.
    var breakSequence: ((UUID) throws -> Void)?
    /// Takes a recording out of the outbox again; false if the server already has a part.
    var withdraw: ((UUID) throws -> Bool)?
    /// A false alarm of the automatic start was thrown away.
    var onDiscard: ((UUID) -> Void)?
    var onRecordingStateChanged: ((Bool) -> Void)?
    /// Called every ten minutes of a recording that is not sent live.
    var onCheckpoint: (() -> Void)?
    var recordingID: UUID? { session?.id }
    var recordingSince: Date? { session?.startedAt }
    var sessionDistanceMetres: Double { meter.distance }
    /// Unit of the Live Activity; set by the settings of the Webkonto.
    var usesMiles: (() -> Bool)?

    private let location = CLLocationManager()
    private let motion = MotionWatcher()
    private var rest = RestDetector()
    private var forgotten = ForgottenCheck()
    private var log: RecordingLog?
    /// Why no point was kept since the last one.
    private var blocker: RecordingLog.Cause?
    private var absence: RecordingLog.Cause?
    private var checkingDeparture = false
    private var backgroundActivity: CLBackgroundActivitySession?
    private var queue: PointQueue?
    private var session: RecordingSession?
    private var sessionURL: URL?
    private var liveJournal: PointJournal?
    /// Points of the recording that are not in the outbox yet, on disk and in memory.
    private var recordJournal: PointJournal?
    private var recorded: [GPSPoint] = []
    private var journalBroken = false
    private var authorizationKnown = false
    private var heartbeat: Task<Void, Never>?
    private var finishTask: Task<Void, Never>?
    private var lastCallback = Date()
    private var lastSaved = Date.distantPast
    private var lastActivityUpdate = Date.distantPast
    private var announced = 0
    private var startRequested = false
    private var startsAutomatically = false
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
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        logs = RecordingLogStore(folder: support.appendingPathComponent("RecordingLogs", isDirectory: true))
        super.init()
        location.delegate = self
        location.activityType = .other
        location.pausesLocationUpdatesAutomatically = false
        authStatus = location.authorizationStatus
        applyLocationPolicy()

        RecordingCommand.start = { [weak self] in
            guard let self else { return "LH2GPX ist noch nicht bereit." }
            if self.tracking { return "Die Aufnahme läuft bereits." }
            // Same as the button without a paired account: live sending stays a decision made in the app.
            self.start()
            return self.tracking ? "Aufnahme gestartet." : "Bitte die Standortfreigabe in der App prüfen."
        }
        RecordingCommand.stop = { [weak self] in
            guard let self, self.tracking else {
                LiveActivityBridge.endAll()
                return "Es läuft keine Aufnahme."
            }
            self.stop()
            return "Aufnahme beendet."
        }
        RecordingCommand.pause = { [weak self] in
            guard let self, self.tracking else {
                LiveActivityBridge.endAll()
                return "Es läuft keine Aufnahme."
            }
            if self.pausedAt == nil { self.pause(); return "Aufnahme pausiert." }
            self.resume()
            return "Aufnahme läuft weiter."
        }
        FollowModel.shared.announce = { [weak self] title, detail in self?.updateLiveActivity(alert: (title, detail)) }
        preciseLocation = location.accuracyAuthorization == .fullAccuracy
        openStorage()
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.tracking else { return }
                self.log?.closing = Date()
                self.saveSession()
            }
        }
        center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.note(ProcessInfo.processInfo.isLowPowerModeEnabled ? .lowPowerOn : .lowPowerOff) }
        }
    }

    // MARK: - Log of the recording

    private func note(_ kind: RecordingLog.Kind, _ text: String? = nil) {
        guard log != nil else { return }
        log?.add(kind, at: Date(), note: text)
    }

    private func saveLog() {
        guard var current = log else { return }
        current.points = acceptedThisSession
        current.metres = meter.distance
        current.modes = Dictionary(uniqueKeysWithValues: modes.sums.map { ($0.mode.rawValue, $0.sum) })
        let paused = pausedSeconds + (pausedAt.map { max(0, (current.endedAt ?? Date()).timeIntervalSince($0)) } ?? 0)
        current.pausedSeconds = paused > 0 ? paused : nil
        log = current
        try? logs.save(current)
    }

    private func closeLog(_ kind: RecordingLog.Kind, at time: Date = Date()) {
        note(kind)
        log?.endedAt = time
        saveLog()
        log = nil
        logs.trim()
    }

    /// When the iPhone was switched on.
    private static var booted: Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }

    /// The log of a recording that was cut off, with the reason.
    private func reopenLog(_ old: RecordingSession) -> RecordingLog.Cause {
        var current = logs.load(old.id) ?? RecordingLog(id: old.id, startedAt: old.startedAt, profile: old.profile)
        let cause: RecordingLog.Cause
        if ![.authorizedAlways, .authorizedWhenInUse].contains(location.authorizationStatus) { cause = .permission }
        else { cause = current.absence(since: old.lastActive, booted: Self.booted) }
        current.closing = nil
        current.add(.resumed, at: Date(), note: cause.title)
        log = current
        return cause
    }

    private func reportInterruption(_ id: UUID, from: Date, cause: RecordingLog.Cause, ended: Bool) {
        let minutes = Int(Date().timeIntervalSince(from) / 60)
        guard minutes >= 20 || ended else { return }
        onNotice?(SyncNotice(key: "recording:\(id.uuidString.lowercased())",
                             title: ended ? "Aufnahme beendet" : "Aufnahme unterbrochen",
                             body: (ended ? "Die unterbrochene Aufnahme wurde gesichert. " : "Lücke von \(minutes) Minuten. ") + cause.title + ".",
                             link: "track=\(id.uuidString.lowercased())", due: Date()), ended)
    }

    // MARK: - Storage and recovery

    /// Fails before the first unlock after a restart of the phone; `recover` then tries again.
    private func openStorage() {
        guard !storageReady else { return }
        do {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true)
            let live = PointJournal(url: support.appendingPathComponent("LivePendingV2.ndjson"))
            let record = PointJournal(url: support.appendingPathComponent("RecordingV1.ndjson"))
            var pendingLive = try live.load()
            recorded = try record.load()
            let old = support.appendingPathComponent("LivePendingV1.json")
            if FileManager.default.fileExists(atPath: old.path) {
                let data = try Data(contentsOf: old)
                if let points = try? JSONDecoder().decode([GPSPoint].self, from: data) {
                    let known = Set(pendingLive.map(\.id))
                    pendingLive = points.filter { !known.contains($0.id) } + pendingLive
                    try live.replace(with: pendingLive)
                    try FileManager.default.removeItem(at: old)
                } else {
                    try? FileManager.default.moveItem(at: old, to: old.appendingPathExtension("defekt"))
                }
            }
            let file = support.appendingPathComponent("RecordingSession.json")
            if FileManager.default.fileExists(atPath: file.path) {
                session = try? JSONDecoder().decode(RecordingSession.self, from: Data(contentsOf: file))
            }
            sessionURL = file
            livePoints = pendingLive
            liveJournal = live
            recordJournal = record
            storageReady = true
            status = "Bereit"
        } catch {
            status = "Speicher noch gesperrt. iPhone einmal entsperren."
            return
        }
        // The optional third-party queue must never keep the recorder from working.
        queue = try? PointQueue()
        pending = (try? queue?.count()) ?? 0
    }

    /// Continues a recording that was cut off by iOS, or saves what is left of an old one.
    /// Runs at every launch, also when iOS starts the app in the background for a new location.
    func recover() {
        openStorage()
        guard storageReady, savePending != nil, !tracking, !requestingPermission else { return }
        guard let old = session else {
            guard finishTask == nil, !(livePoints.isEmpty && recorded.isEmpty) else { return }
            let id = UUID()
            if flushRecorded(to: id), transferPending(to: id) { onRecordingStateChanged?(false) }
            return
        }
        // Core Location may not know the permission yet right after launch; the delegate call follows.
        guard location.authorizationStatus != .notDetermined || authorizationKnown else { return }
        let allowed = location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorizedWhenInUse
        guard allowed, old.canResume(at: Date()) else {
            guard flushRecorded(to: old.id), transferPending(to: old.id) else { return }
            let cause = reopenLog(old)
            acceptedThisSession = old.accepted
            meter = old.meter
            modes = old.modes ?? ModeMeter()
            pausedAt = old.pausedAt
            pausedSeconds = old.pausedSeconds ?? 0
            closeLog(.closed, at: old.lastActive)
            reportInterruption(old.id, from: old.lastActive, cause: cause, ended: true)
            acceptedThisSession = 0
            meter = SessionMeter()
            modes = ModeMeter()
            pausedAt = nil
            pausedSeconds = 0
            closeSession()
            LiveActivityBridge.endAll()
            status = "Unterbrochene Aufnahme wurde gesichert."
            onRecordingStateChanged?(false)
            return
        }
        if let saved = TrackingProfile(rawValue: old.profile), saved != profile { profile = saved }
        recordingInterval = old.interval
        acceptedThisSession = old.accepted
        meter = old.meter
        modes = old.modes ?? ModeMeter()
        rest = RestDetector()
        pausedAt = old.pausedAt
        pausedSeconds = old.pausedSeconds ?? 0
        breaks = old.breaks ?? []
        sessionStart = old.startedAt
        sessionEnd = nil
        sessionPoints = (livePoints + recorded).sorted { $0.recordedAt < $1.recordedAt }
        lastPoint = sessionPoints.last
        let cause = reopenLog(old)
        if pausedAt == nil {
            absence = cause
            reportInterruption(old.id, from: old.lastActive, cause: cause, ended: false)
        }
        activate()
        status = pausedAt == nil ? "Aufnahme fortgesetzt" : "Pausiert"
        if let since = old.liveSince { startLive(since: since) }
    }

    private func saveSession() {
        guard var current = session, let sessionURL else { return }
        current.lastActive = Date()
        current.profile = profile.rawValue
        current.interval = recordingInterval
        current.liveSince = liveSince
        current.accepted = acceptedThisSession
        current.meter = meter
        current.modes = modes
        current.pausedAt = pausedAt
        current.pausedSeconds = pausedSeconds
        current.breaks = breaks
        session = current
        saveLog()
        lastSaved = Date()
        try? JSONEncoder().encode(current)
            .write(to: sessionURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func closeSession() {
        session = nil
        if let sessionURL { try? FileManager.default.removeItem(at: sessionURL) }
    }

    /// Moves the recorded points into the outbox. They stay in the journal until that worked.
    @discardableResult
    func flushRecorded(to recording: UUID? = nil) -> Bool {
        guard !recorded.isEmpty else { return true }
        // May still turn out to be a false alarm, see `stop`.
        if recording == nil, isShortAutomatic, recorded.count < 2000 { return true }
        guard let id = recording ?? session?.id, let savePending else { return false }
        do {
            try savePending(recorded, id)
            recorded.removeAll()
            try? recordJournal?.replace(with: [])
            journalBroken = false
            return true
        } catch {
            status = "Speicher voll? Die Punkte bleiben vorerst im Puffer."
            return false
        }
    }

    private var isShortAutomatic: Bool { session?.automatic == true && meter.distance < AutoStart.shortest }

    @discardableResult
    private func transferPending(to recording: UUID) -> Bool {
        guard !livePoints.isEmpty else { return true }
        do {
            guard let savePending else { throw CocoaError(.fileWriteUnknown) }
            try savePending(livePoints, recording)
            livePoints.removeAll()
            try? liveJournal?.replace(with: [])
            return true
        } catch {
            liveStatus = "GPS-Punkte ausstehend. Speicherplatz auf dem iPhone prüfen."
            status = liveStatus
            return false
        }
    }

    private func keep(_ point: GPSPoint) {
        recorded.append(point)
        do {
            // After a failed write (storage full) the next success has to write everything.
            if journalBroken { try recordJournal?.replace(with: recorded) } else { try recordJournal?.append(point) }
            journalBroken = false
        } catch {
            journalBroken = true
            note(.storage)
            status = "iPhone-Speicher voll. Aufnahme läuft im Arbeitsspeicher weiter."
        }
        // One full upload part. More often would rewrite the whole sync state again and again.
        if recorded.count >= 2000, recorded.count % 500 == 0 { flushRecorded() }
    }

    private func keepLive(_ point: GPSPoint) {
        // Offline for hours: the outbox stores large amounts better than the live buffer.
        if livePoints.count >= 5000, let id = session?.id { transferPending(to: id) }
        livePoints.append(point)
        do { try liveJournal?.append(point) }
        catch { status = "iPhone-Speicher voll. Live-Punkte liegen nur im Arbeitsspeicher." }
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
        location.distanceFilter = kCLDistanceFilterNone
        // Not below 100 metres: iOS may then suspend the app in the background.
        let relaxed = tracking && (pausedAt != nil || rest.resting && savesBattery && profile != .precision)
        location.desiredAccuracy = relaxed ? kCLLocationAccuracyHundredMeters : profile.desiredAccuracy
        resting = tracking && pausedAt == nil && rest.resting
    }

    private func watchMotion() {
        // Without the detection of transport nobody is asked for the permission.
        guard tracking, pausedAt == nil, detectsModes || (savesBattery && MotionWatcher.asked) else { motion.stop(); return }
        motion.start { [weak self] sample in
            guard let self, self.tracking, self.pausedAt == nil else { return }
            if self.detectsModes { self.modes.note(sample) }
            self.rest.active = sample.confident && sample.mode != nil
            self.rest.lying = sample.confident && sample.still && sample.mode == nil
            if self.rest.active, self.rest.resting {
                self.rest.wake(at: Date())
                self.restChanged()
            }
        }
    }

    private func restChanged() {
        note(rest.resting ? .resting : .moving)
        if !rest.resting { NoticeSignals.withdrawStopQuestion() }
        applyLocationPolicy()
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

    /// Ends live sending; points that were not confirmed continue as part of the recording.
    func stopLive(_ message: String = "Live-Senden ist aus.") {
        liveSince = nil
        liveTask?.cancel()
        liveTask = nil
        liveStatus = message
        if let id = session?.id { transferPending(to: id) }
        saveSession()
    }

    private func liveSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.waitsForConnectivity = true
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    private enum Delivery { case sent, wait(UInt64, String), refused(String) }

    /// Sends one batch and removes exactly its points. Repeating a batch is harmless: the
    /// server drops points it already has.
    private func deliver(_ batch: LiveBatch, ids: Set<UUID>, key: Data, over session: URLSession) async -> Delivery {
        var bgID: UIBackgroundTaskIdentifier = .invalid
        bgID = UIApplication.shared.beginBackgroundTask(withName: "lh2gpx.live.upload") {
            if bgID != .invalid { UIApplication.shared.endBackgroundTask(bgID); bgID = .invalid }
        }
        defer { if bgID != .invalid { UIApplication.shared.endBackgroundTask(bgID); bgID = .invalid } }
        do {
            let (data, response) = try await session.data(for: batch.request(key: key))
            let http = response as? HTTPURLResponse
            switch http?.statusCode ?? 0 {
            case 200:
                let receipt = try JSONDecoder().decode(LiveBatch.Receipt.self, from: data)
                let before = livePoints.count
                livePoints.removeAll { ids.contains($0.id) }
                if livePoints.count != before { try? liveJournal?.replace(with: livePoints) }
                accepted(receipt, count: batch.points.count)
                return .sent
            case 401, 403: return .refused("Auf der Website unter „Meine Daten → Geräte“ Empfang erlauben.")
            case 413: return .refused("Webkonto-Speicher voll. Live-Senden gestoppt.")
            case 422: return .refused("Server hat das Paket abgelehnt (HTTP 422).")
            case 429:
                let after = http?.value(forHTTPHeaderField: "Retry-After").flatMap(UInt64.init) ?? 30
                return .wait(min(120, max(5, after)), "Server-Limit")
            default: return .wait(0, "Server nicht bereit")
            }
        } catch { return .wait(0, "Offline") }
    }

    private func nextBatch(since: Date) -> (LiveBatch, Set<UUID>)? {
        let chunk = Array(livePoints.prefix(128))
        guard let earliest = chunk.map(\.recordedAt).min(),
              let batch = LiveBatch(points: chunk, consentSince: min(since, earliest), batteryPercent: currentBatteryPercent())
        else { return nil }
        return (batch, Set(chunk.map(\.id)))
    }

    func startLive(since consent: Date? = nil) {
        guard tracking, liveSince == nil, !measuring, !singleSending else { return }
        guard let key = DeviceKey.read() else {
            liveStatus = "Verbinde dein iPhone zuerst mit der Website."
            return
        }
        if consent == nil {
            // Earlier points were recorded without consent to live sending and go through the outbox.
            guard flushRecorded() else { return }
            if let id = session?.id, !transferPending(to: id) { return }
        }
        let since = consent ?? Date()
        liveSince = since
        saveSession()
        liveStatus = "Live aktiv (\(profile.title)) · warte auf GPS …"

        liveTask = Task { [weak self] in
            guard let session = self?.liveSession() else { return }
            defer { session.invalidateAndCancel() }
            var next: (LiveBatch, Set<UUID>)?
            var backoff: UInt64 = 0
            while !Task.isCancelled {
                guard let self, self.liveSince == since else { return }
                var delay = self.profile.liveUploadSeconds
                if next == nil { next = self.nextBatch(since: since) }
                if let outgoing = next {
                    // Keychain is AfterFirstUnlockThisDeviceOnly, so read() stays available with locked screen.
                    if DeviceKey.absent {
                        self.stopLive("Geräteschlüssel entfernt. Live-Senden beendet.")
                        return
                    }
                    let result = await self.deliver(outgoing.0, ids: outgoing.1, key: key, over: session)
                    guard !Task.isCancelled, self.liveSince == since else { return }
                    switch result {
                    case .sent:
                        next = nil
                        backoff = 0
                        if self.livePoints.isEmpty {
                            self.liveStatus = "Live bestätigt (\(Date().formatted(date: .omitted, time: .shortened)))"
                        } else {
                            // Work off a backlog without waiting for the regular interval.
                            self.liveStatus = "Bestätigt · \(self.livePoints.count) warten"
                            delay = 2
                        }
                    case .refused(let reason):
                        self.stopLive(reason)
                        return
                    case .wait(let seconds, let reason):
                        backoff = seconds > 0 ? seconds : min(60, max(5, backoff * 2))
                        delay = backoff
                        self.liveStatus = "\(reason) · \(self.livePoints.count) zwischengespeichert · Versuch in \(delay) s"
                    }
                }
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            }
        }
    }

    /// Sends the last live points after stopping. Otherwise they would end up as a separate
    /// tiny track in the Webkonto. Without a connection they go to the outbox.
    private func finishLive(recording: UUID) {
        guard !livePoints.isEmpty else { return }
        guard let key = DeviceKey.read() else { transferPending(to: recording); return }
        liveStatus = "Letzte Punkte werden gesendet …"
        finishTask = Task { [weak self] in
            guard let session = self?.liveSession() else { return }
            defer { session.invalidateAndCancel() }
            let deadline = Date().addingTimeInterval(20)
            while let self, !Task.isCancelled, Date() < deadline, let next = self.nextBatch(since: Date()) {
                guard case .sent = await self.deliver(next.0, ids: next.1, key: key, over: session) else { break }
            }
            guard let self, !Task.isCancelled else { return }
            self.finishTask = nil
            self.liveStatus = self.livePoints.isEmpty ? "Alle Live-Punkte bestätigt." : "Restliche Punkte folgen beim Abgleich."
            self.transferPending(to: recording)
            self.onRecordingStateChanged?(false)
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

    private func activityState() -> RecordingAttributes.ContentState {
        RecordingAttributes.ContentState(
            distance: meter.distance, points: acceptedThisSession, ascent: meter.climb.ascent,
            speed: pausedAt == nil ? currentSpeed : nil, altitude: lastPoint?.altitude,
            live: liveSince != nil, waiting: livePoints.count, profile: profile.title,
            miles: usesMiles?() ?? false, searching: status.hasPrefix("Warte auf GPS"),
            route: RouteShape.make(sessionPoints.map { ($0.latitude, $0.longitude) }),
            pausedAt: pausedAt, pausedSeconds: pausedSeconds, lastSplit: meter.lastSplit(miles: usesMiles?() ?? false),
            compact: UserDefaults.standard.string(forKey: IslandValue.key),
            ahead: FollowModel.shared.guide?.remaining, beside: FollowModel.shared.guide?.beside
        )
    }

    /// The last point was kept while still moving, so its speed says nothing about standing.
    var currentSpeed: Double? { standing ? 0 : lastPoint?.speed }

    /// Time of the recording without pauses.
    func elapsed(at now: Date) -> TimeInterval {
        guard let sessionStart else { return 0 }
        let end = tracking ? (pausedAt ?? now) : (sessionEnd ?? now)
        return max(0, end.timeIntervalSince(sessionStart) - pausedSeconds)
    }

    /// The running recording for the map, thinned out to what one can see.
    func routeSections(maximum: Int = 1500) -> [[GPSPoint]] {
        var result: [[GPSPoint]] = []
        let stride = max(1, sessionPoints.count / maximum)
        var open = breaks[...]
        for (index, point) in sessionPoints.enumerated() {
            var cut = result.isEmpty
            while let next = open.first, next <= point.recordedAt { cut = true; open = open.dropFirst() }
            if cut { result.append([point]); continue }
            guard index % stride == 0 || index == sessionPoints.count - 1 else { continue }
            result[result.count - 1].append(point)
        }
        return result.filter { $0.count >= 2 }
    }

    // MARK: - Pause

    /// Until `resume` no point is kept; time and way do not count.
    func pause() {
        guard tracking, pausedAt == nil else { return }
        pausedAt = Date()
        note(.paused)
        rest = RestDetector()
        motion.stop()
        applyLocationPolicy()
        status = "Pausiert"
        saveSession()
        updateLiveActivity(now: true)
    }

    func resume() {
        guard tracking, let since = pausedAt else { return }
        endPause(since)
        note(.continued)
        // Points from before go first, so that the break comes after them.
        if let id = session?.id {
            flushRecorded()
            do { try breakSequence?(id) } catch { note(.storage) }
        }
        breaks.append(Date())
        meter.interrupt()
        lastPoint = nil
        absence = nil
        blocker = nil
        lastCallback = Date()
        applyLocationPolicy()
        location.stopUpdatingLocation()
        location.startUpdatingLocation()
        watchMotion()
        status = liveSince != nil ? "Aufnahme & Live aktiv" : "Aufnahme läuft"
        saveSession()
        updateLiveActivity(now: true)
    }

    private func endPause(_ since: Date) {
        pausedSeconds += max(0, Date().timeIntervalSince(since))
        pausedAt = nil
    }

    /// Also called when the app comes to the front, because only then a missing activity can start.
    func updateLiveActivity(now: Bool = false, alert: (title: String, detail: String)? = nil) {
        guard tracking, let session, now || alert != nil || Date().timeIntervalSince(lastActivityUpdate) >= 5 else { return }
        lastActivityUpdate = Date()
        let miles = usesMiles?() ?? false
        let unit = Int(meter.distance / (miles ? 1609.344 : 1000))
        // Off unless chosen: the island opens by itself for a moment.
        let announces = unit == announced + 1 && !now && UserDefaults.standard.bool(forKey: "island.kilometres")
        announced = unit
        LiveActivityBridge.show(recording: session.id, startedAt: session.startedAt, state: activityState(),
                                alert: alert?.title ?? (announces ? "\(miles ? "Meile" : "Kilometer") \(unit)" : nil), detail: alert?.detail)
    }

    func start(withLive: Bool = false) {
        guard storageReady, !measuring, !singleSending, !tracking, !requestingPermission else { return }
        finishTask?.cancel()
        finishTask = nil
        // Leftovers of an earlier recording must not become part of the new one.
        let leftover = UUID()
        guard flushRecorded(to: leftover), transferPending(to: leftover) else { return }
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
        meter = SessionMeter()
        modes = ModeMeter()
        rest = RestDetector()
        forgotten = ForgottenCheck()
        standing = false
        finished = nil
        pausedAt = nil
        pausedSeconds = 0
        breaks = []
        blocker = nil
        absence = nil
        sessionStart = Date()
        sessionEnd = nil
        lastPoint = nil
        let automatic = startsAutomatically
        startsAutomatically = false
        var fresh = RecordingSession(id: UUID(), startedAt: Date(), lastActive: Date(),
                                     profile: profile.rawValue, interval: recordingInterval)
        fresh.automatic = automatic
        session = fresh
        log = RecordingLog(id: fresh.id, startedAt: fresh.startedAt, profile: profile.title)
        note(automatic ? .autoStarted : .started)
        if ProcessInfo.processInfo.isLowPowerModeEnabled { note(.lowPowerOn) }
        if location.accuracyAuthorization == .reducedAccuracy { note(.imprecise) }
        activate()
        saveSession()
        status = "Aufnahme läuft (\(profile.title))"
        if location.accuracyAuthorization == .reducedAccuracy {
            location.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "Recording")
        }
        if location.authorizationStatus == .authorizedWhenInUse { location.requestAlwaysAuthorization() }
        askForNotifications()
        if liveRequestedOnStart {
            liveRequestedOnStart = false
            if DeviceKey.present { startLive() }
        }
    }

    private func activate() {
        location.allowsBackgroundLocationUpdates = true
        location.showsBackgroundLocationIndicator = true
        backgroundActivity = CLBackgroundActivitySession()
        tracking = true
        lastCallback = Date()
        applyLocationPolicy()
        location.startUpdatingLocation()
        watchMotion()
        watchForRelaunch()
        startHeartbeat()
        onRecordingStateChanged?(true)
        updateLiveActivity(now: true)
    }

    /// With "Always" iOS restarts a terminated app after a move of about 500 metres; `recover` continues.
    private func watchForRelaunch() {
        guard location.authorizationStatus == .authorizedAlways,
              CLLocationManager.significantLocationChangeMonitoringAvailable() else { return }
        location.startMonitoringSignificantLocationChanges()
    }

    private func startHeartbeat() {
        heartbeat?.cancel()
        scheduleInterruptionNotice()
        heartbeat = Task { [weak self] in
            var minutes = 0
            while true {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled, let self, self.tracking else { return }
                minutes += 1
                self.saveSession()
                self.scheduleInterruptionNotice()
                if let since = self.pausedAt, Date().timeIntervalSince(since) >= RecordingSession.maximumGap {
                    self.stop()
                    self.status = "Nach 12 Stunden Pause beendet"
                    return
                }
                if self.session?.automatic == true, self.pausedAt == nil, self.rest.restSeconds(at: Date()) >= AutoStart.endAfter {
                    self.stop(automatic: true)
                    return
                }
                if self.remindsForgotten, self.session?.automatic != true, self.pausedAt == nil,
                   self.forgotten.due(since: self.rest.placeSince, now: Date()) { NoticeSignals.askToStop() }
                let silence = Date().timeIntervalSince(self.lastCallback)
                if silence > 100, self.rest.resting, self.location.desiredAccuracy == kCLLocationAccuracyHundredMeters {
                    // Without GPS there may be nothing new to report. A restart always delivers the current place.
                    self.location.stopUpdatingLocation()
                    self.location.startUpdatingLocation()
                }
                if silence > 180 {
                    // Core Location went silent: request the updates anew.
                    self.lastCallback = Date()
                    if self.pausedAt == nil { self.note(.requested) }
                    self.location.stopUpdatingLocation()
                    self.applyLocationPolicy()
                    self.location.startUpdatingLocation()
                    if self.pausedAt == nil { self.status = "Warte auf GPS-Signal …" }
                    self.updateLiveActivity(now: true)
                }
                if minutes % 10 == 0, self.liveSince == nil { self.onCheckpoint?() }
            }
        }
    }

    // MARK: - Notice when a recording was cut off

    private static let noticeID = "recording.interrupted"

    private func askForNotifications() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-noQuestions") { return }
        #endif
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await refreshNotificationStatus()
            if tracking { scheduleInterruptionNotice() }
        }
    }

    func refreshNotificationStatus() async {
        let current = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsAllowed = current == .notDetermined ? nil : current != .denied
    }

    /// Pushed back every minute. It only appears if the app no longer runs.
    private func scheduleInterruptionNotice() {
        let content = UNMutableNotificationContent()
        content.title = "Aufnahme unterbrochen"
        content.body = "Seit 20 Minuten kommen keine Standorte mehr an. Öffne LH2GPX, um die Aufnahme fortzusetzen."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: Self.noticeID, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 20 * 60, repeats: false)))
    }

    private func cancelInterruptionNotice() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.noticeID])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.noticeID])
    }

    func stop(automatic: Bool = false) {
        if measuring { endMeasurement("Messung beendet.") }
        startRequested = false
        requestingPermission = false
        liveRequestedOnStart = false
        guard tracking else { return }
        let hadLive = liveSince != nil
        let id = session?.id ?? UUID()
        let discards = automatic && !hadLive && isShortAutomatic && livePoints.isEmpty && ((try? withdraw?(id)) ?? false)
        if let pausedAt { endPause(pausedAt) }
        if discards { LiveActivityBridge.endAll() } else { LiveActivityBridge.finish(activityState()) }
        heartbeat?.cancel()
        heartbeat = nil
        cancelInterruptionNotice()
        NoticeSignals.withdrawStopQuestion()
        location.stopUpdatingLocation()
        location.stopMonitoringSignificantLocationChanges()
        motion.stop()
        location.allowsBackgroundLocationUpdates = false
        backgroundActivity?.invalidate()
        backgroundActivity = nil
        liveTask?.cancel()
        liveTask = nil
        liveSince = nil
        liveStatus = "Live-Senden ist aus."
        closeLog(discards ? .discarded : automatic ? .autoStopped : .stopped)
        tracking = false
        resting = false
        standing = false
        sessionEnd = Date()
        if !automatic, !sessionPoints.isEmpty {
            finished = FinishedRecording(id: id, start: sessionStart ?? Date(), end: Date(), metres: meter.distance, movingSeconds: meter.movingSeconds,
                                         ascent: meter.climb.ascent, live: hadLive, points: sessionPoints)
        }
        status = discards ? "Automatischer Start verworfen, weniger als 300 m"
            : automatic ? "Automatisch beendet nach 20 Minuten Stand" : "Aufnahme beendet"
        if !automatic { UserDefaults.standard.set(Date(), forKey: "tracker.stopped") }
        if discards {
            recorded.removeAll()
            try? recordJournal?.replace(with: [])
            sessionPoints = []
            meter = SessionMeter()
            acceptedThisSession = 0
            onDiscard?(id)
        }
        // Whatever cannot be handed over stays in the journals and is saved at the next launch.
        flushRecorded(to: id)
        if hadLive { finishLive(recording: id) } else { transferPending(to: id) }
        closeSession()
        armAutoStart()
        onRecordingStateChanged?(false)
    }

    // MARK: - Automatic start

    private static let homeRegion = "lh2gpx.autostart"

    /// iOS wakes the app when the phone leaves the current place or moves by about 500 metres. GPS stays off.
    private func armAutoStart(at place: CLLocation? = nil) {
        guard !tracking else { return }
        for region in location.monitoredRegions where region.identifier == Self.homeRegion { location.stopMonitoring(for: region) }
        guard autoStart != .off, location.authorizationStatus == .authorizedAlways else {
            location.stopMonitoringSignificantLocationChanges()
            return
        }
        if CLLocationManager.significantLocationChangeMonitoringAvailable() { location.startMonitoringSignificantLocationChanges() }
        let center = place?.coordinate ?? lastPoint.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            ?? location.location?.coordinate
        guard let center, CLLocationCoordinate2DIsValid(center),
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let region = CLCircularRegion(center: center, radius: 120, identifier: Self.homeRegion)
        region.notifyOnEntry = false
        location.startMonitoring(for: region)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in self.checkDeparture(self.location.location) }
    }

    private func checkDeparture(_ place: CLLocation?) {
        guard autoStart != .off, !tracking, !measuring, !requestingPermission, !checkingDeparture, storageReady, session == nil else { return }
        checkingDeparture = true
        var task: UIBackgroundTaskIdentifier = .invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "lh2gpx.autostart") {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        Task {
            defer {
                checkingDeparture = false
                if task != .invalid { UIApplication.shared.endBackgroundTask(task) }
            }
            let now = Date()
            let samples = await motion.history(from: now.addingTimeInterval(-AutoStart.window), to: now)
            let fresh = place.flatMap { now.timeIntervalSince($0.timestamp) < 60 && $0.speed >= 0 ? $0.speed : nil }
            let defaults = UserDefaults.standard
            guard !tracking, autoStart != .off,
                  let mode = AutoStart.departure(samples, speed: fresh, now: now),
                  AutoStart.allowed(now: now, stopped: defaults.object(forKey: "tracker.stopped") as? Date,
                                    asked: defaults.object(forKey: "tracker.asked") as? Date) else {
                armAutoStart(at: place)
                return
            }
            if autoStart == .ask {
                defaults.set(now, forKey: "tracker.asked")
                NoticeSignals.askToRecord(mode)
                armAutoStart(at: place)
                return
            }
            startsAutomatically = true
            start()
            guard tracking, let session else { startsAutomatically = false; return }
            // The notice is synced, motion data is not: leave the means of transport out.
            onNotice?(SyncNotice(key: "autostart:\(session.id.uuidString.lowercased())", title: "Aufnahme automatisch gestartet",
                                 body: "Sie endet nach 20 Minuten an einem Ort.",
                                 link: "track=\(session.id.uuidString.lowercased())", due: now), true)
        }
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let precise = manager.accuracyAuthorization == .fullAccuracy
        Task { @MainActor in
            if self.preciseLocation != precise { self.note(precise ? .precise : .imprecise) }
            self.preciseLocation = precise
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
        authorizationKnown = true
        #if DEBUG
        NSLog("LH2GPX authorization %d, precise %d, start requested %d", newStatus.rawValue, preciseLocation ? 1 : 0, startRequested ? 1 : 0)
        #endif
        recover()
        switch newStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            if measuring { beginFreshUpdates() } else if startRequested { begin() }
            if tracking { watchForRelaunch() } else { armAutoStart() }
        case .denied, .restricted:
            if measuring { endMeasurement("Standortzugriff verweigert.") }
            note(.permission)
            stop()
            armAutoStart()
            status = "Standortzugriff nicht erlaubt."
        case .notDetermined:
            if tracking { status = "Standortfreigabe abgelaufen. App öffnen und erneut erlauben." }
        @unknown default:
            stop()
            status = "Unbekannter Berechtigungsstatus."
        }
    }

    private func handleLocations(_ locations: [CLLocation]) {
        lastCallback = Date()
        if measuring { capture(locations) }
        guard tracking else {
            if !measuring, let last = locations.last { checkDeparture(last) }
            return
        }
        guard pausedAt == nil else {
            if Date().timeIntervalSince(lastSaved) >= 30 { saveSession() }
            return
        }
        for item in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            // Measured during the pause, delivered after it.
            if let resumed = breaks.last, item.timestamp < resumed { continue }
            FollowModel.shared.add(item)
            let fix = GPSPoint(id: UUID(), recordedAt: item.timestamp,
                latitude: item.coordinate.latitude, longitude: item.coordinate.longitude,
                horizontalAccuracy: item.horizontalAccuracy,
                altitude: item.verticalAccuracy >= 0 && item.altitude.isFinite ? item.altitude : nil,
                speed: item.speed >= 0 && item.speed.isFinite ? item.speed : nil)
            if !preciseLocation { blocker = .imprecise } else if !fix.isValid { blocker = .noSignal; note(.signalLost) }
            // At launch iOS first repeats an old position.
            if abs(item.timestamp.timeIntervalSinceNow) < 60 {
                let before = rest.resting
                rest.add(fix, speedError: item.speedAccuracy)
                if rest.resting != before { restChanged() }
                if rest.still != standing { standing = rest.still; updateLiveActivity(now: true) }
            }
            // The place left after a stop, with the time of leaving, so that standing does not count as movement.
            if let leaving = rest.leaving, leaving.recordedAt > (lastPoint?.recordedAt ?? .distantPast) {
                record(rest.kept(leaving, after: lastPoint), minimumDistance: 0, late: true)
            }
            record(rest.settled(fix, after: lastPoint), minimumDistance: rest.step(for: fix, minimum: profile.minimumDistance))
        }
        if Date().timeIntervalSince(lastSaved) >= 30 { saveSession() }
    }

    private func record(_ point: GPSPoint, minimumDistance: Double, late: Bool = false) {
        guard RecordingGate.keeps(point, after: lastPoint, now: late ? point.recordedAt : Date(), interval: TimeInterval(recordingInterval),
                                  minimumDistance: minimumDistance) else { return }
        if let lastPoint {
            log?.gap(from: lastPoint.recordedAt, to: point.recordedAt, cause: absence ?? blocker ?? .silent)
        }
        if log?.events.last?.kind == .signalLost { note(.signalBack) }
        absence = nil
        blocker = nil
        let before = meter
        meter.add(point)
        if detectsModes {
            modes.add(metres: meter.distance - before.distance, seconds: meter.movingSeconds - before.movingSeconds, at: point.recordedAt)
        }
        sessionPoints.append(point)
        // Keep the whole route on the map: thin it out instead of cutting off its start.
        if sessionPoints.count > 8000 {
            sessionPoints = sessionPoints.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        }
        lastPoint = point
        acceptedThisSession += 1
        status = liveSince != nil ? "Aufnahme & Live aktiv" : "Aufnahme läuft"
        if let since = liveSince, point.recordedAt >= since { keepLive(point) } else { keep(point) }
        updateLiveActivity()

        // Optional legacy external server queue — only populated when explicitly enabled.
        if legacyServerEnabled, let queue, (try? queue.count()) ?? 0 < TrackerPolicy.capacity {
            try? queue.append(point)
            pending = (try? queue.count()) ?? pending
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
                guard pausedAt == nil else { return }
                // Transient GPS loss in tunnels/indoors must not kill background tracking.
                blocker = .noSignal
                note(.signalLost)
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
            meter = SessionMeter()
            acceptedThisSession = 0
            singlePoint = nil
            singleBatch = nil
            singleStatus = "Einzelner Standort gelöscht"
            status = "Lokaler Fremdserver-Puffer gelöscht"
        } catch { status = "Lokales Löschen fehlgeschlagen." }
        if let count = try? queue.count() { pending = count }
    }
}
