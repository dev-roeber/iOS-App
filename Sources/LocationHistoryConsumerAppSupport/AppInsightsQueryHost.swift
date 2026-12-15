#if canImport(SwiftUI)
import SwiftUI
import LocationHistoryConsumer

/// Owns the async query for the Statistics screen. Never calls a lazy,
/// mutable AppSessionContent projection cache on a detached task.
struct AppInsightsQueryHost: View {
    @EnvironmentObject private var preferences: AppPreferences
    let content: AppSessionContent
    @Binding var rangeFilter: HistoryDateRangeFilter
    var onDrilldown: ((InsightsDrilldownAction) -> Void)?
    let heroEnabled: Bool

    private struct Key: Equatable {
        let source: UUID
        let filter: AppExportQueryFilter?
        let range: HistoryDateRangeFilter
    }

    private struct Entry {
        let key: Key
        let snapshot: InsightsQuerySnapshot
    }

    @State private var entries: [Entry] = []

    private var key: Key {
        Key(source: content.insightsSourceID,
            filter: AppHistoryDateRangeQueryBridge.mergedFilter(
                base: AppExportQueryFilter(exportFilters: content.export.meta.filters),
                rangeFilter: rangeFilter),
            range: rangeFilter)
    }

    private func localizedDescriptions(_ descriptions: [String], range: HistoryDateRangeFilter) -> [String] {
        descriptions.compactMap { description in
            if description.hasPrefix("Limit: ") ||
                (range.isActive && (description.hasPrefix("From: ") || description.hasPrefix("To: "))) {
                return nil
            }
            for (prefix, label) in [("Max accuracy: ", "Maximum accuracy"), ("Activity types: ", "Activity types")] {
                if description.hasPrefix(prefix) {
                    return preferences.localized(label) + ": " + String(description.dropFirst(prefix.count))
                }
            }
            return preferences.localized(description)
        }
    }

    var body: some View {
        let requested = key
        Group {
            if let snapshot = entries.first(where: { $0.key == requested })?.snapshot {
                AppInsightsContentView(
                    insights: snapshot.insights, daySummaries: snapshot.summaries,
                    allDaySummaries: snapshot.comparisonSummaries, rangeFilter: $rangeFilter,
                    activeFilterDescriptions: localizedDescriptions(snapshot.insights.activeFilterDescriptions,
                                                                   range: requested.range),
                    onDrilldown: onDrilldown, heroContent: content,
                    heroQueryFilter: requested.filter, heroEnabled: heroEnabled
                )
            } else {
                VStack(spacing: 18) {
                    AppHistoryDateRangeControl(filter: $rangeFilter)
                    ProgressView(preferences.appLanguage.isGerman ? "Statistik wird berechnet …" : "Calculating statistics …")
                        .accessibilityIdentifier("insights.query.loading")
                    Spacer()
                }
                .padding()
            }
        }
        .task(id: requested) {
            guard !entries.contains(where: { $0.key == requested }) else { return }
            // Debounce fast slider/preset changes. The worker uses immutable
            // export data and cooperatively checks cancellation between passes.
            do { try await Task.sleep(nanoseconds: 80_000_000) } catch { return }
            let export = content.export
            let filter = requested.filter
            let range = requested.range
            let worker = Task.detached(priority: .userInitiated) {
                InsightsQuerySnapshot.build(export: export, filter: filter, range: range)
            }
            let result = await withTaskCancellationHandler(operation: {
                await worker.value
            }, onCancel: { worker.cancel() })
            guard !Task.isCancelled, let result else { return }
            // Keep only small value summaries for up to three recent filters;
            // no raw geometry or separate import is retained in the cache.
            entries.removeAll { $0.key.source != requested.source || $0.key == requested }
            entries.insert(Entry(key: requested, snapshot: result), at: 0)
            if entries.count > 3 { entries.removeLast(entries.count - 3) }
        }
    }
}
#endif
