import Foundation
import Testing
import LH2GPXCore

@Test func largeHistoryStatistics() throws {
    let calendar = Calendar.current
    let now = calendar.startOfDay(for: .now)
    var stats = StatsRollup()
    for i in 0..<4424 {
        let date = try #require(calendar.date(byAdding: .day, value: -i, to: now))
        stats.addDay(date: date, meters: 1000)
        for _ in 0..<10 { stats.addActivity(name: "Walk", meters: 100) }
    }
    for i in 0..<23566 { stats.addVisit(name: i.isMultiple(of: 2) ? "A" : nil) }
    #expect(stats.visitCount == 23566)
    #expect(stats.topPlaces().first?.count == 11783)
    #expect(stats.totalMeters == 4424000)
    #expect(stats.activities.first?.meters == stats.totalMeters)
    #expect(stats.weekdays.allSatisfy { $0.averageMeters == 1000 })
    #expect(stats.streaks.current == 4424)
    #expect(stats.months().count == 12)
}

@Test func invalidDistancesAndLeapYear() throws {
    var stats = StatsRollup()
    let last = try #require(Calendar.current.date(from: DateComponents(year: 2024, month: 12, day: 31)))
    stats.addDay(date: last, meters: 20)
    stats.addDay(date: last, meters: .nan)
    stats.addActivity(name: "Invalid", meters: .infinity)
    #expect(stats.activities.isEmpty)
    #expect(stats.totalMeters == 20)
    #expect(stats.streaks.longest == 1)
    #expect(stats.cumulative(year: 2024, now: last.addingTimeInterval(86400)).last?.meters == 20)
}

@Test func monthInsteadOfToday() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
    let style = DistanceQuestion.dateStyle(in: cal.timeZone)
    let now = try style.parse("2026-12-14")
    let start = try style.parse("2026-12-01")
    let tomorrow = try style.parse("2026-12-15")
    for question in ["Wie weit war ich diesen Monat unterwegs?", "Diesen Monat und nicht heute.", "How far did I travel this month?"] {
        let range = try #require(DistanceQuestion.range(question, followUp: question.hasPrefix("Diesen"), now: now, calendar: cal))
        #expect(range == start..<tomorrow)
        let days = [(start, 55), (now, 124), (tomorrow, 500)]
        #expect(days.filter { range.contains($0.0) }.reduce(0) { $0 + $1.1 } == 179)
    }
    #expect(DistanceQuestion.range("Vergleiche diesen und letzten Monat.") == nil)
    #expect(DistanceQuestion.range("Wie weit war ich diesen Monat mit dem Rad unterwegs?") == nil)
    #expect(DistanceQuestion.range("Diesen Monat und nicht heute.") == nil)
    let march = try style.parse("2026-03-29")
    let dst = try #require(DistanceQuestion.range("Wie weit war ich heute unterwegs?", now: march, calendar: cal))
    #expect(dst.upperBound.timeIntervalSince(dst.lowerBound) == 23 * 3600)
    #expect(march.formatted(style) == "2026-03-29")
}

@Test func sharedHistoryCountsDaysAndVisits() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
    let start = try DistanceQuestion.dateStyle(in: cal.timeZone).parse("2026-03-29")
    var stats = StatsRollup(calendar: cal)
    stats.addDay(date: start, meters: .nan)
    #expect(stats.measuredMeters == nil)
    stats.addDay(date: start, meters: 0)
    #expect(stats.measuredMeters == 0)
    stats.addDay(date: start.addingTimeInterval(22 * 3600), meters: 4)
    stats.addDay(date: start.addingTimeInterval(23 * 3600), meters: 2)
    #expect(stats.days.count == 2)
    #expect(stats.averageMeters == 3)
    #expect(stats.invalidDistances == 1)
    stats.addVisit(name: "Marker", isWaypoint: true)
    stats.addVisit(name: nil)
    stats.addVisit(name: " A\nB ")
    stats.addVisit(name: "A B")
    #expect(stats.visitCount == 3)
    #expect(stats.topPlaces().first?.count == 2)
}

@Test func identifiedVisitsAndRadius() throws {
    var index = VisitIndex()
    let date = Date(timeIntervalSince1970: 100)
    let query = try #require(VisitIndex.Request.parse("Wie oft war ich bei A?"))
    let nearby = try #require(VisitIndex.Request.parse("Wie oft war ich im Umkreis von 500 m um A?"))
    #expect(index.search(query) == .missing)
    index.add(id: "1", name: "A", date: date, point: TrackPoint(latitude: 10, longitude: 179.999))
    index.add(id: nil, name: nil, date: date, point: TrackPoint(latitude: 10, longitude: -179.999))
    index.add(id: "2", name: "B", date: date, point: TrackPoint(latitude: 10, longitude: 170))
    #expect(index.search(query) == .found(count: 1, first: date, last: date))
    #expect(index.search(nearby) == .found(count: 2, first: date, last: date))
    index.add(id: "3", name: "A", date: date, point: TrackPoint(latitude: 52, longitude: 10))
    #expect(index.search(nearby) == .ambiguous)
    #expect(VisitIndex.Request.parse("Wie oft war ich im Umkreis von -10 m um A?") == nil)
}

@Test func historyMonthsPreserveTotalsAndMissingMonths() throws {
    let cal = Calendar(identifier: .gregorian)
    var stats = StatsRollup(calendar: cal)
    let feb = try #require(cal.date(from: DateComponents(year: 2024, month: 2, day: 29)))
    let apr = try #require(cal.date(from: DateComponents(year: 2024, month: 4, day: 2)))
    let aprNext = try #require(cal.date(byAdding: .day, value: 1, to: apr))
    stats.addDay(date: apr, meters: 300)
    stats.addDay(date: feb, meters: 200)
    stats.addDay(date: apr, meters: 10)
    stats.addDay(date: aprNext, meters: 0)
    let months = stats.historyMonths
    #expect(months.count == 2)
    #expect(months.map(\.recordedDays) == [1, 2])
    #expect(months.map(\.movingDays) == [1, 1])
    #expect(months.map(\.meters) == [200, 310])
    #expect(months.map(\.cumulativeMeters) == [200, 510])
    #expect(months.last?.cumulativeMeters == stats.totalMeters)
}

@Test func dashboardDistancePreservesUntimedTracksAndExcludesImpossibleSpeed() {
    let start = Date(timeIntervalSince1970: 0), end = start.addingTimeInterval(900)
    #expect(DashboardDistance.assess(meters: 9_674_000, start: start, end: end) == .excluded)
    #expect(DashboardDistance.assess(meters: 250_000, start: start, end: end) == .accepted)
    #expect(DashboardDistance.assess(meters: 500, start: nil, end: nil) == .unverified)
    #expect(DashboardDistance.assess(meters: .infinity, start: start, end: end) == .excluded)
    #expect(DashboardDistance.assess(meters: 0, start: nil, end: nil) == .accepted)
}

@Test func profileIgnoresInvalidValuesAndLargeTimeGaps() {
    let t = Date(timeIntervalSince1970: 0)
    let points = [TrackPoint(latitude: 53, longitude: 8, timestamp: t, elevation: 10),
                  TrackPoint(latitude: 53, longitude: 8.001, timestamp: t.addingTimeInterval(60), elevation: .infinity),
                  TrackPoint(latitude: 53, longitude: 8.002, timestamp: t.addingTimeInterval(600), elevation: 20),
                  TrackPoint(latitude: .nan, longitude: 8.003, timestamp: t.addingTimeInterval(660), elevation: 500)]
    #expect(TrackProfile.elevation(points).count == 2)
    #expect(TrackProfile.elevation(points, maxSamples: 1).count == 1)
    #expect(TrackProfile.speed(points).count == 1)
    #expect(TrackProfile.ascentDescent(points).ascent == 10)
}

@Test func priorYearUsesSameCalendarDateAcrossLeapYears() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "UTC"))
    let style = DistanceQuestion.dateStyle(in: cal.timeZone)
    var stats = StatsRollup(calendar: cal)
    stats.addDay(date: try style.parse("2024-02-29"), meters: 10)
    stats.addDay(date: try style.parse("2024-03-01"), meters: 20)
    stats.addDay(date: try style.parse("2024-03-02"), meters: 40)
    #expect(stats.priorYearMeters(comparedTo: 2025, now: try style.parse("2025-03-01")) == 30)
    #expect(stats.priorYearMeters(comparedTo: 2025, now: try style.parse("2026-03-01")) == 70)
}
