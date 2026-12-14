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
