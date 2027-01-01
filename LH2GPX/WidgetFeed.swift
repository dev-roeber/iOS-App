import Foundation

/// Adds up what the widgets show. Finished tracks do not change, so each is read only once.
actor WidgetFeed {
    private struct Entry { let points: Int; let days: [Date: Double] }
    private var known: [UUID: Entry] = [:]
    private var latest: (id: UUID, points: Int, route: WidgetSnapshot.Route)?

    func collect(from store: SyncStore, excluding running: UUID?, since: Date? = nil, now: Date = Date(),
                 calendar: Calendar = .current) -> (days: [WidgetSnapshot.Day], latest: WidgetSnapshot.Route?) {
        let state = store.state
        let cutoff = calendar.date(byAdding: .day, value: -WidgetSnapshot.keptDays, to: calendar.startOfDay(for: now)) ?? now
        // A track that is still being uploaded exists twice; the copy on the phone is the complete one.
        let local = store.localRecordings().filter { $0.id != running }
        let localIDs = Set(local.map(\.id))
        let remote = state.tracks.filter { _, track in
            // Points of the running recording that were sent live come back as a track of the server.
            if let since, let first = track.first, first >= since.addingTimeInterval(-60) { return false }
            return track.loaded && (track.client.map { !localIDs.contains($0) && $0 != running } ?? true)
        }

        var days: [Date: Double] = [:]
        var kept: [UUID: Entry] = [:]
        func add(_ id: UUID, count: Int, last: Date?, points: () -> [TrackPoint]) {
            guard let last, last >= cutoff else { return }
            let entry: Entry
            if let old = known[id], old.points == count { entry = old } else {
                var sums: [Date: Double] = [:]
                for section in Dictionary(grouping: points(), by: { calendar.startOfDay(for: $0.time) }) {
                    sums[section.key] = TrackAnalytics.summarize(section.value).distanceMetres
                }
                entry = Entry(points: count, days: sums)
            }
            kept[id] = entry
            days.merge(entry.days, uniquingKeysWith: +)
        }
        for (id, track) in remote {
            add(id, count: track.points, last: track.last) { store.points(id).compactMap(TrackPoint.init) }
        }
        for recording in local {
            add(recording.id, count: recording.points.count, last: recording.last) { recording.points }
        }
        known = kept

        let newestRemote = remote.max { ($0.value.last ?? .distantPast) < ($1.value.last ?? .distantPast) }
        let newestLocal = local.max { ($0.last ?? .distantPast) < ($1.last ?? .distantPast) }
        if let newestLocal, (newestLocal.last ?? .distantPast) >= (newestRemote?.value.last ?? .distantPast) {
            remember(newestLocal.id, newestLocal.points.count) { newestLocal.points }
        } else if let newestRemote {
            remember(newestRemote.key, newestRemote.value.points) { store.points(newestRemote.key).compactMap(TrackPoint.init) }
        } else {
            latest = nil
        }
        return (days.filter { $0.key >= cutoff && $0.value > 0 }.map { .init(start: $0.key, metres: $0.value) }
            .sorted { $0.start < $1.start }, latest?.route)
    }

    private func remember(_ id: UUID, _ count: Int, points: () -> [TrackPoint]) {
        if latest?.id == id, latest?.points == count { return }
        let list = points()
        guard let start = list.first?.time else { return }
        let sum = TrackAnalytics.summarize(list)
        latest = (id, count, .init(start: start, seconds: sum.durationSeconds, metres: sum.distanceMetres,
                                   ascent: sum.ascentMetres, shape: RouteShape.make(list.map { ($0.lat, $0.lon) })))
    }
}

extension WidgetSnapshot {
    /// `stats` are the answers of the server per year, 0 for all years.
    static func year(_ year: Int, from stats: [Int: [String: JSONValue]]) -> (Year?, total: Double?) {
        func number(_ value: JSONValue?) -> Double? { if case .number(let n)? = value { return n }; return nil }
        let total = number(stats[0]?["metres"])
        guard let data = stats[year], let metres = number(data["metres"]) else { return (nil, total) }
        var months: [Double] = []
        if case .array(let list)? = data["months"] { months = list.prefix(12).map { number($0) ?? 0 } }
        return (Year(year: year, metres: metres, months: months, activeDays: Int(number(data["active_days"]) ?? 0),
                     streak: Int(number(data["current_streak"]) ?? 0)), total)
    }
}
