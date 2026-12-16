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

    nonisolated struct Builder: Sendable {
        var all = StatsRollup()
        var selected = StatsRollup()
        var years = Set<Int>()
        var longestID: PersistentIdentifier?
        var longestTrack: (distanceMeters: Double, name: String)?
        var rawTotalMeters = 0.0
        var excludedTracks = 0
        var unverifiedTracks = 0
        var duplicateTracks = 0
        var duplicateDays = 0
        var trackCount = 0
        var pointCount = 0
        var warmest: Double?
        var coldest: Double?
        let calendar = Calendar.current

        mutating func addBase(_ day: Day, year: Int?, meters: Double? = nil) {
            let date = day.date
            let y = calendar.component(.year, from: date)
            years.insert(y)
            all.addDay(date: date, meters: meters ?? day.distanceMeters)
            guard year == nil || year == y else { return }
            let previous = selected.longestDay?.distanceMeters
            selected.addDay(date: date, meters: meters ?? day.distanceMeters)
            if previous != selected.longestDay?.distanceMeters { longestID = day.persistentModelID }
            if let t = day.temperatureMax, t.isFinite { warmest = max(warmest ?? t, t) }
            if let t = day.temperatureMin, t.isFinite { coldest = min(coldest ?? t, t) }
        }

        /// Group calendar-day records before totaling. Only byte-identical tracks
        /// with matching metadata are collapsed; other overlapping tracks remain.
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

        mutating func addCheckedDay(_ records: [Day], year: Int?) {
            guard let day = records.first else { return }
            let inSelection = year == nil || year == calendar.component(.year, from: day.date)
            var unique: [Track] = []
            var byKey: [TrackKey: [Track]] = [:]
            for record in records {
                for track in record.tracks ?? [] {
                    let key = TrackKey(track)
                    if let matches = byKey[key], let blob = track.pointData,
                       matches.contains(where: { $0.pointData == blob }) {
                        if inSelection { duplicateTracks += 1 }
                        continue
                    }
                    byKey[key, default: []].append(track)
                    unique.append(track)
                }
            }
            if inSelection {
                duplicateDays += max(0, records.count - 1)
                for record in records { selected.includeVisits(of: record) }
                let real = unique.contains { !$0.isGoogleActivity }
                for track in unique where !real || !track.isGoogleActivity {
                    trackCount += 1
                    pointCount += max(0, track.pointCount)
                }
            }
            // Same source precedence as import: Google activity distance or raw
            // Google paths, never both, plus independent recordings/GPX.
            let hasActivities = unique.contains { $0.isGoogleActivity }
            var meters = 0.0
            for track in unique where !hasActivities || track.isGoogleActivity || track.source != .googleTimeline {
                let value = track.distanceMeters
                let assessment = DashboardDistance.assess(meters: value, start: track.startDate, end: track.endDate)
                if assessment == .excluded || !(meters + value).isFinite {
                    if inSelection { excludedTracks += 1 }
                    continue
                }
                meters += value
                guard inSelection else { continue }
                if assessment == .unverified { unverifiedTracks += 1 }
                let name: String
                switch track.source {
                case .googleTimeline:
                    name = track.activityType.map { ActivityName.display(for: $0) } ?? String(localized: "Aufgezeichneter Verlauf")
                case .recording: name = String(localized: "Eigene Aufnahmen")
                case .gpxImport: name = String(localized: "GPX-Import")
                }
                if value > (longestTrack?.distanceMeters ?? -1) { longestTrack = (value, name) }
                selected.addActivity(name: name, meters: value)
            }
            addBase(day, year: year, meters: meters)
        }

        func finish(year: Int?, detailsReady: Bool) -> StatsModel {
            let current = year ?? calendar.component(.year, from: .now)
            let curve = all.cumulative(year: current)
            return StatsModel(
                years: years.sorted(by: >), dayCount: selected.days.count,
                totalMeters: selected.totalMeters, averageMeters: selected.averageMeters,
                detailsReady: detailsReady, rawTotalMeters: detailsReady ? rawTotalMeters : selected.totalMeters,
                excludedTracks: excludedTracks, unverifiedTracks: unverifiedTracks,
                duplicateTracks: duplicateTracks, duplicateDays: duplicateDays,
                trackCount: trackCount, pointCount: pointCount,
                historyMonths: selected.historyMonths, visitCount: selected.visitCount, longestDay: selected.longestDay,
                longestID: longestID, longestTrack: longestTrack,
                weekdays: selected.weekdays, activities: selected.activities, places: selected.topPlaces(),
                streaks: selected.streaks, currentYear: current, thisYear: curve,
                lastYear: all.cumulative(year: current - 1),
                previousMeters: all.total(year: current - 1, untilDayOfYear: curve.last?.dayOfYear ?? 365),
                warmest: warmest, coldest: coldest)
        }
    }

    nonisolated struct Prepared: Sendable {
        let builder: Builder
        let preview: StatsModel
        let year: Int?
        let interval: DateInterval?
    }

    @concurrent
    static func prepare(container: ModelContainer, year: Int?, interval: DateInterval? = nil) async throws -> Prepared {
        let signposter = OSSignposter(subsystem: "de.roeber.LH2GPX", category: "Statistics")
        let measurement = signposter.beginInterval("Prepare")
        defer { signposter.endInterval("Prepare", measurement) }
        try Task.checkCancellation()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var descriptor = FetchDescriptor<Day>(sortBy: [SortDescriptor(\Day.date, order: .reverse)])
        if let interval {
            let start = interval.start, end = interval.end
            descriptor.predicate = #Predicate { $0.date >= start && $0.date < end }
        }
        var builder = Builder()
        try context.enumerate(descriptor, batchSize: 64) { day in
            try Task.checkCancellation()
            builder.addBase(day, year: year)
        }
        try Task.checkCancellation()
        return Prepared(builder: builder, preview: builder.finish(year: year, detailsReady: false),
                        year: year, interval: interval)
    }

    @concurrent
    static func complete(container: ModelContainer, prepared: Prepared) async throws -> StatsModel {
        let signposter = OSSignposter(subsystem: "de.roeber.LH2GPX", category: "Statistics")
        let measurement = signposter.beginInterval("Complete")
        defer { signposter.endInterval("Complete", measurement) }
        try Task.checkCancellation()
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var descriptor = FetchDescriptor<Day>(sortBy: [SortDescriptor(\Day.date, order: .reverse)])
        if let interval = prepared.interval {
            let start = interval.start, end = interval.end
            descriptor.predicate = #Predicate { $0.date >= start && $0.date < end }
        }
        descriptor.relationshipKeyPathsForPrefetching = [\Day.tracks, \Day.visits]
        // Recompute checked aggregates consistently across the complete requested
        // history, including both years of the year comparison. No store writes.
        var builder = Builder()
        builder.rawTotalMeters = prepared.preview.totalMeters
        var pending: [Day] = []
        var date: Date?
        try context.enumerate(descriptor, batchSize: 64) { day in
            try Task.checkCancellation()
            let key = Calendar.current.startOfDay(for: day.date)
            if date != key {
                builder.addCheckedDay(pending, year: prepared.year)
                pending.removeAll(keepingCapacity: true)
                date = key
            }
            pending.append(day)
        }
        try Task.checkCancellation()
        builder.addCheckedDay(pending, year: prepared.year)
        return builder.finish(year: prepared.year, detailsReady: true)
    }

    @concurrent
    static func load(container: ModelContainer, year: Int?, interval: DateInterval? = nil) async throws -> StatsModel {
        let prepared = try await prepare(container: container, year: year, interval: interval)
        return try await complete(container: container, prepared: prepared)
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
        guard activity != nil else { return day.distanceMeters }
        let values = tracks(for: day).map(\.distanceMeters).filter { $0.isFinite && $0 >= 0 }
        return values.isEmpty ? .nan : values.reduce(0, +)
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
