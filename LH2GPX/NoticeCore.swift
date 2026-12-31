import Foundation

// Notices shared by website and devices (docs/SYNC-API.md, "Gemeinsame Mitteilungen"). Tested on Linux.

struct SyncNotice: Codable, Equatable, Identifiable, Sendable {
    /// The same on every device and on the server, for example "memory:2026-12-31".
    var key: String
    var title: String
    var body = ""
    var link = ""
    var due: Date
    var read = false
    var dismissed = false

    var id: String { key }
    var kind: String { String(key.prefix { $0 != ":" }) }
    /// These signal only on the device that made them.
    var ownDeviceOnly: Bool { kind == "recording" || kind == "autostart" }

    private struct Row: Decodable {
        let key, title: String
        let body, link, due: String?
        let read, dismissed: Bool?
    }
    private struct Maybe: Decodable {
        let row: Row?
        init(from decoder: Decoder) throws { row = try? Row(from: decoder) }
    }
    private struct Answer: Decodable { let notices: [Maybe] }

    static func list(_ data: Data) throws -> [SyncNotice] {
        try JSONDecoder().decode(Answer.self, from: data).notices.compactMap { entry in
            guard let row = entry.row, let due = row.due.flatMap(SyncAPI.date) else { return nil }
            return SyncNotice(key: row.key, title: row.title, body: row.body ?? "", link: row.link ?? "", due: due,
                              read: row.read ?? false || row.dismissed ?? false, dismissed: row.dismissed ?? false)
        }
    }
}

/// The list on this phone. Read and dismissed are never taken back.
struct NoticeBook: Codable, Equatable, Sendable {
    private(set) var items: [String: SyncNotice] = [:]
    /// Not confirmed by the server yet.
    private var waiting: Set<String> = []
    /// Worked out on this phone; the server does not know them.
    private var planned: Set<String> = []
    /// A signal was shown or is planned with iOS. The value is the time.
    private var signalled: [String: Date] = [:]
    private var exchanged: Date?
    static let serverAhead: TimeInterval = 7 * 86400

    func visible(at now: Date) -> [SyncNotice] {
        items.values.filter { !$0.dismissed && $0.due <= now }.sorted { $0.due > $1.due || $0.due == $1.due && $0.key < $1.key }
    }
    func unread(at now: Date) -> Int { items.values.reduce(0) { $0 + (!$1.read && !$1.dismissed && $1.due <= now ? 1 : 0) } }

    /// A notice made on this phone. An existing one with the same key stays as it is.
    mutating func add(_ notice: SyncNotice) {
        guard items[notice.key] == nil else { return }
        items[notice.key] = notice
        waiting.insert(notice.key)
    }

    mutating func mark(_ key: String, read: Bool = false, dismissed: Bool = false) {
        guard var item = items[key] else { return }
        let before = item
        if read || dismissed { item.read = true }
        if dismissed { item.dismissed = true }
        guard item != before else { return }
        items[key] = item
        waiting.insert(key)
        planned.remove(key)
    }

    /// What the server has to learn, at most 50 at a time.
    func package(at now: Date = .distantPast) -> [SyncNotice] {
        let shown = planned.filter { (items[$0]?.due ?? .distantFuture) <= now }
        return waiting.union(shown).sorted().prefix(50).compactMap { items[$0] }
    }

    /// Takes over the list of the server after `sent` was delivered.
    mutating func merge(_ list: [SyncNotice], sent: [SyncNotice], at now: Date) {
        for notice in sent where items[notice.key] == notice {
            waiting.remove(notice.key)
            planned.remove(notice.key)
        }
        var next: [String: SyncNotice] = [:]
        for notice in list {
            var notice = notice
            if let own = items[notice.key] {
                notice.read = notice.read || own.read
                notice.dismissed = notice.dismissed || own.dismissed
            }
            next[notice.key] = notice
            planned.remove(notice.key)
        }
        for key in waiting.union(planned) where next[key] == nil { next[key] = items[key] }
        items = next
        exchanged = now
        signalled = signalled.filter { items[$0.key] != nil || $0.value > now.addingTimeInterval(-2 * 86400) }
    }

    /// Look-backs worked out on the phone, for the time without a connection.
    mutating func plan(_ notices: [LookBack.Notice], at now: Date) {
        for key in planned where (items[key]?.due ?? .distantPast) > now {
            planned.remove(key)
            items[key] = nil
        }
        for notice in notices where items[notice.key] == nil {
            // The server has looked at these days already and found nothing or was told not to.
            if notice.key.hasPrefix("memory:"), let exchanged, notice.due < exchanged.addingTimeInterval(Self.serverAhead) { continue }
            items[notice.key] = SyncNotice(key: notice.key, title: notice.title, body: notice.body, link: notice.link, due: notice.due)
            planned.insert(notice.key)
        }
    }

    /// Every notice signals once per phone: at once if it is due since yesterday at the longest, otherwise planned with iOS.
    mutating func signals(at now: Date, own: Set<String> = []) -> (now: [SyncNotice], later: [SyncNotice]) {
        var due: [SyncNotice] = [], later: [SyncNotice] = []
        for notice in items.values.sorted(by: { $0.due < $1.due }) where !notice.read && !notice.dismissed {
            if notice.ownDeviceOnly && !own.contains(notice.key) { continue }
            if notice.due > now {
                later.append(notice)
                signalled[notice.key] = notice.due
            } else if signalled[notice.key] == nil, now.timeIntervalSince(notice.due) <= 86400 {
                due.append(notice)
                signalled[notice.key] = now
            }
        }
        return (due, later)
    }
}
