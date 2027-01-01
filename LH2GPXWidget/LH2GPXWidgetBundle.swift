import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct LH2GPXWidgetBundle: WidgetBundle {
    var body: some Widget {
        RecordingLiveActivity()
        RecordingWidget()
        DistanceWidget()
        RouteWidget()
        GoalsWidget()
        CalendarWidget()
        MemoryWidget()
        if #available(iOS 18.0, *) {
            StartControl()
            PauseControl()
            StopControl()
        }
    }
}

// MARK: - Live Activity

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingAttributes.self) { context in
            ActivityPresentation(context: context)
                .activityBackgroundTint(Color(red: 0.06, green: 0.22, blue: 0.17))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "lh2gpx://aufnahme"))
        } dynamicIsland: { context in
            let state = context.state
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        ActivityHeadline(state: state, stale: stale)
                        Text(state.distanceText).font(.title2.bold()).monospacedDigit().contentTransition(.numericText())
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Dauer").font(.caption).foregroundStyle(.secondary)
                        RunningTime(since: state.clockStart(context.attributes.startedAt), end: state.clockEnd)
                            .font(.title3.weight(.semibold)).multilineTextAlignment(.trailing)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) { IslandBottom(state: state) }
            } compactLeading: {
                Image(systemName: state.symbol(stale: stale)).foregroundStyle(state.color(stale: stale))
                    .accessibilityLabel(state.headline(stale: stale))
            } compactTrailing: {
                IslandCompact(startedAt: context.attributes.startedAt, state: state)
            } minimal: {
                Image(systemName: state.symbol(stale: stale)).foregroundStyle(state.color(stale: stale))
                    .accessibilityLabel(state.headline(stale: stale))
            }
            .keylineTint(state.color(stale: stale))
            .widgetURL(URL(string: "lh2gpx://aufnahme"))
        }
        .alsoOnWatch()
    }
}

private extension WidgetConfiguration {
    /// From iOS 18 on a view of our own on Apple Watch and in CarPlay instead of the Dynamic Island parts.
    func alsoOnWatch() -> some WidgetConfiguration {
        if #available(iOS 18.0, *) { return supplementalActivityFamilies([.small]) } else { return self }
    }
}

private struct ActivityPresentation: View {
    let context: ActivityViewContext<RecordingAttributes>

    var body: some View {
        if #available(iOS 18.0, *) { ByFamily(context: context) } else { card }
    }

    private var card: some View {
        ActivityCard(startedAt: context.attributes.startedAt, state: context.state, stale: context.isStale)
    }

    @available(iOS 18.0, *)
    private struct ByFamily: View {
        let context: ActivityViewContext<RecordingAttributes>
        @Environment(\.activityFamily) private var family

        var body: some View {
            if family == .small {
                ActivitySmall(startedAt: context.attributes.startedAt, state: context.state, stale: context.isStale)
            } else {
                ActivityCard(startedAt: context.attributes.startedAt, state: context.state, stale: context.isStale)
            }
        }
    }
}

// MARK: - Widgets

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let data: WidgetSnapshot?
    var period: DistancePeriod = .week
    var moment: WidgetMoment { WidgetMoment(date: date, data: data) }

    /// Now and right after midnight, when "today" starts anew. The app asks for everything else.
    static func timeline(period: DistancePeriod = .week) -> Timeline<SnapshotEntry> {
        let data = WidgetSnapshot.load()
        let now = Date()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now.addingTimeInterval(86400)
        return Timeline(entries: [SnapshotEntry(date: now, data: data, period: period),
                                  SnapshotEntry(date: midnight, data: data, period: period)],
                        policy: .after(midnight.addingTimeInterval(60)))
    }

    static func example(_ period: DistancePeriod = .week) -> SnapshotEntry {
        SnapshotEntry(date: Date(), data: .example(), period: period)
    }
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { .example() }
    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? .example() : SnapshotEntry(date: Date(), data: WidgetSnapshot.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        completion(SnapshotEntry.timeline())
    }
}

struct RecordingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.roeber.lh2gpx.recording", provider: SnapshotProvider()) { entry in
            ByFamily { RecordingWidgetView(moment: entry.moment, family: $0) }
                .containerBackground(WidgetStyle.night, for: .widget)
                .widgetURL(URL(string: "lh2gpx://aufnahme"))
        }
        .configurationDisplayName("Aufnahme")
        .description("Aufnahme starten und stoppen, mit Dauer und Strecke.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct RouteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.roeber.lh2gpx.route", provider: SnapshotProvider()) { entry in
            ByFamily { RouteWidgetView(moment: entry.moment, family: $0) }
                .containerBackground(WidgetStyle.night, for: .widget)
                .widgetURL(URL(string: "lh2gpx://karte"))
        }
        .configurationDisplayName("Letzte Strecke")
        .description("Form, Länge und Dauer deiner letzten Strecke.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct GoalsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.roeber.lh2gpx.goals", provider: SnapshotProvider()) { entry in
            ByFamily { GoalsWidgetView(moment: entry.moment, family: $0) }
                .containerBackground(WidgetStyle.night, for: .widget)
                .widgetURL(URL(string: "lh2gpx://statistik"))
        }
        .configurationDisplayName("Ziele")
        .description("Wie weit du diese Woche und diesen Monat bist.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct CalendarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.roeber.lh2gpx.calendar", provider: SnapshotProvider()) { entry in
            ByFamily { CalendarWidgetView(moment: entry.moment, family: $0) }
                .containerBackground(WidgetStyle.night, for: .widget)
                .widgetURL(URL(string: "lh2gpx://statistik"))
        }
        .configurationDisplayName("Aktive Tage")
        .description("Jeder Tag ein Feld: je heller, desto weiter.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct MemoryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.roeber.lh2gpx.memory", provider: SnapshotProvider()) { entry in
            ByFamily { MemoryWidgetView(moment: entry.moment, family: $0) }
                .containerBackground(WidgetStyle.night, for: .widget)
                .widgetURL(memoryLink(entry))
        }
        .configurationDisplayName("Rückblick")
        .description("Dein Weg von heute in einem früheren Jahr.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}

private func memoryLink(_ entry: SnapshotEntry) -> URL? {
    guard let day = entry.moment.data?.memory(on: entry.date)?.day else { return URL(string: "lh2gpx://statistik") }
    let parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
    return URL(string: String(format: "lh2gpx://tag?%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0))
}

enum PeriodChoice: String, AppEnum {
    case week, month, year
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Zeitraum"
    static let caseDisplayRepresentations: [PeriodChoice: DisplayRepresentation] = [
        .week: "7 Tage", .month: "30 Tage", .year: "Jahr (mit Webkonto)"
    ]
    var period: DistancePeriod { DistancePeriod(rawValue: rawValue) ?? .week }
}

struct DistanceChoice: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Zeitraum wählen"
    @Parameter(title: "Zeitraum", default: .week) var period: PeriodChoice
}

struct DistanceProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry { .example() }
    func snapshot(for configuration: DistanceChoice, in context: Context) async -> SnapshotEntry {
        context.isPreview ? .example(configuration.period.period)
            : SnapshotEntry(date: Date(), data: WidgetSnapshot.load(), period: configuration.period.period)
    }
    func timeline(for configuration: DistanceChoice, in context: Context) async -> Timeline<SnapshotEntry> {
        SnapshotEntry.timeline(period: configuration.period.period)
    }
}

struct DistanceWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "de.roeber.lh2gpx.distance", intent: DistanceChoice.self, provider: DistanceProvider()) { entry in
            ByFamily { DistanceWidgetView(moment: entry.moment, family: $0, period: entry.period) }
                .containerBackground(WidgetStyle.night, for: .widget)
                .widgetURL(URL(string: "lh2gpx://statistik"))
        }
        .configurationDisplayName("Kilometer")
        .description("Deine Strecke in 7 Tagen, 30 Tagen oder im ganzen Jahr.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct ByFamily<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    @ViewBuilder let content: (WidgetFamily) -> Content
    var body: some View { content(family) }
}

// MARK: - Control Center, Lock Screen buttons and Action button

@available(iOS 18.0, *)
struct StartControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "de.roeber.lh2gpx.start") {
            ControlWidgetButton(action: StartRecordingIntent()) { Label("Aufnahme starten", systemImage: "record.circle") }
        }
        .displayName("Aufnahme starten")
        .description("Öffnet LH2GPX und startet eine Aufnahme.")
    }
}

@available(iOS 18.0, *)
struct PauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "de.roeber.lh2gpx.pause") {
            ControlWidgetButton(action: PauseRecordingIntent()) { Label("Pause und Weiter", systemImage: "playpause.circle") }
        }
        .displayName("Pause und Weiter")
        .description("Pausiert die laufende Aufnahme oder setzt sie fort.")
    }
}

@available(iOS 18.0, *)
struct StopControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "de.roeber.lh2gpx.stop") {
            ControlWidgetButton(action: StopRecordingIntent()) { Label("Aufnahme stoppen", systemImage: "stop.circle") }
        }
        .displayName("Aufnahme stoppen")
        .description("Beendet die laufende Aufnahme.")
    }
}
