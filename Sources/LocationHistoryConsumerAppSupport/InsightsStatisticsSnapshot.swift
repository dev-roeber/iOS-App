import Foundation
import LocationHistoryConsumer

/// Value-only query results. No view, preferences or mutable session cache
/// is accessed from the worker. All metrics refer to the same projected import.
struct InsightsQuerySnapshot {
    let insights: ExportInsights
    let summaries: [DaySummary]
    let comparisonSummaries: [DaySummary]

    static func build(export: AppExport, filter: AppExportQueryFilter?,
                      range: HistoryDateRangeFilter) -> InsightsQuerySnapshot? {
        let resolved = AppExportQueries.resolvedFilter(filter, export: export)
        let days = AppExportQueries.projectedDays(in: export, applying: resolved)
        guard !Task.isCancelled else { return nil }
        let (insights, summaries) = AppExportQueries.insightsAndDaySummaries(
            from: export, precomputedDays: days, resolvedFilter: resolved)
        guard !Task.isCancelled else { return nil }
        var comparisonSummaries: [DaySummary] = []
        if let prior = InsightsPeriodComparisonPresentation.priorDateRange(for: range) {
            // Apply the original export constraints before selecting the prior
            // period (including any producer limit). Only summarize its days.
            let priorDays = AppExportQueries.projectedDays(in: export, applying: nil).filter {
                $0.date >= prior.fromDate && $0.date <= prior.toDate
            }
            guard !Task.isCancelled else { return nil }
            comparisonSummaries = AppExportQueries.daySummaries(from: export, precomputedDays: priorDays)
        }
        guard !Task.isCancelled else { return nil }
        return InsightsQuerySnapshot(insights: insights,
                                     summaries: DaySummaryDisplayOrdering.newestFirst(summaries),
                                     comparisonSummaries: comparisonSummaries)
    }
}

/// Monthly aggregation for the interactive history charts. Missing calendar
/// days are not represented as measured zeroes; counts use loaded summaries.
struct InsightsHistoryMonth: Identifiable, Equatable {
    let id: String
    var loadedDays = 0
    var activeDays = 0
    var routeDays = 0
    var points = 0
    var distanceM = 0.0
    var cumulativeDistanceM = 0.0

    static func items(from summaries: [DaySummary]) -> [Self] {
        var months: [String: Self] = [:]
        for day in summaries {
            let key = String(day.date.prefix(7))
            var month = months[key] ?? Self(id: key)
            month.loadedDays += 1
            if day.hasContent { month.activeDays += 1 }
            if day.pathCount > 0 { month.routeDays += 1 }
            month.points += day.totalPathPointCount
            month.distanceM += day.totalPathDistanceM
            months[key] = month
        }
        var cumulative = 0.0
        return months.values.sorted { $0.id < $1.id }.map { month in
            var item = month
            cumulative += item.distanceM
            item.cumulativeDistanceM = cumulative
            return item
        }
    }
}

struct InsightsStatisticsSnapshot {
    let trendItems: [InsightsMonthlyTrendItem]
    let availableWeekdayMetrics: [InsightsWeekdayMetric]
    let availablePeriodMetrics: [InsightsPeriodMetric]
    let availableTopDayMetrics: [InsightsTopDayMetric]
    let weekdayStatsByMetric: [InsightsWeekdayMetric: [InsightsWeekdayMetricStat]]
    let topDaysByMetric: [InsightsTopDayMetric: [DaySummary]]
    let streakStat: InsightsStreakStat
    let periodComparisonStat: InsightsPeriodComparisonStat?
    let historyMonths: [InsightsHistoryMonth]
    let activeDays: Int
    let routeDays: Int
    let points: Int
    let routeCount: Int
    let visitCount: Int

    static func build(summaries: [DaySummary], allSummaries: [DaySummary],
                      insights: ExportInsights, range: HistoryDateRangeFilter,
                      locale: Locale) -> Self? {
        let trend = InsightsMonthlyTrendPresentation.items(from: summaries, locale: locale)
        guard !Task.isCancelled else { return nil }
        let weekdays = InsightsChartSupport.availableWeekdayMetrics(for: summaries)
        let topMetrics = InsightsTopDaysPresentation.availableMetrics(for: summaries)
        var weekdayStats: [InsightsWeekdayMetric: [InsightsWeekdayMetricStat]] = [:]
        for metric in weekdays {
            guard !Task.isCancelled else { return nil }
            weekdayStats[metric] = InsightsChartSupport.weekdayStats(from: summaries, metric: metric, locale: locale)
        }
        var rankings: [InsightsTopDayMetric: [DaySummary]] = [:]
        for metric in topMetrics {
            guard !Task.isCancelled else { return nil }
            rankings[metric] = InsightsTopDaysPresentation.topDays(from: summaries, by: metric, limit: 20)
        }
        let months = InsightsHistoryMonth.items(from: summaries)
        guard !Task.isCancelled else { return nil }
        return Self(
            trendItems: trend, availableWeekdayMetrics: weekdays,
            availablePeriodMetrics: InsightsChartSupport.availablePeriodMetrics(for: insights.periodBreakdown),
            availableTopDayMetrics: topMetrics, weekdayStatsByMetric: weekdayStats, topDaysByMetric: rankings,
            streakStat: InsightsStreakPresentation.streak(from: summaries),
            periodComparisonStat: InsightsPeriodComparisonPresentation.comparison(currentSummaries: summaries,
                                  allSummaries: allSummaries, rangeFilter: range),
            historyMonths: months, activeDays: months.reduce(0) { $0 + $1.activeDays },
            routeDays: months.reduce(0) { $0 + $1.routeDays },
            points: months.reduce(0) { $0 + $1.points },
            routeCount: summaries.reduce(0) { $0 + $1.pathCount },
            visitCount: summaries.reduce(0) { $0 + $1.visitCount }
        )
    }
}
