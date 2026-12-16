import Testing
import Foundation
import LH2GPXCore

@Test func comparisonPeriods() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
    let iso = DistanceQuestion.dateStyle(in: cal.timeZone)
    let date = try iso.parse("2026-01-14")
    for q in ["Vergleiche diesen und letzten Monat.", "Compare this month with last month."] {
        guard case let .months(previous, current) = HistoryQuestion.parse(q, now: date, calendar: cal) else {
            Issue.record("missing month comparison")
            return
        }
        #expect(previous.lowerBound.formatted(iso) == "2025-12-01")
        #expect(previous.upperBound == current.lowerBound)
        #expect(current.lowerBound.formatted(iso) == "2026-01-01")
        #expect(current.upperBound.formatted(iso) == "2026-01-15")
    }
    #expect(HistoryQuestion.parse("An welchen Tagen war ich am meisten unterwegs?") == .topDays)
    #expect(HistoryQuestion.parse("Wann war ich zuletzt am See?") == .lastLake)
    #expect(HistoryQuestion.lakeName("Am Bodensee"))
    #expect(!HistoryQuestion.lakeName("Chaussee"))
}

@Test func historicalTime() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
    let now = try #require(cal.date(from: DateComponents(year: 2026, month: 4, day: 1, hour: 17, minute: 41)))
    let target = try #require(cal.date(from: DateComponents(year: 2026, month: 3, day: 25, hour: 17, minute: 41)))
    #expect(HistoryQuestion.parse("Wo war ich heute vor einer Woche um diese Uhrzeit?", now: now, calendar: cal) == .location(target))
    let far = TrackPoint(latitude: 45, longitude: 1, timestamp: target.addingTimeInterval(-301))
    let close = TrackPoint(latitude: 45, longitude: 2, timestamp: target.addingTimeInterval(30))
    #expect(HistoryQuestion.closest([far], to: target) == nil)
    #expect(HistoryQuestion.closest([far, close], to: target) == close)
}
