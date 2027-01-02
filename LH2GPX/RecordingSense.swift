import Foundation

// Platform-independent decisions of the recorder (tested on Linux): when the phone is at rest,
// how the user travels, when a recording starts by itself, and the log of every recording.

/// Notices when the phone stays in one place. Still: positions only wander, so the known place is
/// recorded and no distance adds up. Resting, after three minutes: GPS may use a lower accuracy.
/// A recording begins still; the way counts from the first place as soon as movement is certain.
struct RestDetector: Equatable, Sendable {
    static let delay: TimeInterval = 180, settling: TimeInterval = 60
    static let radius = 25.0
    private(set) var still = true
    private(set) var resting = false
    /// The motion sensors currently report walking, riding or driving.
    var active = false
    /// They report with confidence that the phone lies still. A smooth train can look the same, so speed still counts.
    var lying = false
    /// The place while still, otherwise where the last stop may have begun.
    private(set) var anchor: GPSPoint?
    private var since: Date?
    /// Smoothed speed that is certain. Indoors iOS reports up to 7 km/h for a phone on the table, with a large error.
    private var pace = 0.0
    private var outside = 0
    private var last: Date?
    /// When the phone was last close to the known place.
    private var inside: Date?
    /// Set by the fix that ends a stop: the known place at the time the phone left it. Otherwise the time
    /// spent standing would count as movement.
    private(set) var leaving: GPSPoint?
    /// For the end of automatic recordings: a wider place, where the user may walk around.
    private var place: GPSPoint?

    /// Takes every fix, also those that are not recorded. `speedError` as reported by iOS.
    mutating func add(_ fix: GPSPoint, speedError: Double = 0) {
        guard fix.horizontalAccuracy >= 0, fix.horizontalAccuracy.isFinite else { return }
        leaving = nil
        let gap = last.map { max(0, fix.recordedAt.timeIntervalSince($0)) } ?? 0, sparse = gap > 20
        last = fix.recordedAt
        if let speed = fix.speed.map({ max(0, $0 - max(0, speedError)) }) {
            let share = 1 - exp(-gap / 10)
            pace += share * (speed - pace)
        } else if sparse { pace = 0 }
        // Poor positions come with invented speeds.
        let sure = pace >= 0.35 && fix.horizontalAccuracy <= 25
        let quick = pace >= 1 && fix.horizontalAccuracy <= 30
        if place.map({ quick || fix.distance(to: $0) > max(Self.radius, blur(fix, $0)) }) ?? true { place = fix }
        guard let anchor, let since else { self.anchor = fix; self.since = fix.recordedAt; inside = fix.recordedAt; return }

        let step = fix.distance(to: anchor), reach = max(10, blur(fix, anchor))
        if still {
            let left = pace >= 3 && quick && step > max(5, fix.horizontalAccuracy)
                || step > reach && !lying && (sure || active) || step > max(2 * reach, 2 * Self.radius)
            if step <= reach / 2 { inside = fix.recordedAt }
            outside = left ? outside + 1 : 0
            // One position alone may be an outlier, unless positions are rare.
            if outside >= 2 || left && sparse {
                still = false
                resting = false
                outside = 0
                leaving = GPSPoint(id: UUID(), recordedAt: min(inside ?? since, fix.recordedAt.addingTimeInterval(-1)),
                                   latitude: anchor.latitude, longitude: anchor.longitude,
                                   horizontalAccuracy: anchor.horizontalAccuracy, altitude: anchor.altitude, speed: 0)
                self.anchor = fix
                self.since = fix.recordedAt
                return
            }
            // A poor first position is corrected, otherwise the place stays exactly the same.
            if anchor.horizontalAccuracy > 30, fix.horizontalAccuracy <= anchor.horizontalAccuracy / 2 { self.anchor = fix }
        } else if (step > reach || sure) && !(lying && pace < 1) {
            self.anchor = fix
            self.since = fix.recordedAt
            return
        } else if fix.recordedAt.timeIntervalSince(since) >= Self.settling {
            still = true
            self.anchor = fix
            inside = fix.recordedAt
        }
        if still, fix.recordedAt.timeIntervalSince(since) >= Self.delay { resting = true }
    }

    /// How far a point must be from the previous one. Without a certain speed a shorter step proves nothing.
    func step(for fix: GPSPoint, minimum: Double) -> Double {
        still ? max(1, minimum) : pace >= 0.35 && fix.horizontalAccuracy <= 25 ? minimum : max(minimum, fix.horizontalAccuracy)
    }

    /// The stop begins some metres beside the last recorded point. Staying at that point keeps the offset out of the distance.
    func kept(_ known: GPSPoint, after last: GPSPoint?) -> GPSPoint {
        guard let last, last.distance(to: known) <= max(10, blur(known, last)) else { return known }
        return GPSPoint(id: known.id, recordedAt: known.recordedAt, latitude: last.latitude, longitude: last.longitude,
                        horizontalAccuracy: last.horizontalAccuracy, altitude: last.altitude ?? known.altitude, speed: known.speed)
    }

    private func blur(_ a: GPSPoint, _ b: GPSPoint) -> Double { a.horizontalAccuracy + b.horizontalAccuracy }

    /// The motion sensors report walking, riding or driving before the position shows it.
    mutating func wake(at time: Date) {
        resting = false
        since = time
    }

    /// When the phone arrived at the place where it is.
    var placeSince: Date? { place?.recordedAt }

    /// How long the phone has been at this place, also if the user walks around there.
    func restSeconds(at now: Date) -> TimeInterval { place.map { max(0, now.timeIntervalSince($0.recordedAt)) } ?? 0 }

    /// The known place instead of a wandering position, otherwise every break would add distance.
    /// `last` is the last point of the recording, nil after a pause.
    func settled(_ fix: GPSPoint, after last: GPSPoint? = nil) -> GPSPoint {
        guard still, let anchor = anchor.map({ kept($0, after: last) }) else { return fix }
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
