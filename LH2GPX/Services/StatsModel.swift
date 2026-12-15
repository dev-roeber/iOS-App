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
        var trackCount = 0
        var pointCount = 0
        var warmest: Double?
        var coldest: Double?
        let calendar = Calendar.current

        mutating func addBase(_ day: Day, year: Int?) {
            let date = day.date
            let y = calendar.component(.year, from: date)
            years.insert(y)
            all.addDay(date: date, meters: day.distanceMeters)
            guard year == nil || year == y else { return }
            let previous = selected.longestDay?.distanceMeters
            selected.addDay(date: date, meters: day.distanceMeters)
            if previous != selected.longestDay?.distanceMeters { longestID = day.persistentModelID }
            if let t = day.temperatureMax, t.isFinite { warmest = max(warmest ?? t, t) }
            if let t = day.temperatureMin, t.isFinite { coldest = min(coldest ?? t, t) }
        }

        mutating func addDetails(_ day: Day) {
            selected.includeVisits(of: day)
            let tracks = day.tracks ?? []
            let real = tracks.contains { !$0.isGoogleActivity }
            for track in tracks where !real || !track.isGoogleActivity {
                trackCount += 1
                pointCount += max(0, track.pointCount)
            }
            for track in tracks {
                let meters = track.distanceMeters
                guard meters.isFinite, meters >= 0 else { continue }
                if (!real || !track.isGoogleActivity), meters > (longestTrack?.distanceMeters ?? -1) {
                    longestTrack = (meters, track.activityType.map { ActivityName.display(for: $0) } ?? track.name)
                }
                let name: String
                switch track.source {
                case .googleTimeline:
                    guard track.activityType != nil else { continue }
                    name = ActivityName.display(for: track.activityType)
                case .recording: name = String(localized: "Eigene Aufnahmen")
                case .gpxImport: name = String(localized: "GPX-Import")
                }
                selected.addActivity(name: name, meters: meters)
            }
        }

        func finish(year: Int?, detailsReady: Bool) -> StatsModel {
            let current = year ?? calendar.component(.year, from: .now)
            let curve = all.cumulative(year: current)
            return StatsModel(
                years: years.sorted(by: >), dayCount: selected.days.count,
                totalMeters: selected.totalMeters, averageMeters: selected.averageMeters,
                detailsReady: detailsReady, trackCount: trackCount, pointCount: pointCount,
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
        if let year = prepared.year,
           let start = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)),
           let end = Calendar.current.date(byAdding: .year, value: 1, to: start) {
            let lower = max(start, prepared.interval?.start ?? start)
            let upper = min(end, prepared.interval?.end ?? end)
            descriptor.predicate = #Predicate { $0.date >= lower && $0.date < upper }
        } else if let interval = prepared.interval {
            let start = interval.start, end = interval.end
            descriptor.predicate = #Predicate { $0.date >= start && $0.date < end }
        }
        descriptor.relationshipKeyPathsForPrefetching = [\Day.tracks, \Day.visits]
        var builder = prepared.builder
        try context.enumerate(descriptor, batchSize: 64) { day in
            try Task.checkCancellation()
            builder.addDetails(day)
        }
        try Task.checkCancellation()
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
