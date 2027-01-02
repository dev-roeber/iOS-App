import Combine
import Foundation
import MapKit
import UIKit
import UserNotifications

/// Local notifications of iOS: showing, planning and removing.
enum NoticeSignals {
    static let shared = "lh2gpx.shared", departure = "lh2gpx.departure", start = "start", forgotten = "lh2gpx.forgotten", stop = "stop"

    static func register() {
        UNUserNotificationCenter.current().setNotificationCategories([
            // Swiping away counts as dismissed on every device.
            UNNotificationCategory(identifier: shared, actions: [], intentIdentifiers: [], options: .customDismissAction),
            UNNotificationCategory(identifier: departure, actions: [
                UNNotificationAction(identifier: start, title: "Aufnahme starten", options: .foreground)
            ], intentIdentifiers: []),
            // Without opening the app.
            UNNotificationCategory(identifier: forgotten, actions: [
                UNNotificationAction(identifier: stop, title: "Beenden", options: .destructive)
            ], intentIdentifiers: [])
        ])
    }

    static func request(_ notice: SyncNotice, at now: Date) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.categoryIdentifier = shared
        content.userInfo = ["notice": notice.key]
        let wait = notice.due.timeIntervalSince(now)
        return UNNotificationRequest(identifier: notice.key, content: content,
                                     trigger: wait > 1 ? UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false) : nil)
    }

    static func askToStop() {
        let content = UNMutableNotificationContent()
        content.title = "Läuft die Aufnahme noch?"
        content.body = "Seit 60 Min. am selben Ort."
        content.sound = .default
        content.categoryIdentifier = forgotten
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: forgotten, content: content, trigger: nil))
    }

    static func withdrawStopQuestion() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [forgotten])
    }

    static func askToRecord(_ mode: TravelMode) {
        let content = UNMutableNotificationContent()
        content.title = "Bist du unterwegs?"
        content.body = "Erkannt: \(LHFormat.modeName(mode.rawValue)). Tippe, um die Aufnahme zu starten."
        content.sound = .default
        content.categoryIdentifier = departure
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: departure, content: content, trigger: nil))
    }
}

/// The list of notices that website and devices share, and the look-backs of this phone.
@MainActor
final class NoticeCenter: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    enum Target: Identifiable, Equatable {
        case list, day(Date), month(Date), log(UUID)
        var id: String {
            switch self {
            case .list: return "list"
            case .day(let d): return "day \(d.timeIntervalSince1970)"
            case .month(let d): return "month \(d.timeIntervalSince1970)"
            case .log(let id): return id.uuidString
            }
        }
    }
    @Published private(set) var visible: [SyncNotice] = []
    @Published private(set) var unread = 0
    @Published private(set) var memories: [LookBack.Memory] = []
    /// Opened from a notification.
    @Published var target: Target?
    /// The map shows this area next.
    @Published var place: MKMapRect?

    private let model: TrackerModel
    private let sync: SyncModel
    private let days = DayBook()
    private var book = NoticeBook()
    private var watching: Set<AnyCancellable> = []
    private var work: Task<Void, Never>?
    private var folder: URL?

    init(model: TrackerModel, sync: SyncModel) {
        self.model = model
        self.sync = sync
        super.init()
        NoticeSignals.register()
        UNUserNotificationCenter.current().delegate = self
        load()
        model.onNotice = { [weak self] notice, signal in self?.add(notice, signal: signal) }
        model.onDiscard = { [weak self] id in self?.mark(["autostart:\(id.uuidString.lowercased())"], dismissed: true) }
        sync.noticePackage = { [weak self] in self?.book.package(at: Date()) ?? [] }
        sync.noticesReceived = { [weak self] list, sent in
            guard let self else { return }
            self.book.merge(list, sent: sent, at: Date())
            self.changed()
        }
        sync.$revision.removeDuplicates().map { _ in }
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { [weak self] in Task { @MainActor in self?.refresh() } }
            .store(in: &watching)
    }

    // MARK: Switches, the same for the whole account

    func enabled(_ kind: String) -> Bool {
        let key = "notice_\(kind)"
        if sync.paired { return sync.state.settings[key] != .bool(false) }
        return UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    func enable(_ kind: String, _ on: Bool) {
        let key = "notice_\(kind)"
        UserDefaults.standard.set(on, forKey: key)
        if sync.paired { sync.setSetting(key, .bool(on)) }
        objectWillChange.send()
        refresh()
    }

    // MARK: The list

    /// The list belongs to the account, so it lies in the folder of the account.
    private func load() {
        guard folder != sync.store?.root else { return }
        folder = sync.store?.root
        book = NoticeBook()
        if let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("notices.json")),
           let saved = try? JSONDecoder().decode(NoticeBook.self, from: data) { book = saved }
        show()
    }

    private func show() {
        let now = Date()
        visible = book.visible(at: now)
        unread = book.unread(at: now)
    }

    private func changed(own: Set<String> = []) {
        let now = Date()
        let plan = book.signals(at: now, own: own)
        if let folder { try? JSONEncoder().encode(book).write(to: folder.appendingPathComponent("notices.json"), options: .atomic) }
        show()
        let center = UNUserNotificationCenter.current()
        let open = Set(book.items.values.filter { !$0.read && !$0.dismissed }.map(\.key))
        let later = Set(plan.later.map(\.key))
        Task {
            let pending = await center.pendingNotificationRequests().filter { $0.content.categoryIdentifier == NoticeSignals.shared }
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { !later.contains($0) })
            let delivered = await center.deliveredNotifications().map(\.request).filter { $0.content.categoryIdentifier == NoticeSignals.shared }
            center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.identifier).filter { !open.contains($0) })
            for notice in plan.now + plan.later { try? await center.add(NoticeSignals.request(notice, at: now)) }
        }
    }

    private func add(_ notice: SyncNotice, signal: Bool) {
        load()
        book.add(notice)
        changed(own: signal ? [notice.key] : [])
    }

    func mark(_ keys: [String], dismissed: Bool = false) {
        guard !keys.isEmpty else { return }
        for key in keys { book.mark(key, read: true, dismissed: dismissed) }
        changed()
        // Small and quick; the other devices should know soon.
        Task { await sync.exchangeNotices() }
    }

    func open(_ notice: SyncNotice) {
        mark([notice.key])
        target = Self.target(of: notice.link) ?? .list
    }

    static func target(of link: String) -> Target? {
        let parts = link.split(separator: "=", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "day": return LocalStats.day(parts[1], calendar: .current).map { .day($0) }
        case "month": return LocalStats.day(parts[1] + "-01", calendar: .current).map { .month($0) }
        case "track": return UUID(uuidString: parts[1]).map { .log($0) }
        default: return nil
        }
    }

    // MARK: Look-backs

    private func first(in store: SyncStore) async -> Date? {
        await Task.detached(priority: .utility) {
            (store.state.tracks.values.compactMap(\.first) + store.localRecordings().compactMap(\.first)).min()
        }.value
    }

    /// After every sync, at launch and when the app comes to the front.
    func refresh() {
        load()
        work?.cancel()
        work = Task {
            guard let store = sync.store else { return }
            let calendar = Calendar.current, now = Date()
            let first = await first(in: store)
            let result = await days.days(from: store, in: LookBack.ranges(now: now, first: first, calendar: calendar),
                                         excluding: model.recordingID, calendar: calendar)
            guard !Task.isCancelled, sync.store === store else { return }
            memories = LookBack.memories(on: now, first: first, in: result.days, calendar: calendar)
            let miles = sync.usesMiles
            book.plan(LookBack.plan(now: now, first: first, days: result.days, memories: enabled("memory"), months: enabled("month"),
                                    calendar: calendar, distance: { LHFormat.distance($0, miles: miles) },
                                    duration: { LHFormat.duration($0) }), at: now)
            changed()
        }
    }

    func memories(on day: Date) async -> [LookBack.Memory] {
        guard let store = sync.store else { return [] }
        let calendar = Calendar.current
        let first = await first(in: store)
        let ranges = LookBack.anniversaries(of: day, first: first, calendar: calendar).compactMap { calendar.dateInterval(of: .day, for: $0.0) }
        let result = await days.days(from: store, in: ranges, calendar: calendar)
        return LookBack.memories(on: day, first: first, in: result.days, calendar: calendar)
    }

    func month(_ day: Date) async -> (report: LookBack.Month?, days: [Date: DayBook.Sum]) {
        guard let store = sync.store else { return (nil, [:]) }
        let calendar = Calendar.current
        let ranges = [DateComponents(), DateComponents(month: -1), DateComponents(year: -1)].compactMap {
            calendar.date(byAdding: $0, to: day).flatMap { calendar.dateInterval(of: .month, for: $0) }
        }
        let result = await days.days(from: store, in: ranges, excluding: model.recordingID, calendar: calendar)
        return (LookBack.month(containing: day, in: result.days, calendar: calendar), result.days)
    }

    /// Days with their distance; `missing` tracks of the account are not on the phone yet.
    func days(in range: DateInterval) async -> DayBook.Result {
        guard let store = sync.store else { return DayBook.Result() }
        return await days.days(from: store, in: [range], excluding: model.recordingID)
    }

    /// This week and this month, with the running recording.
    func goalSums(now: Date = Date()) async -> (week: Double, month: Double) {
        let calendar = Calendar.current
        guard let store = sync.store, let week = Goals.weekInterval(now, calendar: calendar),
              let month = calendar.dateInterval(of: .month, for: now) else { return (0, 0) }
        let result = await days.days(from: store, in: [week, month], excluding: model.recordingID)
        let running = model.tracking ? model.sessionDistanceMetres : 0
        return (Goals.sum(result.days, in: week) + running, Goals.sum(result.days, in: month) + running)
    }

    func day(_ day: Date) async -> (sum: DayBook.Sum?, lines: [[TrackPoint]]) {
        guard let store = sync.store, let range = Calendar.current.dateInterval(of: .day, for: day) else { return (nil, []) }
        async let sums = days.days(from: store, in: [range])
        async let lines = days.lines(of: range, from: store)
        return (await sums.days[range.start], await lines)
    }

    // MARK: UNUserNotificationCenterDelegate

    // With completion handlers on purpose: Swift ends the async forms on a background thread, and UIKit then stops the app
    // ("_performBlockAfterCATransactionCommitSynchronizes", crash after tapping a notification up to version 2.2, build 377).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.show() }
            completionHandler([.banner, .list, .sound])
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["notice"] as? String
        let category = response.notification.request.content.categoryIdentifier
        let action = response.actionIdentifier
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.answer(key: key, category: category, action: action) }
            completionHandler()
        }
    }

    private func answer(key: String?, category: String, action: String) {
        if category == NoticeSignals.departure {
            if action != UNNotificationDismissActionIdentifier, !model.tracking { model.start() }
            return
        }
        if category == NoticeSignals.forgotten {
            if action == NoticeSignals.stop { model.stop() }
            return
        }
        guard let key else { return }
        load()
        if action == UNNotificationDismissActionIdentifier { mark([key], dismissed: true); return }
        if let notice = book.items[key] { open(notice) } else { target = .list }
    }
}
