import BackgroundTasks
import Combine
import CoreLocation
import Foundation
import ImageIO
import Network
import UIKit

/// Rich, phase-aware progress snapshot shared across sync, import, export, and photo uploads.
struct ActivityProgress: Equatable, Identifiable {
    enum State: Equatable { case running, paused, succeeded, failed }

    struct Metric: Equatable, Identifiable {
        let id: String
        let label: String
        let value: String

        init(_ label: String, _ value: String) {
            self.id = label
            self.label = label
            self.value = value
        }
    }

    let id: UUID
    let title: String
    let icon: String
    let steps: [String]
    var activeStep: Int
    /// 0...1 or nil for animated indeterminate bar.
    var fraction: Double?
    var phaseTitle: String
    var detail: String
    var metrics: [Metric]
    var state: State
    let startedAt: Date
    var finishedAt: Date?

    static func formatBytes(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024.0
        if kb < 1024 { return "\(Int(kb.rounded())) KB" }
        let mb = kb / 1024.0
        return mb.formatted(.number.precision(.fractionLength(0...2))) + " MB"
    }
}

/// App side of the Webkonto sync: local copy, triggers (open, button, background refresh/processing),
/// network policy, photo downscaling + EXIF extraction, and import/export.
@MainActor
final class SyncModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let taskID = "de.roeber.lh2gpx.sync"
    static let processingTaskID = "de.roeber.lh2gpx.sync.processing"

    @Published private(set) var state = SyncState()
    @Published private(set) var running = false
    @Published private(set) var message = "Noch kein Abgleich"
    @Published private(set) var activity: ActivityProgress?
    @Published private(set) var statsByYear: [Int: [String: JSONValue]] = [:]
    @Published private(set) var loadingStatsYear: Int?
    @Published private(set) var onWiFi = false
    @Published private(set) var online = true
    /// The last syncs, only on this phone.
    @Published private(set) var log = SyncLog()
    @Published private(set) var revision = 0
    @Published var allowCellular = UserDefaults.standard.bool(forKey: "sync.cellular") {
        didSet { UserDefaults.standard.set(allowCellular, forKey: "sync.cellular") }
    }
    @Published var showPhotos = UserDefaults.standard.object(forKey: "sync.photos") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showPhotos, forKey: "sync.photos") }
    }
    @Published var showZones = UserDefaults.standard.object(forKey: "sync.zones") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showZones, forKey: "sync.zones") }
    }

    var stats: [String: JSONValue] { statsByYear[Calendar.current.component(.year, from: Date())] ?? [:] }
    var allStats: [String: JSONValue] { statsByYear[0] ?? [:] }

    var availableYears: [Int] {
        var years = Set<Int>([Calendar.current.component(.year, from: Date())])
        if case .object(let map)? = allStats["years"] {
            for key in map.keys { if let y = Int(key) { years.insert(y) } }
        } else if case .object(let map)? = localStats[0]?["years"] {
            for key in map.keys { if let y = Int(key) { years.insert(y) } }
        }
        return years.sorted(by: >)
    }

    /// Statistics worked out from the tracks on this phone, for years without an answer of the server.
    @Published private(set) var localStats: [Int: [String: JSONValue]] = [:]
    @Published private(set) var localStatsMissing = 0
    private let dayBook = DayBook()
    var noticePackage: (() -> [SyncNotice])?
    var noticesReceived: (([SyncNotice], [SyncNotice]) -> Void)?

    private(set) var store: SyncStore?
    private let monitor = NWPathMonitor()
    private weak var tracker: TrackerModel?
    private var activeRecording: UUID? { tracker?.recordingID }
    var runningRecording: RunningRecording? { activeRecording.map { RunningRecording(id: $0, since: tracker?.recordingSince) } }
    private var attached = false
    private var pendingResync = false
    private var retryTask: Task<Void, Never>?
    private var transientFailures = 0
    private var dismissActivityTask: Task<Void, Never>?
    private var locationTimeoutTask: Task<Void, Never>?
    private let locator = CLLocationManager()
    private var locationWait: CheckedContinuation<CLLocation?, Never>?
    private var waitingForAuth = false

    override init() {
        super.init()
        openStore()
        monitor.pathUpdateHandler = { [weak self] path in
            let cheap = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            let online = path.status == .satisfied
            Task { @MainActor in self?.onWiFi = cheap; self?.online = online }
        }
        monitor.start(queue: DispatchQueue(label: "de.roeber.lh2gpx.sync.path"))
        locator.delegate = self
    }

    /// Fails before the first unlock after a restart of the phone; called again later.
    private func openStore() {
        guard store == nil, let support = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return }
        try? FileManager.default.createDirectory(at: support.appendingPathComponent("WebkontoSyncV1", isDirectory: true),
            withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        do {
            let current: SyncStore
            do { current = try SyncStore.current(in: support) } catch is DecodingError {
                // Unreadable content: keep the file for rescue and load everything from the server again.
                current = try SyncStore.replacingDamaged(in: support)
            }
            let old = current.state
            let hasAccountData = old.lastSync != nil || !old.cursor.isEmpty || !old.tracks.isEmpty ||
                !old.photos.isEmpty || !old.zones.isEmpty || !old.settings.isEmpty
            store = try (DeviceKey.absent && hasAccountData) ? current.separateWorkspace() : current
        } catch { message = "Lokaler Speicher noch nicht verfügbar."; return }
        adoptLegacyTracks(in: support)
        state = store?.state ?? SyncState()
        log = store.map { SyncLog.read($0.root) } ?? SyncLog()
        message = state.lastError ?? (state.lastSync == nil ? "Noch kein Abgleich" : "Abgeglichen")
        loadCachedStats()
    }

    /// Once after the update from version 1.x.
    private func adoptLegacyTracks(in support: URL) {
        let done = "legacy.tracks.adopted", file = LegacyTracks.file(in: support)
        guard let store, !UserDefaults.standard.bool(forKey: done) else { return }
        if FileManager.default.fileExists(atPath: file.path) {
            // Unreadable now, for example before the first unlock: try again at the next launch.
            guard let data = try? Data(contentsOf: file), let tracks = try? LegacyTracks.read(data),
                  (try? store.adopt(tracks)) != nil else { return }
        }
        UserDefaults.standard.set(true, forKey: done)
    }

    /// At launch, when the app becomes active and after the first unlock of the phone.
    func recover() {
        openStore()
        tracker?.recover()
    }

    private lazy var syncSession = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
    @Published private(set) var workspaceID = UUID()

    func disconnect() throws {
        // Points of this recording belong to the account that is being disconnected.
        guard tracker?.tracking != true, tracker?.liveWaiting ?? 0 == 0 else { throw DisconnectError.recording }
        guard let previous = store, !running, loadingStatsYear == nil, activity?.state != .running else { throw CocoaError(.fileWriteUnknown) }
        let fresh = try previous.separateWorkspace()
        retryTask?.cancel()
        pendingResync = false
        store = fresh
        state = fresh.state
        log = SyncLog()
        statsByYear = [:]
        localStats = [:]
        activity = nil
        message = "Noch kein Abgleich"
        workspaceID = UUID()
        revision += 1
        guard DeviceKey.remove() else {
            message = "Geräteschlüssel konnte nicht entfernt werden. Erneut trennen."
            throw CocoaError(.fileWriteUnknown)
        }
    }

    enum DisconnectError: LocalizedError {
        case recording
        var errorDescription: String? { "Beende zuerst die Aufnahme und warte, bis alle Live-Punkte übertragen sind." }
    }

    var paired: Bool {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "webDemo") != nil { return true }
        #endif
        return DeviceKey.present
    }
    /// The key has been stored: everything that depends on `paired` is drawn again.
    func linkChanged() { revision += 1 }

    func standing(_ pair: PairLink) -> SyncStanding {
        .make(state, .init(pending: pair.pending, removed: paired && pair.removed, running: running, paused: activity?.state == .paused,
                           fraction: activity?.fraction, online: online, bulkAllowed: bulkAllowed, recording: runningRecording))
    }

    #if DEBUG
    /// Pictures of the page "Webkonto": "-webDemo done|running".
    func demo(_ name: String) {
        let now = Date()
        state.lastSync = now.addingTimeInterval(-240)
        for index in 0..<14 { state.tracks[UUID()] = SyncTrack(client: nil, first: nil, last: nil, points: 900, loaded: index > 2 || name == "done") }
        var later = state
        for _ in 0..<2 { later.tracks[UUID()] = SyncTrack(client: nil, first: nil, last: nil, points: 2, loaded: true) }
        log.add(SyncLog.entry(from: state, to: later, pulled: 2, pushed: 0, error: nil, time: now.addingTimeInterval(-90_000)))
        log.add(SyncLog.entry(from: state, to: state, pulled: 0, pushed: 0, error: "Kein Netz", time: now.addingTimeInterval(-9_000)))
        for age in [7_200, 3_600, 240] { log.add(SyncLog.entry(from: state, to: state, pulled: 0, pushed: 0, error: nil, time: now.addingTimeInterval(-Double(age)))) }
        online = true
        guard name == "running" else { return }
        running = true
        _ = beginActivity(title: "Webkonto-Abgleich", icon: "arrow.triangle.2.circlepath", steps: SyncPhase.allCases.map(\.shortTitle),
                          phaseTitle: SyncPhase.downloadTracks.headline, detail: "11 von 14 Strecken", fraction: 0.63)
        activity?.activeStep = SyncPhase.downloadTracks.index
    }
    #endif
    var bulkAllowed: Bool { onWiFi || allowCellular || loadsOnce }
    private var loadsOnce = false

    /// "Jetzt laden": once also over the mobile network.
    func loadNow() async {
        loadsOnce = true
        await sync(manual: true)
        loadsOnce = false
    }
    var waiting: Int { state.outbox.count }
    var usesMiles: Bool { preference("units") == "mi" }

    private var key: (revision: Int, text: String)?
    /// Shortening changes points, but not the number of waiting parts.
    private var trimmed = 0

    /// Changes only when points may have changed; `revision` also counts names, notices and empty syncs.
    var dataKey: String {
        if let key, key.revision == revision { return key.text }
        let loaded = state.tracks.values.lazy.filter(\.loaded).count
        let text = "\(workspaceID) \(state.cursor) \(state.outbox.count) \(loaded) \(state.pendingPrivacyChange) \(trimmed)"
        key = (revision, text)
        return text
    }

    /// Units and appearance: with an account for all devices, without one only on this iPhone.
    func preference(_ key: String) -> String? {
        if paired { if case .string(let value)? = state.settings[key] { return value }; return nil }
        return UserDefaults.standard.string(forKey: "local." + key)
    }

    func setPreference(_ key: String, _ value: String) {
        UserDefaults.standard.set(value, forKey: "local." + key)
        if paired { setSetting(key, .string(value)) } else { revision += 1 }
    }

    /// Connects TrackerModel to SyncStore without duplicating points already sent via live ingest.
    func attach(_ tracker: TrackerModel) {
        guard !attached else { return }
        attached = true
        self.tracker = tracker
        tracker.onRecordingStateChanged = { [weak self] isOn in
            guard let self, !isOn else { return }
            Task { await self.sync() }
        }
        tracker.onCheckpoint = { [weak self] in
            guard let self, self.paired, self.bulkAllowed else { return }
            Task { await self.sync() }
        }
        tracker.savePending = { [weak self] points, recording in
            guard let self, let store = self.store else { throw CocoaError(.fileWriteUnknown) }
            try store.recordBatch(points, recording: recording, handoff: true)
            self.state = store.state
            self.revision += 1
        }
        tracker.breakSequence = { [weak self] recording in
            guard let store = self?.store else { throw CocoaError(.fileWriteUnknown) }
            try store.breakSequence(of: recording)
        }
        tracker.withdraw = { [weak self] recording in
            guard let self, let store = self.store, !self.running else { return false }
            guard try store.withdraw(recording) else { return false }
            self.state = store.state
            self.revision += 1
            return true
        }
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.recover() }
        }
        recover()
    }

    func dismissActivity() {
        dismissActivityTask?.cancel()
        dismissActivityTask = nil
        activity = nil
    }

    private func beginActivity(
        title: String,
        icon: String,
        steps: [String],
        phaseTitle: String,
        detail: String,
        fraction: Double? = nil,
        metrics: [ActivityProgress.Metric] = []
    ) -> UUID {
        dismissActivityTask?.cancel()
        dismissActivityTask = nil
        let id = UUID()
        activity = ActivityProgress(
            id: id,
            title: title,
            icon: icon,
            steps: steps,
            activeStep: 0,
            fraction: fraction,
            phaseTitle: phaseTitle,
            detail: detail,
            metrics: metrics,
            state: .running,
            startedAt: Date(),
            finishedAt: nil
        )
        return id
    }

    private func updateActivity(
        _ id: UUID,
        step: Int? = nil,
        fraction: Double? = nil,
        clearFraction: Bool = false,
        phaseTitle: String? = nil,
        detail: String? = nil,
        metrics: [ActivityProgress.Metric]? = nil,
        state: ActivityProgress.State = .running
    ) {
        guard var current = activity, current.id == id,
              current.state == .running || current.state == .paused else { return }
        current.state = state
        if let step { current.activeStep = step }
        if clearFraction { current.fraction = nil }
        else if let fraction { current.fraction = min(1.0, max(0.0, fraction)) }
        if let phaseTitle { current.phaseTitle = phaseTitle }
        if let detail { current.detail = detail }
        if let metrics { current.metrics = metrics }
        activity = current
    }

    private func finishActivity(
        _ id: UUID,
        succeeded: Bool,
        phaseTitle: String,
        detail: String,
        metrics: [ActivityProgress.Metric]? = nil,
        autoHideSeconds: UInt64 = 4
    ) {
        guard var current = activity, current.id == id else { return }
        current.state = succeeded ? .succeeded : .failed
        current.finishedAt = Date()
        if succeeded {
            current.fraction = 1.0
            current.activeStep = max(0, current.steps.count - 1)
        }
        current.phaseTitle = phaseTitle
        current.detail = detail
        if let metrics { current.metrics = metrics }
        activity = current
        dismissActivityTask?.cancel()
        if autoHideSeconds > 0 {
            dismissActivityTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: autoHideSeconds * 1_000_000_000)
                guard !Task.isCancelled, self?.activity?.id == id else { return }
                self?.activity = nil
            }
        }
    }

    func sync(manual: Bool = false) async {
        guard let store else { return }
        if running {
            pendingResync = true
            return
        }
        guard let key = DeviceKey.read(), let api = SyncAPI(key: key) else {
            if manual { message = "Verbinde die App zuerst mit der Website." }
            return
        }
        tracker?.flushRecorded()
        retryTask?.cancel()
        retryTask = nil
        pendingResync = false
        running = true
        message = "Abgleich läuft …"

        let actID = beginActivity(
            title: "Webkonto-Abgleich",
            icon: "arrow.triangle.2.circlepath",
            steps: SyncPhase.allCases.map(\.shortTitle),
            phaseTitle: SyncPhase.pullFeed.headline,
            detail: "Verbinde mit lh2gpx.devroeber.de …",
            fraction: nil,
            metrics: [ActivityProgress.Metric("Netz", onWiFi ? "WLAN" : (allowCellular ? "Mobilfunk" : "Nur kleine Pakete"))]
        )

        var bgID: UIBackgroundTaskIdentifier = .invalid
        bgID = UIApplication.shared.beginBackgroundTask(withName: "lh2gpx.sync") {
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

        let session = syncSession
        let engine = SyncEngine(api: api, store: store, transport: session)
        let year = Calendar.current.component(.year, from: Date())
        let started = Date()
        let before = store.state
        var pulled = 0, pushed = 0, problem: String?
        defer {
            if self.store === store {
                log.add(SyncLog.entry(from: before, to: store.state, pulled: pulled, pushed: pushed, error: problem, time: Date()))
                log.write(store.root)
            }
        }
        do {
            let result = try await engine.run(
                allowBulk: bulkAllowed,
                year: year,
                timeZone: TimeZone.current.identifier,
                activeRecording: activeRecording,
                activeSince: tracker?.recordingSince,
                onProgress: { [weak self] prog in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        var metrics: [ActivityProgress.Metric] = [
                            ActivityProgress.Metric("Phase", "\(prog.phase.index + 1)/\(SyncPhase.allCases.count) · \(prog.phase.shortTitle)")
                        ]
                        if prog.totalUnits > 0, !prog.unitLabel.isEmpty {
                            metrics.append(ActivityProgress.Metric(prog.unitLabel, "\(prog.completedUnits) / \(prog.totalUnits)"))
                        } else if prog.completedUnits > 0, !prog.unitLabel.isEmpty {
                            metrics.append(ActivityProgress.Metric(prog.unitLabel, "\(prog.completedUnits)"))
                        }
                        if prog.remainingUnits > 0, prog.phase == .downloadTracks {
                            metrics.append(ActivityProgress.Metric("Offen", "\(prog.remainingUnits)"))
                        }
                        if prog.pointsLoaded > 0 {
                            metrics.append(ActivityProgress.Metric("Punkte", prog.pointsLoaded.formatted()))
                        }
                        if prog.bytesTransferred > 0 {
                            metrics.append(ActivityProgress.Metric("Daten", ActivityProgress.formatBytes(prog.bytesTransferred)))
                            let dt = Date().timeIntervalSince(started)
                            if dt >= 1.0 {
                                let bps = Int64(Double(prog.bytesTransferred) / dt)
                                if bps > 0 {
                                    metrics.append(ActivityProgress.Metric("Tempo", "\(ActivityProgress.formatBytes(bps))/s"))
                                }
                            }
                        }
                        if let pause = prog.pausedSeconds {
                            metrics.insert(ActivityProgress.Metric("Weiter in", "\(pause) s"), at: 0)
                        }
                        metrics.append(ActivityProgress.Metric("Netz", self.onWiFi ? "WLAN" : (self.allowCellular ? "Mobilfunk" : "Klein")))
                        self.updateActivity(
                            actID,
                            step: prog.phase.index,
                            fraction: prog.overallFraction,
                            clearFraction: prog.overallFraction == nil,
                            phaseTitle: prog.pausedSeconds != nil ? "Server-Limit · automatische Pause" : prog.phase.headline,
                            detail: prog.detail,
                            metrics: metrics,
                            state: prog.pausedSeconds != nil ? .paused : .running
                        )
                    }
                }
            )
            transientFailures = 0
            (pulled, pushed, problem) = (result.pulled, result.pushed, result.rejectedReason)
            if result.throttled {
                let open = store.state.tracks.values.filter { !$0.loaded }.count
                message = "Abgleich pausiert (Server-Limit) · noch \(open) Strecken offen"
                finishActivity(actID, succeeded: false, phaseTitle: "Server-Limit erreicht", detail: message,
                               metrics: [ActivityProgress.Metric("Offen", "\(open) Strecken")], autoHideSeconds: 7)
                retrySoon(seconds: result.retryAfterSeconds ?? 65)
            } else if let rejected = result.rejectedReason {
                message = rejected
                finishActivity(actID, succeeded: false, phaseTitle: "Teilweise abgelehnt", detail: rejected, autoHideSeconds: 8)
            } else if result.waitingForWiFi > 0 {
                message = "Abgeglichen · \(result.waitingForWiFi) große Pakete warten auf WLAN"
                finishActivity(actID, succeeded: true, phaseTitle: "Abgeglichen (WLAN ausstehend)", detail: message,
                               metrics: [ActivityProgress.Metric("Warten auf WLAN", "\(result.waitingForWiFi)")], autoHideSeconds: 5)
            } else {
                message = "Abgeglichen"
                let summaryDetail = (result.pulled + result.pushed == 0)
                    ? "Alles ist bereits auf dem aktuellen Server-Stand."
                    : "\(result.pulled) empfangen · \(result.pushed) gesendet."
                finishActivity(actID, succeeded: true, phaseTitle: "Abgleich abgeschlossen", detail: summaryDetail,
                               metrics: [
                                ActivityProgress.Metric("Strecken", "\(store.state.tracks.count)"),
                                ActivityProgress.Metric("Fotos", "\(store.state.photos.count)")
                               ],
                               autoHideSeconds: manual ? 4 : 2)
            }
        } catch SyncError.rateLimited(let retry) {
            message = SyncError.rateLimited(retry).localizedDescription
            problem = message
            finishActivity(actID, succeeded: false, phaseTitle: "Server-Limit", detail: message, autoHideSeconds: 6)
            retrySoon(seconds: retry ?? 65)
        } catch {
            message = error.localizedDescription
            problem = message
            finishActivity(actID, succeeded: false, phaseTitle: "Abgleich fehlgeschlagen", detail: message, autoHideSeconds: 8)
            let temporary: Bool
            if let syncError = error as? SyncError, case .server(let code) = syncError { temporary = code >= 500 || code == 408 }
            else if let network = error as? URLError { temporary = network.code != .cancelled }
            else { temporary = false }
            if temporary {
                transientFailures = min(6, transientFailures + 1)
                retrySoon(seconds: min(900, 15 * (1 << transientFailures)))
            }
        }
        await exchangeNotices()
        state = store.state
        loadCachedStats()
        revision += 1
        running = false
        settle()
        if pendingResync {
            pendingResync = false
            Task { @MainActor in await self.sync() }
        }
    }

    /// Server is always source of truth: clear local cursor/cache and pull everything cleanly.
    func forceFullSync() async {
        guard !running, let store else { return }
        do { try store.resetForFullSync() }
        catch {
            message = "Webdaten konnten nicht zurückgesetzt werden. Speicher prüfen."
            return
        }
        state = store.state
        revision += 1
        await sync(manual: true)
    }

    func remoteImports() async throws -> [RemoteImport] {
        let owner = workspaceID
        guard let key = DeviceKey.read(), let api = SyncAPI(key: key) else { throw SyncError.notAllowed }
        let request = try api.request("GET", "changes", query: [.init(name: "limit", value: "1"),
                                                                .init(name: "include_imports", value: "true")])
        let (data, response) = try await syncSession.data(for: request)
        guard workspaceID == owner, DeviceKey.read() == key else { throw SyncError.notAllowed }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw SyncError.server((response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        guard let jobs = try JSONDecoder().decode(ImportFeed.self, from: data).imports else {
            throw SyncError.server(501)
        }
        return jobs
    }

    func loadStats(for year: Int, force: Bool = false) async {
        // Shown at once from the last answer, fetched again when the account has changed since.
        if !force, statsByYear[year] != nil, state.statsCursor?[year] == state.cursor || running { return }
        guard let store, let key = DeviceKey.read(), let api = SyncAPI(key: key) else { return }
        loadingStatsYear = year
        defer { loadingStatsYear = nil }
        let session = syncSession
        let engine = SyncEngine(api: api, store: store, transport: session)
        if let data = try? await engine.fetchStats(year: year, timeZone: TimeZone.current.identifier),
           let decoded = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
            guard self.store === store else { return }
            state.statsCursor = store.state.statsCursor
            statsByYear[year] = decoded
        }
    }

    /// Works without a connection and without an account.
    func loadLocalStats(for year: Int) async {
        guard let store else { return }
        let result = await dayBook.days(from: store, excluding: activeRecording)
        guard !Task.isCancelled, self.store === store else { return }
        localStatsMissing = result.missing
        localStats[0] = LocalStats.make(result, year: 0)
        if year != 0 { localStats[year] = LocalStats.make(result, year: year) }
    }

    func rename(_ recording: UUID, to name: String) {
        guard let store else { return }
        do { try store.rename(recording, to: name) } catch { message = "Name konnte nicht gespeichert werden."; return }
        state = store.state
        revision += 1
        Task { await exchangeNotices() }
    }

    /// Read and dismissed notices to the server, the whole list back. Errors are left to the next sync.
    func exchangeNotices() async {
        guard let store, let received = noticesReceived, let key = DeviceKey.read(), let api = SyncAPI(key: key) else { return }
        let sent = noticePackage?() ?? []
        let engine = SyncEngine(api: api, store: store, transport: syncSession)
        guard let list = try? await engine.exchangeNotices(sent, timeZone: TimeZone.current.identifier),
              self.store === store else { return }
        if store.state.openNames != state.openNames { state = store.state }
        received(list, sent)
    }

    private func retrySoon(seconds: Int) {
        retryTask?.cancel()
        let wait = UInt64(max(10, min(86400, seconds)))
        retryTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await self.sync()
        }
    }

    private var processingRegistered = false

    /// Registers the BGProcessingTask handler once at launch (SwiftUI's .backgroundTask only covers appRefresh).
    func registerProcessingTask() {
        guard !processingRegistered else { return }
        processingRegistered = true
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.processingTaskID, using: .main) { [weak self] task in
            guard let processing = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Task { @MainActor [weak self] in
                guard let self else {
                    processing.setTaskCompleted(success: false)
                    return
                }
                let job = Task { @MainActor in
                    await self.sync()
                    self.scheduleBackground()
                }
                processing.expirationHandler = {
                    job.cancel()
                }
                await job.value
                processing.setTaskCompleted(success: !job.isCancelled)
            }
        }
    }

    func scheduleBackground() {
        let refresh = BGAppRefreshTaskRequest(identifier: Self.taskID)
        refresh.earliestBeginDate = Date(timeIntervalSinceNow: 20 * 60)
        try? BGTaskScheduler.shared.submit(refresh)

        // Schedule a longer processing task when bulk items are queued or tracks still need downloading.
        let needsProcessing = !state.outbox.isEmpty || state.tracks.values.contains(where: { !$0.loaded })
        if needsProcessing {
            let proc = BGProcessingTaskRequest(identifier: Self.processingTaskID)
            proc.requiresNetworkConnectivity = true
            proc.requiresExternalPower = false
            proc.earliestBeginDate = Date(timeIntervalSinceNow: 5 * 60)
            try? BGTaskScheduler.shared.submit(proc)
        }
    }

    // MARK: - Changes made in the app (server is updated on the next sync)

    func delete(track: UUID) { enqueue(.deleteTrack(track)) }
    func delete(photo: UUID) { enqueue(.deletePhoto(photo)) }
    func delete(zone: UUID) { enqueue(.deleteZone(zone)) }
    func addZone(lat: Double, lon: Double, radius: Int) { enqueue(.zone(lat: lat, lon: lon, radius: radius)) }

    /// Sends only the modified key as a patch so concurrent website settings are preserved.
    func setSetting(_ key: String, _ value: JSONValue) {
        enqueue(.settings([key: value]))
    }

    /// Metres per week or month. Without an account only on this iPhone.
    func goal(_ key: String) -> Double? {
        if paired { return Goals.value(key, in: state.settings) }
        let saved = UserDefaults.standard.double(forKey: key)
        return saved > 0 ? saved : nil
    }

    func setGoal(_ key: String, _ metres: Double?) {
        guard goal(key) != metres else { return }
        UserDefaults.standard.set(metres ?? 0, forKey: key)
        if paired { setSetting(key, metres.map(JSONValue.number) ?? .null) } else { revision += 1 }
    }

    /// Ways on the map, shared by all pages.
    func mapBook() async -> MapBook {
        guard let store else { return MapBook() }
        return await WayShelf.shared.book(from: store, running: activeRecording, key: dataKey)
    }

    func sameWay(as track: UUID) async -> SameWay.Result? {
        guard let store else { return nil }
        return await WayShelf.shared.same(as: track, from: store, running: activeRecording, key: dataKey)
    }

    /// Only for recordings the server does not know yet.
    func trim(_ recording: LocalRecording, from first: Date, to last: Date) -> Bool {
        guard let store, !running, (try? store.trim(recording.id, from: first, to: last)) == true else { return false }
        trimmed += 1
        state = store.state
        revision += 1
        return true
    }

    func discard(_ recording: LocalRecording) {
        guard let store, !running else { return }
        do { try store.discard(recording) } catch { message = "Aufnahme konnte nicht gelöscht werden."; return }
        state = store.state
        revision += 1
    }

    // MARK: - After a recording

    /// Name or deletion for a recording that was just stopped. Live tracks get it once they have arrived here.
    func follow(_ recording: FinishedRecording, name: String? = nil, deletes: Bool = false) {
        guard let store else { return }
        if let name { rename(recording.id, to: name) }
        if deletes || recording.live { FollowUps(store).put(FollowUp(recording, name: name, deletes: deletes)) }
        settle()
    }

    private func settle() {
        guard let store, !running else { return }
        let list = FollowUps(store)
        Task {
            // Reading the points of a long recording takes a moment.
            let open = await Task.detached(priority: .utility) { list.load().map { (item: $0, tracks: $0.open(in: store)) } }.value
            guard !open.isEmpty, self.store === store, !running else { return }
            var deleted: [UUID] = []
            for (item, tracks) in open {
                if item.deletes {
                    if let local = store.localRecordings().first(where: { $0.id == item.id }) { discard(local) }
                    deleted += tracks
                } else if let name = item.name {
                    for track in tracks where store.state.tracks[track]?.client == nil { rename(track, to: name) }
                }
            }
            let found = Dictionary(open.map { ($0.item.id, $0.tracks) }) { a, _ in a }
            list.save(list.load().map { item in
                var item = item
                item.done.formUnion(found[item.id] ?? [])
                return item
            })
            deleted.forEach(delete(track:))
        }
    }

    func exportLocal(_ recording: LocalRecording, format: ExportFormat) async -> URL? {
        let given = state.names?[recording.id]
        return await Task.detached(priority: .userInitiated) {
            let name = given ?? "LH2GPX \(recording.first?.formatted(date: .abbreviated, time: .shortened) ?? "Aufnahme")"
            let data = TrackExporter.export([ExportableTrack(id: recording.id, name: name, points: recording.points)], format: format)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("lh2gpx-aufnahme-\(recording.id.uuidString.prefix(8).lowercased()).\(format.fileExtension)")
            do { try data.write(to: url, options: .atomic); return url } catch { return nil }
        }.value
    }

    func dropOutboxItem(_ item: SyncOutgoing) {
        guard let store else { return }
        _ = try? store.removeOutboxItem(item)
        state = store.state
        revision += 1
    }

    private func enqueue(_ item: SyncOutgoing) {
        guard let store else { return }
        do { try store.enqueue(item) }
        catch { message = "Änderung konnte nicht gespeichert werden."; return }
        state = store.state
        revision += 1
        Task { await sync() }
    }

    // MARK: - Photos (downscaled <= 1600 px, EXIF time & GPS extracted)

    struct PhotoUploadResult {
        let saved: Bool
        let hasLocation: Bool
        let note: String
    }

    func addPhoto(
        image: UIImage,
        rawData: Data? = nil,
        fallbackPoint: GPSPoint? = nil,
        name: String? = nil,
        useCurrentLocationFallback: Bool = true
    ) async -> PhotoUploadResult {
        guard let store else { return PhotoUploadResult(saved: false, hasLocation: false, note: "Speicher nicht bereit.") }

        let actID = beginActivity(
            title: "Foto verarbeiten & senden",
            icon: "photo.badge.arrow.down",
            steps: ["EXIF & GPS", "Skalieren", "Senden"],
            phaseTitle: "EXIF-Zeit & GPS-Ort prüfen",
            detail: "Lese Bildmetadaten und Aufnahmeort aus …",
            fraction: 0.15
        )

        let exif = rawData.flatMap(Self.extractEXIF)
        let taken = exif?.taken ?? Date()
        var lat = exif?.lat
        var lon = exif?.lon

        if (lat == nil || lon == nil) && useCurrentLocationFallback {
            if let recent = fallbackPoint, abs(Date().timeIntervalSince(recent.recordedAt)) <= 120 {
                lat = recent.latitude
                lon = recent.longitude
            } else if let here = await currentLocation() {
                lat = here.coordinate.latitude
                lon = here.coordinate.longitude
            }
        }

        let located = lat != nil && lon != nil
        updateActivity(actID, step: 1, fraction: 0.45, phaseTitle: "Bild auf 1600 px optimieren",
                       detail: "Verkleinere Foto und komprimiere als JPEG …",
                       metrics: [
                        ActivityProgress.Metric("Aufnahmeort", located ? "GPS erkannt" : "Ohne GPS"),
                        ActivityProgress.Metric("Original", "\(Int(image.size.width))×\(Int(image.size.height)) px")
                       ])

        let jpeg: Data? = await Task.detached(priority: .userInitiated) {
            let resized = Self.downscale(image, maxDimension: 1600)
            return resized.jpegData(compressionQuality: 0.85)
        }.value
        guard let jpeg else {
            finishActivity(actID, succeeded: false, phaseTitle: "Verarbeitung fehlgeschlagen",
                           detail: "Bild konnte nicht als JPEG kodiert werden.", autoHideSeconds: 6)
            return PhotoUploadResult(saved: false, hasLocation: false, note: "Bild konnte nicht verarbeitet werden.")
        }
        let cleanName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            _ = try store.addPhoto(jpeg, taken: taken, lat: lat, lon: lon, name: cleanName?.isEmpty == true ? nil : cleanName)
            state = store.state
            revision += 1
            if paired {
                updateActivity(actID, step: 2, fraction: 0.75, phaseTitle: "An Server übertragen",
                               detail: "Foto (\(ActivityProgress.formatBytes(Int64(jpeg.count)))) wird synchronisiert …",
                               metrics: [
                                ActivityProgress.Metric("Größe", ActivityProgress.formatBytes(Int64(jpeg.count))),
                                ActivityProgress.Metric("Aufnahmeort", located ? "GPS vorhanden" : "Ohne GPS")
                               ])
                let wasRunning = running
                await sync()
                if wasRunning {
                    finishActivity(actID, succeeded: true, phaseTitle: "In Sync-Warteschlange",
                                   detail: "Foto wird unmittelbar nach dem laufenden Abgleich hochgeladen.", autoHideSeconds: 4)
                }
            } else {
                finishActivity(actID, succeeded: true, phaseTitle: "Lokal vorgemerkt",
                               detail: "Verbinde dein Webkonto, um das Foto zu übertragen.", autoHideSeconds: 5)
            }
            return PhotoUploadResult(
                saved: true,
                hasLocation: located,
                note: located ? "Foto mit Aufnahmeort in Sync-Warteschlange." : "Foto ohne GPS-Ort gespeichert."
            )
        } catch {
            finishActivity(actID, succeeded: false, phaseTitle: "Speichern fehlgeschlagen",
                           detail: error.localizedDescription, autoHideSeconds: 7)
            return PhotoUploadResult(saved: false, hasLocation: false, note: error.localizedDescription)
        }
    }

    /// Photos chosen from the library: smaller, without their own metadata, with time and place. Returns how many worked.
    func takeOver(_ photos: [PhotoCandidate], progress: @escaping (Int) -> Void) async -> Int {
        guard let store else { return 0 }
        var saved = 0
        for (index, photo) in photos.enumerated() {
            if Task.isCancelled { break }
            if let image = await PhotoLibrary.image(photo.id, size: CGSize(width: 1600, height: 1600), quick: false) {
                let done = await Task.detached(priority: .userInitiated) { () -> Bool in
                    guard let jpeg = Self.downscale(image, maxDimension: 1600).jpegData(compressionQuality: 0.85) else { return false }
                    return (try? store.addPhoto(jpeg, taken: photo.taken, lat: photo.lat, lon: photo.lon)) != nil
                }.value
                if done { saved += 1 }
            }
            progress(index + 1)
        }
        guard self.store === store else { return saved }
        state = store.state
        revision += 1
        if saved > 0, paired { Task { await sync() } }
        return saved
    }

    nonisolated private static func downscale(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(1.0, maxDimension / max(size.width, size.height))
        let target = CGSize(width: max(1, (size.width * scale).rounded()),
                            height: max(1, (size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private struct EXIFMeta { let taken: Date?; let lat: Double?; let lon: Double? }

    private static func extractEXIF(_ data: Data) -> EXIFMeta? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        var taken: Date?
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let raw = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String) {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy:MM:dd HH:mm:ss"
            if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String,
               let tz = Self.parseOffset(offset) {
                df.timeZone = tz
            } else {
                df.timeZone = TimeZone.current
            }
            taken = df.date(from: raw)
        }
        var lat: Double?, lon: Double?
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let rawLat = gps[kCGImagePropertyGPSLatitude] as? Double,
           let rawLon = gps[kCGImagePropertyGPSLongitude] as? Double {
            let latRef = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() ?? "N"
            let lonRef = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() ?? "E"
            let signedLat = latRef == "S" ? -abs(rawLat) : abs(rawLat)
            let signedLon = lonRef == "W" ? -abs(rawLon) : abs(rawLon)
            if (-90...90).contains(signedLat), (-180...180).contains(signedLon) {
                lat = signedLat
                lon = signedLon
            }
        }
        return EXIFMeta(taken: taken, lat: lat, lon: lon)
    }

    private static func parseOffset(_ text: String) -> TimeZone? {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard s.count == 6, let sign = s.first, (sign == "+" || sign == "-"),
              let h = Int(s.dropFirst().prefix(2)), let m = Int(s.suffix(2)) else { return nil }
        let secs = (h * 3600 + m * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: secs)
    }

    // MARK: - Import & Export (server stays source of truth)

    struct ImportOutcome {
        var tracks = 0, points = 0
        /// The same file was imported before.
        var repeated = 0
        /// Without times: kept as planned tours.
        var tours: [FollowRoute] = []

        static func + (a: ImportOutcome, b: ImportOutcome) -> ImportOutcome {
            ImportOutcome(tracks: a.tracks + b.tracks, points: a.points + b.points, repeated: a.repeated + b.repeated, tours: a.tours + b.tours)
        }

        /// What did not become a track, in short sentences.
        var extras: [String] {
            [repeated == 0 ? nil : repeated == 1 ? "1 Strecke war schon da." : "\(repeated) Strecken waren schon da.",
             tours.isEmpty ? nil : (tours.count == 1 ? "1 geplante Tour" : "\(tours.count) geplante Touren") + " ohne Uhrzeit. Du findest sie auf der Karte unter „Strecken“."].compactMap { $0 }
        }
    }

    func importFile(url: URL) async -> Result<ImportOutcome, Error> {
        guard let store else { return .failure(ImportError.parseFailed("Lokaler Speicher nicht bereit.")) }
        let fileName = url.lastPathComponent
        let actID = beginActivity(
            title: "Import · \(fileName)",
            icon: "square.and.arrow.down",
            steps: ["Lesen", "Parsen", "Aufteilen", "Server-Sync"],
            phaseTitle: "Datei einlesen",
            detail: "Öffne \(fileName) …",
            fraction: 0.1
        )
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let sizeText = ActivityProgress.formatBytes(Int64(data.count))
            updateActivity(actID, step: 1, fraction: 0.3, phaseTitle: "GPS-Daten parsen & prüfen",
                           detail: "Analysiere \(fileName) (\(sizeText)) …",
                           metrics: [ActivityProgress.Metric("Dateigröße", sizeText)])
            let found = try await Task.detached(priority: .userInitiated) {
                try TrackImporter.parse(data: data, filename: fileName)
            }.value
            let tracks = found.filter { !$0.planned }
            var outcome = ImportOutcome(tours: found.filter(\.planned).compactMap { tour in FollowRoute(name: tour.name, places: tour.fixes.map { ($0.lat, $0.lon) }) })
            guard !tracks.isEmpty || !outcome.tours.isEmpty else { throw ImportError.emptyFile }
            if !outcome.tours.isEmpty { TourShelf.shared.add(outcome.tours) }
            updateActivity(actID, step: 2, fraction: 0.6, phaseTitle: "In Sync-Pakete aufteilen",
                           detail: "Bereite \(tracks.count) Strecken vor …")
            // Names that only repeat the file or the format say nothing.
            let plain = (fileName as NSString).deletingPathExtension
            let result = try await Task.detached(priority: .userInitiated) {
                try store.importTracks(tracks.map { ($0.name == plain || $0.name.hasPrefix("LH2GPX ") ? nil : $0.name, $0.fixes) })
            }.value
            let totalPoints = result.points
            outcome.tracks = tracks.count - result.repeated
            outcome.points = totalPoints
            outcome.repeated = result.repeated
            guard totalPoints > 0 else {
                finishActivity(actID, succeeded: true, phaseTitle: outcome.tours.isEmpty ? "Schon vorhanden" : "Tour gemerkt",
                               detail: outcome.extras.joined(separator: " "), autoHideSeconds: 6)
                return .success(outcome)
            }
            state = store.state
            revision += 1
            if paired {
                updateActivity(actID, step: 3, fraction: 0.8, phaseTitle: "An Server übertragen",
                               detail: "\(outcome.tracks) Strecken mit \(totalPoints.formatted()) Punkten werden synchronisiert …",
                               metrics: [
                                ActivityProgress.Metric("Strecken", "\(outcome.tracks)"),
                                ActivityProgress.Metric("Punkte", totalPoints.formatted()),
                                ActivityProgress.Metric("Dateigröße", sizeText)
                               ])
                let wasRunning = running
                await sync(manual: true)
                if wasRunning {
                    finishActivity(actID, succeeded: true, phaseTitle: "In Sync-Warteschlange",
                                   detail: "Import wird direkt nach dem laufenden Abgleich übertragen.", autoHideSeconds: 4)
                }
            } else {
                finishActivity(actID, succeeded: true, phaseTitle: "Lokal vorgemerkt",
                               detail: "Verbinde dein Webkonto, um die Strecken hochzuladen.", autoHideSeconds: 5)
            }
            return .success(outcome)
        } catch {
            finishActivity(actID, succeeded: false, phaseTitle: "Import fehlgeschlagen",
                           detail: error.localizedDescription, autoHideSeconds: 8)
            return .failure(error)
        }
    }

    func exportTracksAsync(_ trackIDs: [UUID]? = nil, format: ExportFormat) async -> URL? {
        guard let store else { return nil }
        let original = store.state
        guard !running, !original.pendingPrivacyChange else { return nil }
        let ids: [UUID]
        if let trackIDs {
            guard trackIDs.allSatisfy({ original.tracks[$0]?.loaded == true }) else { return nil }
            ids = trackIDs
        } else {
            ids = state.tracks
                .filter(\.value.loaded)
                .sorted { ($0.value.last ?? .distantPast) > ($1.value.last ?? .distantPast) }
                .map(\.key)
        }
        let actID = beginActivity(
            title: "Export (\(format.displayName))",
            icon: "square.and.arrow.up",
            steps: ["Strecken laden", "\(format.displayName) erzeugen", "Bereit"],
            phaseTitle: "Strecken zusammenstellen",
            detail: "Sammle Punkte aus \(ids.count) Strecken …",
            fraction: 0.2,
            metrics: [ActivityProgress.Metric("Strecken", "\(ids.count)"), ActivityProgress.Metric("Format", format.displayName)]
        )
        let labels: [UUID: String] = Dictionary(uniqueKeysWithValues: ids.map { id in
            if let name = state.name(of: id) { return (id, name) }
            let label = state.tracks[id]?.first?.formatted(date: .abbreviated, time: .shortened) ?? id.uuidString.lowercased()
            return (id, "LH2GPX \(label)")
        })
        let loaded: [ExportableTrack] = await Task.detached(priority: .userInitiated) {
            ids.compactMap { id in
                let pts = store.trackPoints(id)
                guard !pts.isEmpty else { return nil }
                return ExportableTrack(id: id, name: labels[id] ?? id.uuidString.lowercased(), points: pts)
            }
        }.value
        guard !loaded.isEmpty else {
            finishActivity(actID, succeeded: false, phaseTitle: "Keine Daten",
                           detail: "Keine geladenen Strecken zum Exportieren vorhanden.", autoHideSeconds: 4)
            return nil
        }
        let pointCount = loaded.reduce(0) { $0 + $1.points.count }
        updateActivity(actID, step: 1, fraction: 0.6, phaseTitle: "\(format.displayName)-Datei erzeugen",
                       detail: "Schreibe \(pointCount.formatted()) Punkte aus \(loaded.count) Strecken …",
                       metrics: [
                        ActivityProgress.Metric("Strecken", "\(loaded.count)"),
                        ActivityProgress.Metric("Punkte", pointCount.formatted())
                       ])
        let payload: Data = await Task.detached(priority: .userInitiated) {
            TrackExporter.export(loaded, format: format)
        }.value
        let latest = store.state
        guard !running, !latest.pendingPrivacyChange, latest.cursor == original.cursor, latest.zones == original.zones,
              ids.allSatisfy({ latest.tracks[$0]?.loaded == true }) else {
            finishActivity(actID, succeeded: false, phaseTitle: "Daten geändert",
                           detail: "Bitte nach dem Abgleich erneut exportieren.", autoHideSeconds: 4)
            return nil
        }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd-HHmm"
        let name = loaded.count == 1
            ? "lh2gpx-strecke-\(df.string(from: loaded[0].points[0].time)).\(format.fileExtension)"
            : "lh2gpx-export-\(df.string(from: Date())).\(format.fileExtension)"
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try payload.write(to: out, options: .atomic)
            finishActivity(actID, succeeded: true, phaseTitle: "Export bereit",
                           detail: "\(name) ist fertig zum Teilen.",
                           metrics: [
                            ActivityProgress.Metric("Größe", ActivityProgress.formatBytes(Int64(payload.count))),
                            ActivityProgress.Metric("Strecken", "\(loaded.count)"),
                            ActivityProgress.Metric("Punkte", pointCount.formatted())
                           ],
                           autoHideSeconds: 4)
            return out
        } catch {
            finishActivity(actID, succeeded: false, phaseTitle: "Export fehlgeschlagen",
                           detail: error.localizedDescription, autoHideSeconds: 6)
            return nil
        }
    }

    // MARK: - Photos view helpers

    struct GalleryPhoto: Identifiable {
        let id: UUID
        let serverID: UUID?
        let taken: Date?
        let name: String?
        let lat: Double?
        let lon: Double?
        let file: URL
        let pendingUpload: Bool
    }

    private var photoList: (revision: Int, photos: [GalleryPhoto])?

    /// Checks files for each photo, so once per change is enough; views ask for it on every drawing.
    var allPhotos: [GalleryPhoto] {
        if let photoList, photoList.revision == revision { return photoList.photos }
        let photos = collectPhotos()
        photoList = (revision, photos)
        return photos
    }

    private func collectPhotos() -> [GalleryPhoto] {
        guard let store else { return [] }
        var out: [GalleryPhoto] = state.photos.map { id, p in
            let file = p.loaded ? store.existingPhotoFile(id)
                : (p.client.map(store.existingOutgoingFile) ?? store.existingPhotoFile(id))
            return GalleryPhoto(id: id, serverID: id, taken: p.taken, name: p.name,
                                lat: p.lat, lon: p.lon, file: file, pendingUpload: false)
        }
        for case .photo(let client, let taken, let lat, let lon, let name) in state.outbox {
            out.append(GalleryPhoto(id: client, serverID: nil, taken: taken, name: name,
                                    lat: lat, lon: lon, file: store.existingOutgoingFile(client), pendingUpload: true))
        }
        return out.sorted { ($0.taken ?? .distantPast) > ($1.taken ?? .distantPast) }
    }

    var mapPhotos: [GalleryPhoto] {
        allPhotos.filter { $0.lat != nil && $0.lon != nil }
    }

    // MARK: - On-demand single location

    func currentLocation() async -> CLLocation? {
        guard locationWait == nil else { return nil }
        let status = locator.authorizationStatus
        if status == .denied || status == .restricted { return nil }
        return await withCheckedContinuation { continuation in
            locationWait = continuation
            locator.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
            if status == .notDetermined {
                waitingForAuth = true
                locator.requestWhenInUseAuthorization()
            } else {
                locator.requestLocation()
            }
            locationTimeoutTask?.cancel()
            locationTimeoutTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard !Task.isCancelled else { return }
                self.finishLocation(nil)
            }
        }
    }

    private func finishLocation(_ location: CLLocation?) {
        locationTimeoutTask?.cancel()
        locationTimeoutTask = nil
        waitingForAuth = false
        locationWait?.resume(returning: location)
        locationWait = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard self.waitingForAuth else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                self.waitingForAuth = false
                self.locator.requestLocation()
            case .denied, .restricted:
                self.finishLocation(nil)
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in
            self.finishLocation(last)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.finishLocation(nil)
        }
    }

    private func loadCachedStats() {
        guard let dir = store?.root.appendingPathComponent("stats"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        var loaded: [Int: [String: JSONValue]] = [:]
        for file in files where file.pathExtension == "json" {
            if let year = Int(file.deletingPathExtension().lastPathComponent),
               let data = try? Data(contentsOf: file),
               let obj = try? JSONDecoder().decode([String: JSONValue].self, from: data) {
                loaded[year] = obj
            }
        }
        statsByYear = loaded
    }
}
