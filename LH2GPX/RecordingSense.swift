import Foundation

// Platform-independent decisions of the recorder (tested on Linux): when the phone is at rest,
// how the user travels, when a recording starts by itself, and the log of every recording.

/// Notices when the phone stays in one place, so that GPS can be switched to a lower accuracy.
struct RestDetector: Equatable, Sendable {
    static let delay: TimeInterval = 180
    static let radius = 25.0
    private(set) var resting = false
    /// Best position of the current place.
    private(set) var anchor: GPSPoint?
    private(set) var since: Date?
    private var arrived: Date?

    /// Takes every fix, also those that are not recorded.
    mutating func add(_ fix: GPSPoint) {
        guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy.isFinite else { return }
        guard let anchor, let since else { restart(at: fix); return }
        let step = fix.distance(to: anchor)
        let fast = (fix.speed ?? 0) >= 1 && fix.horizontalAccuracy <= 30
        if fast || step > max(Self.radius, fix.horizontalAccuracy + anchor.horizontalAccuracy) {
            restart(at: fix)
            return
        }
        if fix.horizontalAccuracy < anchor.horizontalAccuracy { self.anchor = fix }
        if fix.recordedAt.timeIntervalSince(since) >= Self.delay { resting = true }
    }

    /// The motion sensors report walking, riding or driving before the position shows it.
    mutating func wake(at time: Date) {
        resting = false
        since = time
    }

    /// How long the phone has been at this place, also if the user walks around there.
    func restSeconds(at now: Date) -> TimeInterval { arrived.map { max(0, now.timeIntervalSince($0)) } ?? 0 }

    private mutating func restart(at fix: GPSPoint) {
        anchor = fix
        since = fix.recordedAt
        arrived = fix.recordedAt
        resting = false
    }

    /// Wi-Fi positions wander by dozens of metres. While at rest the known place is recorded instead,
    /// otherwise every break would add distance.
    func settled(_ fix: GPSPoint) -> GPSPoint {
        guard resting, let anchor else { return fix }
        return GPSPoint(id: fix.id, recordedAt: fix.recordedAt, latitude: anchor.latitude, longitude: anchor.longitude,
                        horizontalAccuracy: anchor.horizontalAccuracy, altitude: anchor.altitude, speed: 0)
    }
}

/// Same names as in the statistics of the Webkonto.
enum TravelMode: String, Codable, CaseIterable, Sendable {
    case walking = "WALKING", running = "RUNNING", cycling = "CYCLING", vehicle = "IN_PASSENGER_VEHICLE", flying = "FLYING"

    /// Same limits as the server, for phones without motion sensors or permission. Metres per second.
    static func guess(speed: Double) -> TravelMode {
        switch speed * 3.6 {
        case ..<7: return .walking
        case ..<25: return .cycling
        case ..<200: return .vehicle
        default: return .flying
        }
    }

    /// The sensors sometimes take a smooth ride for standing or walking.
    func plausible(speed: Double) -> Bool {
        switch self {
        case .walking: return speed * 3.6 < 12
        case .running: return speed * 3.6 < 30
        case .cycling: return speed * 3.6 < 80
        case .vehicle: return speed * 3.6 < 320
        case .flying: return speed * 3.6 >= 150
        }
    }
}

/// One report of the motion sensors.
struct MotionSample: Equatable, Sendable {
    var time: Date
    /// nil: at rest or unknown.
    var mode: TravelMode?
    var still: Bool
    var confident: Bool
}

/// Splits distance and time in motion by means of transport.
struct ModeMeter: Codable, Equatable, Sendable {
    struct Sum: Codable, Equatable, Sendable { var metres = 0.0, seconds = 0.0 }
    static let hold: TimeInterval = 15
    private(set) var current: TravelMode?
    private var candidate: TravelMode?
    private var candidateSince: Date?
    private var values: [String: Sum] = [:]

    var sums: [(mode: TravelMode, sum: Sum)] {
        values.compactMap { key, sum in TravelMode(rawValue: key).map { ($0, sum) } }
            .filter { $0.1.metres >= 50 || $0.1.seconds >= 60 }
            .sorted { $0.1.metres > $1.1.metres }
    }

    /// A change counts once the sensors have reported it for some seconds.
    mutating func note(_ sample: MotionSample) {
        guard sample.confident, let mode = sample.mode, mode != current else {
            if sample.mode == current { candidate = nil }
            return
        }
        guard current != nil else { current = mode; return }
        if candidate != mode { candidate = mode; candidateSince = sample.time; return }
        settle(at: sample.time)
    }

    private mutating func settle(at time: Date) {
        guard let candidate, let since = candidateSince, time.timeIntervalSince(since) >= Self.hold else { return }
        current = candidate
        self.candidate = nil
    }

    mutating func add(metres: Double, seconds: Double, at time: Date) {
        settle(at: time)
        guard metres > 0 || seconds > 0 else { return }
        let speed = seconds > 0 ? metres / seconds : 0
        var mode = current ?? .guess(speed: speed)
        if !mode.plausible(speed: speed) {
            // Distance is counted in steps and may arrive without time; then nothing can be concluded.
            mode = seconds >= 5 && mode != .flying ? .guess(speed: speed) : (mode == .flying ? .guess(speed: speed) : mode)
        }
        values[mode.rawValue, default: Sum()].metres += metres
        values[mode.rawValue, default: Sum()].seconds += seconds
    }
}

/// Decides whether the user has set off. Runs only when iOS wakes the app after a move.
enum AutoStart {
    enum Setting: String, CaseIterable, Sendable { case off, ask, start }
    static let window: TimeInterval = 600
    /// Automatically started recordings end by themselves after this time at one place.
    static let endAfter: TimeInterval = 20 * 60
    /// Shorter ones were a false alarm and are not kept.
    static let shortest = 300.0

    static func departure(_ samples: [MotionSample], speed: Double?, now: Date) -> TravelMode? {
        let recent = samples.filter { $0.confident && $0.time >= now.addingTimeInterval(-window) && $0.time <= now }
            .sorted { $0.time < $1.time }
        if let last = recent.last {
            // Arrived again: standing for a minute or longer.
            if last.still, last.mode == nil, now.timeIntervalSince(last.time) >= 60 { return nil }
            var seconds: [TravelMode: TimeInterval] = [:]
            for (index, sample) in recent.enumerated() {
                guard let mode = sample.mode else { continue }
                let end = index + 1 < recent.count ? recent[index + 1].time : now
                seconds[mode, default: 0] += end.timeIntervalSince(sample.time)
            }
            if let vehicle = seconds[.vehicle], vehicle >= 45 { return .vehicle }
            let best = seconds.max { $0.value < $1.value }
            if let best, best.value >= 90 { return best.key }
            return nil
        }
        // No sensors or no permission: only clearly faster than walking counts.
        guard let speed, speed >= 3 else { return nil }
        return .guess(speed: speed)
    }

    /// Not right after a stop by hand, and not one question after the other.
    static func allowed(now: Date, stopped: Date?, asked: Date?) -> Bool {
        if let stopped, (0..<900).contains(now.timeIntervalSince(stopped)) { return false }
        if let asked, (0..<3600).contains(now.timeIntervalSince(asked)) { return false }
        return true
    }
}

/// What happened during a recording. Kept on the phone only.
struct RecordingLog: Codable, Equatable, Identifiable, Sendable {
    enum Kind: String, Codable, Sendable {
        case started, autoStarted, resumed, stopped, autoStopped, closed
        case signalLost, signalBack, requested, imprecise, precise, lowPowerOn, lowPowerOff, permission, storage
        case resting, moving, paused, continued, discarded
    }
    enum Cause: String, Codable, Sendable {
        case noSignal, imprecise, permission, silent, closedApp, endedBySystem, restarted

        var title: String {
            switch self {
            case .noSignal: return "Kein brauchbares GPS-Signal"
            case .imprecise: return "Genauer Standort war aus"
            case .permission: return "Standortfreigabe fehlte"
            case .silent: return "iOS hat keine Standorte geliefert"
            case .closedApp: return "Die App wurde geschlossen"
            case .endedBySystem: return "iOS hat die App beendet oder sie ist abgestürzt"
            case .restarted: return "Das iPhone war aus oder wurde neu gestartet"
            }
        }
        var advice: String {
            switch self {
            case .noSignal: return "Typisch für Tunnel, Gebäude und Tiefgaragen."
            case .imprecise: return "Einstellungen → LH2GPX → Standort → „Genauer Standort“ einschalten."
            case .permission: return "Einstellungen → LH2GPX → Standort → „Immer“ wählen."
            case .silent: return "Prüfe Stromsparmodus und Standortfreigabe „Immer“."
            case .closedApp: return "Wische die App während einer Aufnahme nicht aus dem App-Umschalter."
            case .endedBySystem: return "Mit der Freigabe „Immer“ startet iOS die App nach etwa 500 m Bewegung selbst wieder."
            case .restarted: return "Nach einem Neustart das iPhone einmal entsperren, dann geht die Aufnahme weiter."
            }
        }
    }
    struct Event: Codable, Equatable, Sendable { var time: Date; var kind: Kind; var note: String? }
    struct Gap: Codable, Equatable, Sendable {
        var from: Date, to: Date, cause: Cause
        var seconds: TimeInterval { max(0, to.timeIntervalSince(from)) }
    }
    /// The map draws no line across a longer pause.
    static let gapLimit: TimeInterval = 300

    var id: UUID
    var startedAt: Date
    var endedAt: Date?
    var profile: String
    var points = 0
    var metres = 0.0
    var modes: [String: ModeMeter.Sum] = [:]
    var events: [Event] = []
    var gaps: [Gap] = []
    /// Set when iOS announces the end of the app.
    var closing: Date?
    var restSeconds = 0.0
    var pausedSeconds: Double?

    init(id: UUID, startedAt: Date, profile: String) {
        self.id = id
        self.startedAt = startedAt
        self.profile = profile
    }

    mutating func add(_ kind: Kind, at time: Date, note: String? = nil) {
        // A weak signal can come and go hundreds of times.
        if events.count >= 400, ![.stopped, .autoStopped, .closed, .resumed].contains(kind) { return }
        if let last = events.last {
            if last.kind == kind, last.note == note, kind != .resumed { return }
            if last.kind == .resting, kind == .moving { restSeconds += max(0, time.timeIntervalSince(last.time)) }
        }
        events.append(Event(time: time, kind: kind, note: note))
    }

    /// Why the app was gone between two launches.
    func absence(since last: Date, booted: Date?) -> Cause {
        if let booted, booted > last { return .restarted }
        if let closing, closing >= last.addingTimeInterval(-90) { return .closedApp }
        return .endedBySystem
    }

    mutating func gap(from: Date, to: Date, cause: Cause) {
        guard to.timeIntervalSince(from) > Self.gapLimit else { return }
        gaps.append(Gap(from: from, to: to, cause: cause))
    }

    /// Share of the time without gaps, 0...1.
    func coverage(until now: Date) -> Double {
        let total = (endedAt ?? now).timeIntervalSince(startedAt) - (pausedSeconds ?? 0)
        guard total > 0 else { return 1 }
        return min(1, max(0, 1 - gaps.reduce(0) { $0 + $1.seconds } / total))
    }
}

/// One small file per recording; the oldest are removed.
struct RecordingLogStore: Sendable {
    let folder: URL
    static let limit = 200

    private func file(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString.lowercased()).json") }

    func load(_ id: UUID) -> RecordingLog? {
        guard let data = try? Data(contentsOf: file(id)) else { return nil }
        return try? JSONDecoder().decode(RecordingLog.self, from: data)
    }

    func save(_ log: RecordingLog) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(log)
        #if os(iOS)
        try data.write(to: file(log.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file(log.id), options: .atomic)
        #endif
    }

    func all() -> [RecordingLog] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(RecordingLog.self, from: Data(contentsOf: $0)) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    func trim() {
        for log in all().dropFirst(Self.limit) { try? FileManager.default.removeItem(at: file(log.id)) }
    }
}
