#if canImport(WidgetKit) && canImport(SwiftUI)
import WidgetKit
import SwiftUI

private extension View {
    @ViewBuilder
    func widgetBackground() -> some View {
        if #available(iOS 26, *) {
            containerBackground(for: .widget) {
                Color.clear
            }
        } else if #available(iOS 17, *) {
            containerBackground(for: .widget) {
                LH2GPXWidgetBackground()
            }
        } else {
            background(Color(UIColor.systemBackground))
        }
    }
}

private struct LH2GPXWidgetBackground: View {
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        if mode == .fullColor {
            LinearGradient(
                colors: [
                    Color(red: 11 / 255, green: 87 / 255, blue: 208 / 255).opacity(0.18),
                    Color(UIColor.systemBackground)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else if mode == .accented || mode == .vibrant {
            Color.clear
        } else {
            Color(UIColor.systemBackground)
        }
    }
}

// MARK: - Timeline Entry

struct LH2GPXEntry: TimelineEntry {
    let date: Date
    let lastRecording: WidgetDataStore.LastRecording?
    let weeklyStats: (km: Double, routes: Int)?
    let monthlyStats: (km: Double, routes: Int)?
}

// MARK: - Provider

struct LH2GPXProvider: TimelineProvider {
    func placeholder(in context: Context) -> LH2GPXEntry {
        LH2GPXEntry(
            date: Date(),
            lastRecording: .init(date: Date(), distanceMeters: 5230, durationSeconds: 1800, trackName: WidgetStr.sampleTrackName),
            weeklyStats: (km: 24.5, routes: 7),
            monthlyStats: (km: 96.2, routes: 23)
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (LH2GPXEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LH2GPXEntry>) -> Void) {
        let e = entry()
        let nextUpdate = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
        completion(Timeline(entries: [e], policy: .after(nextUpdate)))
    }

    private func entry() -> LH2GPXEntry {
        LH2GPXEntry(
            date: Date(),
            lastRecording: WidgetDataStore.loadLastRecording(),
            weeklyStats: WidgetDataStore.loadWeeklyStats().map { ($0.km, $0.routes) },
            monthlyStats: WidgetDataStore.loadMonthlyStats().map { ($0.km, $0.routes) }
        )
    }
}

// MARK: - Small Widget View

struct LH2GPXSmallWidgetView: View {
    let entry: LH2GPXEntry

    var body: some View {
        if let rec = entry.lastRecording {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "figure.walk")
                        .foregroundStyle(Color.accentColor)
                    Text("LH2GPX")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(rec.formattedDistance)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .minimumScaleFactor(0.7)
                Text(rec.formattedDuration)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(rec.date, style: .date)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetBackground()
        } else {
            VStack(spacing: 8) {
                Image(systemName: "map")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                Text(WidgetStr.noRecording)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetBackground()
        }
    }
}

// MARK: - Medium Widget View

struct LH2GPXMediumWidgetView: View {
    let entry: LH2GPXEntry

    var body: some View {
        HStack(spacing: 0) {
            // Left: last recording
            VStack(alignment: .leading, spacing: 6) {
                Label(WidgetStr.lastTour, systemImage: "figure.walk")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let rec = entry.lastRecording {
                    Text(rec.formattedDistance)
                        .font(.title3.weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.7)
                    Text(rec.formattedDuration)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(rec.date, style: .date)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    Text("—")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()

            Divider()
                .padding(.vertical, 12)

            // Right: weekly stats
            VStack(alignment: .leading, spacing: 6) {
                Label(WidgetStr.thisWeek, systemImage: "calendar")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let stats = entry.weeklyStats {
                    Text(String(format: "%.1f km", stats.km))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.7)
                    Text("\(stats.routes) \(WidgetStr.tourCount(stats.routes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(WidgetStr.noData)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground()
    }
}

// MARK: - Large Widget View

struct LH2GPXLargeWidgetView: View {
    let entry: LH2GPXEntry

    var body: some View {
        VStack(spacing: 0) {
            // Top: last recording card
            VStack(alignment: .leading, spacing: 6) {
                Label(WidgetStr.lastTour, systemImage: "figure.walk")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                if let rec = entry.lastRecording {
                    Text(rec.formattedDistance)
                        .font(.title2.weight(.bold).monospacedDigit())
                        .minimumScaleFactor(0.7)
                    Text(rec.formattedDuration)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(rec.date, style: .date)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    Text("—")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()

            Divider()
                .padding(.horizontal, 12)

            // Bottom: weekly + monthly stats side by side
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(WidgetStr.thisWeek, systemImage: "calendar")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let stats = entry.weeklyStats {
                        Text(String(format: "%.1f km", stats.km))
                            .font(.title3.weight(.bold).monospacedDigit())
                            .minimumScaleFactor(0.7)
                        Text("\(stats.routes) \(WidgetStr.tourCount(stats.routes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(WidgetStr.noData)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()

                Divider()
                    .padding(.vertical, 12)

                // P05 — real monthly aggregation written by
                // LiveLocationFeatureModel.updateWidgetData.
                VStack(alignment: .leading, spacing: 6) {
                    Label("This Month", systemImage: "calendar.badge.clock")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let stats = entry.monthlyStats {
                        Text(String(format: "%.1f km", stats.km))
                            .font(.title3.weight(.bold).monospacedDigit())
                            .minimumScaleFactor(0.7)
                        Text("\(stats.routes) \(WidgetStr.tourCount(stats.routes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(WidgetStr.noData)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetBackground()
    }
}

// MARK: - Entry View (dispatches by widget family)

struct LH2GPXWidgetEntryView: View {
    let entry: LH2GPXEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemSmall:
            LH2GPXSmallWidgetView(entry: entry)
        case .systemLarge:
            LH2GPXLargeWidgetView(entry: entry)
        default:
            LH2GPXMediumWidgetView(entry: entry)
        }
    }
}

// MARK: - Widget Definition

struct LH2GPXHomeWidget: Widget {
    let kind: String = "LH2GPXHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LH2GPXProvider()) { entry in
            LH2GPXWidgetEntryView(entry: entry).privacySensitive()
        }
        .configurationDisplayName("LH2GPX")
        .description(WidgetStr.widgetDescription)
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
#endif
