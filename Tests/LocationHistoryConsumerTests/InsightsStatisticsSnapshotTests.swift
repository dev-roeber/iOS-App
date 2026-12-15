import XCTest
import LocationHistoryConsumer
@testable import LocationHistoryConsumerAppSupport

final class InsightsStatisticsSnapshotTests: XCTestCase {
    private func day(_ date: String, distance: Double = 0, points: Int = 0,
                     routes: Int = 0, active: Bool = false) -> DaySummary {
        DaySummary(date: date, visitCount: active ? 1 : 0, activityCount: 0,
                   pathCount: routes, totalPathPointCount: points,
                   totalPathDistanceM: distance, hasContent: active)
    }

    func testMonthlyTotalsAndCumulativeDistancePreserveAllData() {
        let days = [
            day("2024-04-02", distance: 300, points: 3, routes: 1, active: true),
            day("2024-02-29", distance: 200, points: 2, routes: 1, active: true),
            day("2024-02-01"),
            day("2024-04-01", active: true)
        ]
        let months = InsightsHistoryMonth.items(from: days)
        XCTAssertEqual(months.map(\.id), ["2024-02", "2024-04"])
        XCTAssertEqual(months.map(\.loadedDays), [2, 2])
        XCTAssertEqual(months.map(\.activeDays), [1, 2])
        XCTAssertEqual(months.map(\.routeDays), [1, 1])
        XCTAssertEqual(months.map(\.points), [2, 3])
        XCTAssertEqual(months.map(\.distanceM), [200, 300])
        XCTAssertEqual(months.map(\.cumulativeDistanceM), [200, 500])
        XCTAssertTrue(InsightsHistoryMonth.items(from: []).isEmpty)
    }

    func testPriorPeriodUsesSameCivilDatesAsFilter() throws {
        let calendar = Calendar.current
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 3, day: 1)))
        let end = try XCTUnwrap(calendar.date(from: DateComponents(year: 2024, month: 3, day: 2)))
        let filter = HistoryDateRangeFilter(preset: .custom, customStart: start, customEnd: end)
        let prior = try XCTUnwrap(InsightsPeriodComparisonPresentation.priorDateRange(for: filter))
        XCTAssertEqual(prior.fromDate, "2024-02-28")
        XCTAssertEqual(prior.toDate, "2024-02-29")
    }

    func testQuerySnapshotMatchesExistingQueries() throws {
        let export = try AppExportDecoder.decode(contentsOf: TestSupport.contractFixtureURL(named: "golden_app_export_multi_day_varied_structure.json"))
        let filter = AppExportQueryFilter(fromDate: "2024-06-11", toDate: "2024-06-12")
        let snapshot = try XCTUnwrap(InsightsQuerySnapshot.build(export: export, filter: filter, range: .init(preset: .all)))
        XCTAssertEqual(snapshot.insights, AppExportQueries.insights(from: export, applying: filter))
        XCTAssertEqual(snapshot.summaries.map(\.date), AppExportQueries.daySummaries(from: export, applying: filter).map(\.date).sorted(by: >))
        XCTAssertEqual(snapshot.insights.totalDistanceM, snapshot.summaries.reduce(0) { $0 + $1.totalPathDistanceM }, accuracy: 0.001)
        XCTAssertEqual(snapshot.insights.periodBreakdown.reduce(0) { $0 + $1.distanceM }, snapshot.insights.totalDistanceM, accuracy: 0.001)
    }
}
