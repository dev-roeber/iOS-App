import Foundation
import os
import SwiftData
import LH2GPXCore

/// Only immutable results leave the reading context. No Day, Track or Visit
/// instances and no decoded GPS paths are retained by the dashboard.
nonisolated struct StatsModel: Sendable {
    let years: [Int]
    let dayCount: Int
    let totalMeters: Double
    let averageMeters: Double
    let detailsReady: Bool
    let rawTotalMeters: Double
    let excludedTracks: Int
    let unverifiedTracks: Int
    let duplicateTracks: Int
    let duplicateDays: Int
    let unresolvedDays: Int
    let trackCount: Int
    let pointCount: Int
    let historyMonths: [StatsRollup.HistoryMonth]
    let visitCount: Int
    let longestDay: StatsRollup.Row?
    let longestID: PersistentIdentifier?
    let longestTrack: (distanceMeters: Double, name: String)?
    let weekdays: [StatsRollup.WeekdayValue]
    let activities: [StatsRollup.ActivityValue]
    let places: [StatsRollup.PlaceValue]
    let streaks: (longest: Int, current: Int)
    let currentYear: Int
    let thisYear: [StatsRollup.CumulativeValue]
    let lastYear: [StatsRollup.CumulativeValue]
    let previousMeters: Double
    let warmest: Double?
    let coldest: Double?

    /// One calendar day, represented by immutable scalar data only. Track blobs
    /// are compared on metadata collisions, not decoded during the scan.
    struct CachedTotals: Codable, Sendable {
        let version: Int
        let date: Date
        let timeZone: String
        let dayCount: Int
        let meters: Double
        let tracks: Int
        let visits: Int
        let points: Int
        static var url: URL { URL.cachesDirectory.appending(path:"stats-preview-v1.json") }
        static func read() -> Self? {
            guard !AppSettings.uiTestMode, let data = try? Data(contentsOf:url), data.count < 4096,
                  let value = try? JSONDecoder().decode(Self.self,from:data),
                  value.version == 1, value.timeZone == TimeZone.current.identifier,
                  value.date > .now.addingTimeInterval(-86400), value.date <= .now,
                  value.meters.isFinite, value.meters >= 0, value.dayCount > 0,
                  value.tracks >= 0, value.visits >= 0, value.points >= 0 else { return nil }
            return value
        }
        static func store(_ stats: StatsModel) {
            guard !AppSettings.uiTestMode else { return }
            let value = Self(version:1,date:.now,timeZone:TimeZone.current.identifier,
                dayCount:stats.dayCount,meters:stats.totalMeters,tracks:stats.trackCount,
                visits:stats.visitCount,points:stats.pointCount)
            guard let data = try? JSONEncoder().encode(value) else { return }
            try? data.write(to:url,options:[.atomic,.completeFileProtection])
        }
        static func clear() throws {
            guard !AppSettings.uiTestMode else { return }
            if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) }
        }
    }

    static func checkedDistance(for day: Day) -> Double { CheckedDay([day]).meters }
    static func checkedDistance(for days: [Day]) -> Double {
        Dictionary(grouping:days,by:{Calendar.current.startOfDay(for:$0.date)})
            .values.reduce(0) { $0 + CheckedDay($1).meters }
    }

    @concurrent
    static func checkedSelection(container: ModelContainer, ids: Set<PersistentIdentifier>) async throws -> StatsRollup {
        var rollup = StatsRollup()
        guard !ids.isEmpty else { return rollup }
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<Day>(sortBy:[SortDescriptor(\Day.date)])
        var group:[Day] = []
        var date:Date?
        try context.enumerate(descriptor,batchSize:64) { day in
            try Task.checkCancellation()
            guard ids.contains(day.persistentModelID) else { return }
            let key = Calendar.current.startOfDay(for:day.date)
            if let date, date != key, !group.isEmpty {
                rollup.addDay(date:date,meters:CheckedDay(group).meters)
                group.removeAll()
            }
            date = key; group.append(day)
        }
        if let date, !group.isEmpty { rollup.addDay(date:date,meters:CheckedDay(group).meters) }
        return rollup
    }

    fileprivate nonisolated struct CheckedDay: Sendable {
        let date: Date
        let id: PersistentIdentifier?
        let rawMeters: Double
        var identifiers = Set<PersistentIdentifier>()
        var meters = 0.0
        var excluded = 0, unverified = 0, duplicates = 0, duplicateDays = 0, unresolved = 0
        var tracks = 0, points = 0
        var visits: [String?] = []
        var activities: [String: Double] = [:]
        var longest: (distanceMeters: Double, name: String)?
        var warmest: Double?, coldest: Double?

        private struct TrackKey: Hashable {
            let source: String
            let activity: String?
            let start: Date?
            let end: Date?
            let meters: UInt64
            let count: Int
            init(_ track: Track) {
                source = track.sourceRaw; activity = track.activityType
                start = track.startDate; end = track.endDate
                meters = track.distanceMeters.bitPattern; count = track.pointCount
            }
        }

        init(_ records: [Day], trackFilter: ((Track) -> Bool)? = nil) {
            let first = records[0]
            date = first.date; id = records.count == 1 ? first.persistentModelID : nil
            rawMeters = records.reduce(0) { total, day in
                let value = day.distanceMeters
                return value.isFinite && value >= 0 && (total + value).isFinite ? total + value : total
            }
            duplicateDays = max(0, records.count - 1)
            var unique: [Track] = []
            var byKey: [TrackKey: [Track]] = [:]
            for record in records {
                identifiers.insert(record.persistentModelID)
                if let t = record.temperatureMax, t.isFinite { warmest = max(warmest ?? t, t) }
                if let t = record.temperatureMin, t.isFinite { coldest = min(coldest ?? t, t) }
                for visit in record.visits ?? [] {
                    identifiers.insert(visit.persistentModelID)
                    if !visit.isWaypoint { visits.append(visit.name) }
                }
                for track in record.tracks ?? [] {
                    identifiers.insert(track.persistentModelID)
                    if let trackFilter, !trackFilter(track) { continue }
                    let key = TrackKey(track)
                    if let matches = byKey[key], let blob = track.pointData,
                       matches.contains(where: { $0.pointData == blob }) {
                        duplicates += 1; continue
                    }
                    byKey[key, default: []].append(track)
                    unique.append(track)
                }
            }
            if unique.isEmpty && rawMeters > 0 { unresolved = 1 }
            let real = unique.contains { !$0.isGoogleActivity }
            for track in unique where !real || !track.isGoogleActivity {
                tracks += 1; points += max(0, track.pointCount)
            }
            // Same source precedence as import: Google activity distance or raw
            // Google paths, never both, plus independent recordings/GPX.
            let hasActivities = unique.contains { $0.isGoogleActivity }
            for track in unique where !hasActivities || track.isGoogleActivity || track.source != .googleTimeline {
                let value = track.distanceMeters
                let assessment = DashboardDistance.assess(meters: value, start: track.startDate, end: track.endDate)
                if assessment == .excluded || !(meters + value).isFinite {
                    excluded += 1; continue
                }
                meters += value
                if assessment == .unverified { unverified += 1 }
                let name: String
                switch track.source {
                case .googleTimeline:
                    name = track.activityType.map { ActivityName.display(for: $0) } ?? String(localized: "Aufgezeichneter Verlauf")
                case .recording: name = String(localized: "Eigene Aufnahmen")
                case .gpxImport: name = String(localized: "GPX-Import")
                }
                if value > (longest?.distanceMeters ?? -1) { longest = (value, name) }
                activities[name, default: 0] += value
            }
        }
    }

    private nonisolated struct Builder: Sendable {
        var rollup = StatsRollup()
        var longestID: PersistentIdentifier?
        var longestTrack: (distanceMeters: Double, name: String)?
        var rawTotalMeters = 0.0
        var excludedTracks = 0, unverifiedTracks = 0, duplicateTracks = 0, duplicateDays = 0, unresolvedDays = 0
        var trackCount = 0, pointCount = 0
        var warmest: Double?, coldest: Double?

        mutating func addRaw(_ day: Day) {
            rollup.addDay(date: day.date, meters: day.distanceMeters)
        }

        mutating func add(_ day: CheckedDay) {
            let previous = rollup.longestDay?.distanceMeters
            rollup.addDay(date: day.date, meters: day.meters)
            if previous != rollup.longestDay?.distanceMeters { longestID = day.id }
            if (rawTotalMeters + day.rawMeters).isFinite { rawTotalMeters += day.rawMeters }
            excludedTracks += day.excluded; unverifiedTracks += day.unverified
            duplicateTracks += day.duplicates; duplicateDays += day.duplicateDays; unresolvedDays += day.unresolved
            trackCount += day.tracks; pointCount += day.points
            for name in day.visits { rollup.addVisit(name: name) }
            for (name, meters) in day.activities { rollup.addActivity(name: name, meters: meters) }
            if let longest = day.longest, longest.distanceMeters > (longestTrack?.distanceMeters ?? -1) { longestTrack = longest }
            if let t = day.warmest { warmest = max(warmest ?? t, t) }
            if let t = day.coldest { coldest = min(coldest ?? t, t) }
        }

        func finish(year: Int?, all: StatsRollup, years: [Int], detailsReady: Bool) -> StatsModel {
            let current = year ?? Calendar.current.component(.year, from: .now)
            let curve = all.cumulative(year: current)
            return StatsModel(
                years: years, dayCount: rollup.days.count,
                totalMeters: rollup.totalMeters, averageMeters: rollup.averageMeters,
                detailsReady: detailsReady, rawTotalMeters: detailsReady ? rawTotalMeters : rollup.totalMeters,
                excludedTracks: excludedTracks, unverifiedTracks: unverifiedTracks,
                duplicateTracks: duplicateTracks, duplicateDays: duplicateDays, unresolvedDays: unresolvedDays,
                trackCount: trackCount, pointCount: pointCount,
                historyMonths: rollup.historyMonths, visitCount: rollup.visitCount, longestDay: rollup.longestDay,
                longestID: longestID, longestTrack: longestTrack,
                weekdays: rollup.weekdays, activities: rollup.activities, places: rollup.topPlaces(),
                streaks: rollup.streaks, currentYear: current, thisYear: curve,
                lastYear: all.cumulative(year: current - 1),
                previousMeters: all.priorYearMeters(comparedTo: current),
                warmest: warmest, coldest: coldest)
        }
    }

    /// A single relationship scan produces all year filters. Only small rollups
    /// and chart arrays are cached, never SwiftData models or point buffers.
    private nonisolated struct Dataset: Sendable {
        var overall = Builder()
        var perYear: [Int: Builder] = [:]
        var checkedDays: [Date:CheckedDay] = [:]
        let calendar = Calendar.current
        mutating func addRaw(_ day: Day) {
            overall.addRaw(day)
            perYear[calendar.component(.year, from: day.date), default: Builder()].addRaw(day)
        }
        mutating func add(_ records: [Day]) {
            guard !records.isEmpty else { return }
            add(CheckedDay(records))
        }
        mutating func add(_ day: CheckedDay) {
            checkedDays[calendar.startOfDay(for:day.date)] = day
            overall.add(day)
            perYear[calendar.component(.year, from: day.date), default: Builder()].add(day)
        }
        func snapshot(year: Int?, detailsReady: Bool) -> StatsModel {
            let selected = year.map { perYear[$0] ?? Builder() } ?? overall
            return selected.finish(year: year, all: overall.rollup, years: perYear.keys.sorted(by: >), detailsReady: detailsReady)
        }
        func snapshots(detailsReady: Bool) -> [Int: StatsModel] {
            var result = [0: snapshot(year: nil, detailsReady: detailsReady)]
            for year in perYear.keys { result[year] = snapshot(year: year, detailsReady: detailsReady) }
            return result
        }
    }

    @concurrent
    static func prepareDashboard(container: ModelContainer) async throws -> [Int: StatsModel] {
        let signposter = OSSignposter(subsystem: "de.roeber.LH2GPX", category: "Statistics")
        let measurement = signposter.beginInterval("Prepare")
        defer { signposter.endInterval("Prepare", measurement) }
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var descriptor = FetchDescriptor<Day>(sortBy: [SortDescriptor(\Day.date, order: .reverse)])
        descriptor.propertiesToFetch = [\Day.date, \Day.distanceMeters]
        var dataset = Dataset()
        try context.enumerate(descriptor, batchSize: 64) { day in
            try Task.checkCancellation()
            dataset.addRaw(day)
        }
        try Task.checkCancellation()
        return dataset.snapshots(detailsReady: false)
    }

    @concurrent
    private static func scan(container: ModelContainer, interval: DateInterval?) async throws -> Dataset {
        let signposter = OSSignposter(subsystem: "de.roeber.LH2GPX", category: "Statistics")
        let measurement = signposter.beginInterval("Complete")
        defer { signposter.endInterval("Complete", measurement) }
        try Task.checkCancellation()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var descriptor = FetchDescriptor<Day>(sortBy: [SortDescriptor(\Day.date, order: .reverse)])
        if let interval {
            let start = interval.start, end = interval.end
            descriptor.predicate = #Predicate { $0.date >= start && $0.date < end }
        }
        descriptor.relationshipKeyPathsForPrefetching = [\Day.tracks, \Day.visits]
        var dataset = Dataset()
        var pending: [Day] = []
        var date: Date?
        let calendar = Calendar.current
        try context.enumerate(descriptor, batchSize: 64) { day in
            try Task.checkCancellation()
            let key = calendar.startOfDay(for: day.date)
            if date != key {
                dataset.add(pending)
                pending.removeAll(keepingCapacity: true)
                date = key
            }
            pending.append(day)
        }
        try Task.checkCancellation()
        dataset.add(pending)
        return dataset
    }

    struct DashboardCache: Sendable {
        fileprivate let days: [Date:CheckedDay]
        fileprivate let zone: String
    }
    struct DashboardResult: Sendable {
        let snapshots: [Int:StatsModel]
        let cache: DashboardCache
        let incremental: Bool
    }

    @concurrent
    static func completeDashboard(container: ModelContainer, previous: DashboardCache? = nil,
                                  updated: Set<PersistentIdentifier>? = nil) async throws -> DashboardResult {
        var dataset: Dataset?
        if let previous, let updated, !updated.isEmpty, previous.zone == TimeZone.current.identifier {
            dataset = try incremental(container:container,previous:previous,updated:updated)
        }
        let incremental = dataset != nil
        let final: Dataset
        if let dataset { final = dataset } else { final = try await scan(container:container,interval:nil) }
        return DashboardResult(snapshots:final.snapshots(detailsReady:true),
            cache:DashboardCache(days:final.checkedDays,zone:TimeZone.current.identifier),incremental:incremental)
    }

    /// Only known local updates qualify. An absent identifier, changed
    /// membership, or remote change triggers the full validated scan.
    private static func incremental(container:ModelContainer,previous:DashboardCache,
                                    updated:Set<PersistentIdentifier>) throws -> Dataset? {
        var remaining = updated
        var dirty: [Date:CheckedDay] = [:]
        for (date,day) in previous.days {
            try Task.checkCancellation()
            if !day.identifiers.isDisjoint(with:remaining) {
                dirty[date] = day
                remaining.subtract(day.identifiers)
            }
        }
        guard remaining.isEmpty, dirty.count <= 64 else { return nil }
        var days = previous.days
        let calendar = Calendar.current
        let context = ModelContext(container)
        context.autosaveEnabled = false
        for (date,old) in dirty {
            try Task.checkCancellation()
            guard let end = calendar.date(byAdding:.day,value:1,to:date) else { return nil }
            let start = date
            var descriptor = FetchDescriptor<Day>(predicate:#Predicate { $0.date >= start && $0.date < end },sortBy:[SortDescriptor(\Day.date,order:.reverse)])
            descriptor.relationshipKeyPathsForPrefetching = [\Day.tracks,\Day.visits]
            let records = try context.fetch(descriptor)
            guard !records.isEmpty else { return nil }
            let current = CheckedDay(records)
            guard current.identifiers == old.identifiers else { return nil }
            days[date] = current
        }
        var result = Dataset()
        for key in days.keys.sorted(by:>) {
            try Task.checkCancellation()
            if let day = days[key] { result.add(day) }
        }
        return result
    }

    @concurrent
    static func load(container: ModelContainer, year: Int?, interval: DateInterval? = nil) async throws -> StatsModel {
        let dataset = try await scan(container: container, interval: interval)
        return dataset.snapshot(year: year, detailsReady: true)
    }

}

/// Keep the distance-only path independent of SwiftData relationship faults.
nonisolated extension StatsRollup {
    mutating func includeVisits(of day: Day) {
        for visit in day.visits ?? [] {
            addVisit(name: visit.name, isWaypoint: visit.isWaypoint)
        }
    }

    static func history(_ context: ModelContext, range: Range<Date>, visits: Bool) throws -> StatsRollup {
        let start = range.lowerBound, end = range.upperBound
        var descriptor = FetchDescriptor<Day>(predicate: #Predicate { $0.date >= start && $0.date < end },
                                              sortBy: [SortDescriptor(\Day.date, order: .reverse)])
        if visits { descriptor.relationshipKeyPathsForPrefetching = [\Day.visits] }
        var result = StatsRollup()
        try context.enumerate(descriptor, batchSize: 64) { day in
            try Task.checkCancellation()
            result.addDay(date: day.date, meters: day.distanceMeters)
            if visits { result.includeVisits(of: day) }
        }
        return result
    }
}

nonisolated extension HistoryFilter {
    func tracks(for day: Day) -> [Track] {
        activity != nil ? (day.tracks ?? []).filter { matches(activity: $0.activityType) } : day.displayTracks
    }

    func accepts(_ day: Day) -> Bool {
        includes(day.date) && (activity == nil || !tracks(for: day).isEmpty)
    }

    func meters(_ day: Day) -> Double {
        guard activity != nil else { return StatsModel.checkedDistance(for:day) }
        let checked = StatsModel.CheckedDay([day],trackFilter:{ matches(activity:$0.activityType) })
        return checked.tracks == 0 ? .nan : checked.meters
    }

    var caption: String {
        let de = Locale.current.language.languageCode == .german
        var parts = [interval.lowerBound.formatted(date: .abbreviated, time: .omitted) + " – " +
                     interval.upperBound.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted)]
        if weekends { parts.append(de ? "Wochenenden" : "Weekends") }
        if let activity { parts.append(activity.label(german:de) + (de ? " · klassifizierte Wege" : " · classified trips")) }
        return parts.joined(separator: " · ")
    }

    @concurrent
    func summary(in container: ModelContainer) async throws -> String {
        let start = interval.lowerBound, end = interval.upperBound
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<Day>(predicate: #Predicate { $0.date >= start && $0.date < end })
        var stats = StatsRollup()
        try context.enumerate(descriptor, batchSize: 64) { day in
            try Task.checkCancellation()
            if accepts(day) { stats.addDay(date: day.date, meters: meters(day)) }
        }
        let de = Locale.current.language.languageCode == .german
        guard let value = stats.measuredMeters else { return caption + (de ? "\nKeine passenden Streckendaten." : "\nNo matching distance data.") }
        return caption + "\n" + Formatting.distance(value) + (de ? " · Erfasste Tage: " : " · Recorded days: ") + String(stats.days.count)
    }
}
