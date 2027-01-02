import SwiftUI
import WidgetKit

// Everything the widgets and the Live Activity draw. Also part of the app, so that the
// simulator check can photograph all of it on one page (see WidgetGallery).

enum WidgetStyle {
    static let night = LinearGradient(colors: [Color(red: 0.06, green: 0.22, blue: 0.17), Color(red: 0.10, green: 0.33, blue: 0.24)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
    static let mint = Color(red: 0.435, green: 0.816, blue: 0.561)
}

struct RouteOutline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - side / 2, y: rect.midY - side / 2)
        let points = stride(from: 0, to: values.count - 1, by: 2).map {
            CGPoint(x: origin.x + values[$0] * side, y: origin.y + values[$0 + 1] * side)
        }
        var path = Path()
        if points.count >= 2 { path.addLines(points) }
        return path
    }
}

struct RouteSketch: View {
    let values: [Double]
    var color: Color = WidgetStyle.mint
    var width: CGFloat = 3

    var body: some View {
        RouteOutline(values: values)
            .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            .padding(width)
            .widgetAccentable()
            .accessibilityLabel("Form der Strecke")
    }
}

/// Counts on by itself, without an update from the app.
struct RunningTime: View {
    let since: Date
    var end: Date?

    var body: some View {
        if let end {
            Text(LHFormat.duration(end.timeIntervalSince(since)))
        } else {
            Text(timerInterval: since...since.addingTimeInterval(48 * 3600), countsDown: false).monospacedDigit()
        }
    }
}

struct Metric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption2).opacity(0.7)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

struct StopButton: View {
    var body: some View {
        Button(intent: StopRecordingIntent()) {
            Label("Stopp", systemImage: "stop.fill").font(.subheadline.weight(.semibold)).padding(.horizontal, 4)
        }
        .tint(.red)
        .buttonStyle(.borderedProminent)
        .accessibilityLabel("Aufnahme stoppen")
    }
}

struct PauseButton: View {
    let paused: Bool

    var body: some View {
        Button(intent: PauseRecordingIntent()) {
            Image(systemName: paused ? "play.fill" : "pause.fill").font(.subheadline.weight(.semibold))
        }
        .tint(paused ? WidgetStyle.mint : .gray)
        .buttonStyle(.borderedProminent)
        .accessibilityLabel(paused ? "Aufnahme fortsetzen" : "Aufnahme pausieren")
    }
}

// MARK: - Live Activity

extension RecordingAttributes.ContentState {
    func headline(stale: Bool) -> String {
        if finished != nil { return "Aufnahme beendet" }
        if pausedAt != nil { return "Pausiert" }
        if stale || searching { return "Warte auf GPS" }
        if live { return waiting > 20 ? "Live · \(waiting) warten" : "Live" }
        return profile
    }
    func symbol(stale: Bool) -> String {
        if finished != nil { return "checkmark.circle.fill" }
        if pausedAt != nil { return "pause.circle.fill" }
        if stale || searching { return "location.slash.fill" }
        return live ? "antenna.radiowaves.left.and.right" : "record.circle.fill"
    }
    func color(stale: Bool) -> Color {
        if finished != nil { return WidgetStyle.mint }
        if pausedAt != nil { return .yellow }
        return stale || searching ? .yellow : (live ? .orange : .red)
    }
    /// The running clock leaves out the pauses: it begins later by their length.
    func clockStart(_ start: Date) -> Date { start.addingTimeInterval(pausedSeconds ?? 0) }
    var clockEnd: Date? { finished ?? pausedAt }
    var distanceText: String { LHFormat.distance(distance, miles: miles) }
    var speedText: String { speed.map { LHFormat.speed($0 * 3.6, miles: miles) } ?? "–" }
    var ascentText: String { LHFormat.altitude(ascent, miles: miles) }
    /// Share of the current kilometre or mile.
    var unitShare: Double { (distance / (miles ? 1609.344 : 1000)).truncatingRemainder(dividingBy: 1) }
    var nextUnit: String { "\(Int(distance / (miles ? 1609.344 : 1000)) + 1)" }
}

/// Fills up to the next whole kilometre.
struct UnitProgress: View {
    let state: RecordingAttributes.ContentState

    var body: some View {
        if let ahead = state.ahead { guide(ahead) } else { next }
    }

    /// Following a way matters more than the next kilometre.
    private func guide(_ ahead: Double) -> some View {
        Label(state.beside.map { "\(LHFormat.distance($0, miles: state.miles)) neben dem Weg" } ?? "Noch \(LHFormat.distance(ahead, miles: state.miles))",
              systemImage: state.beside == nil ? "signpost.right.fill" : "arrow.triangle.branch")
            .font(.caption.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(state.beside == nil ? WidgetStyle.mint : .yellow)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var next: some View {
        HStack(spacing: 8) {
            ProgressView(value: min(1, max(0, state.unitShare))).tint(WidgetStyle.mint)
            Text("\(state.miles ? "mi" : "km") \(state.nextUnit)").font(.caption2.weight(.semibold)).monospacedDigit().fixedSize().opacity(0.85)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Noch bis \(state.miles ? "Meile" : "Kilometer") \(state.nextUnit)")
    }
}

/// The closed Dynamic Island: the value chosen in the app.
struct IslandCompact: View {
    let startedAt: Date
    let state: RecordingAttributes.ContentState

    var body: some View {
        Group {
            switch IslandValue(rawValue: state.compact ?? "") ?? .distance {
            case .distance: Text(state.distanceText).contentTransition(.numericText())
            // The running clock would otherwise take the whole width.
            case .time: RunningTime(since: state.clockStart(startedAt), end: state.clockEnd).frame(maxWidth: 56).multilineTextAlignment(.trailing)
            case .speed: Text(state.speedText).contentTransition(.numericText())
            }
        }
        .font(.caption.weight(.semibold)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(WidgetStyle.mint)
    }
}

struct ActivityHeadline: View {
    let state: RecordingAttributes.ContentState
    let stale: Bool

    var body: some View {
        Label(state.headline(stale: stale), systemImage: state.symbol(stale: stale))
            .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(state.color(stale: stale))
    }
}

struct ActivityMetrics: View {
    let state: RecordingAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            Metric(title: "Tempo", value: state.finished == nil ? state.speedText : "–")
            Metric(title: "Aufstieg", value: state.ascentText)
            if let split = state.lastSplit {
                Metric(title: state.miles ? "Letzte mi" : "Letzter km", value: LHFormat.duration(split))
            } else if let altitude = state.altitude { Metric(title: "Höhe", value: LHFormat.altitude(altitude, miles: state.miles)) }
        }
    }
}

/// Lock Screen, StandBy and the banner on phones without Dynamic Island.
struct ActivityCard: View {
    let startedAt: Date
    let state: RecordingAttributes.ContentState
    var stale = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                ActivityHeadline(state: state, stale: stale)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(state.distanceText).font(.title.bold()).monospacedDigit().contentTransition(.numericText())
                    RunningTime(since: state.clockStart(startedAt), end: state.clockEnd).font(.title3.weight(.medium)).opacity(0.85)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                ActivityMetrics(state: state)
                if state.finished == nil { UnitProgress(state: state) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) {
                if !state.route.isEmpty { RouteSketch(values: state.route).frame(width: 70, height: 56) }
                if state.finished == nil {
                    HStack(spacing: 6) { PauseButton(paused: state.pausedAt != nil); StopButton() }
                }
            }
        }
        .padding(14)
        .foregroundStyle(.white)
    }
}

/// Apple Watch and CarPlay: two lines, no button.
struct ActivitySmall: View {
    let startedAt: Date
    let state: RecordingAttributes.ContentState
    var stale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ActivityHeadline(state: state, stale: stale)
            Text(state.distanceText).font(.title2.bold()).monospacedDigit()
            RunningTime(since: state.clockStart(startedAt), end: state.clockEnd).font(.subheadline)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(10)
        .foregroundStyle(.white)
    }
}

/// Lower part of the opened Dynamic Island.
struct IslandBottom: View {
    let state: RecordingAttributes.ContentState

    var body: some View {
        // The round corners of the island cut into the last line.
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                if !state.route.isEmpty { RouteSketch(values: state.route, width: 2.5).frame(width: 46, height: 42) }
                ActivityMetrics(state: state)
                Spacer(minLength: 0)
                if state.finished == nil {
                    PauseButton(paused: state.pausedAt != nil)
                    StopButton().labelStyle(.iconOnly)
                }
            }
            if state.finished == nil { UnitProgress(state: state).padding(.horizontal, 18).padding(.bottom, 4) }
        }
        .padding(.top, 4)
    }
}

// MARK: - Widgets

struct WidgetMoment {
    let date: Date
    let data: WidgetSnapshot?
}

struct RecordingWidgetView: View {
    let moment: WidgetMoment
    let family: WidgetFamily

    private var running: WidgetSnapshot.Recording? { moment.data?.recording }
    private var miles: Bool { moment.data?.miles ?? false }
    private var today: Double { moment.data?.lastDays(1, until: moment.date).first?.metres ?? 0 }

    var body: some View {
        switch family {
        case .accessoryInline:
            if let running {
                Label { RunningTime(since: running.startedAt.addingTimeInterval(running.pausedSeconds ?? 0), end: running.pausedAt) } icon: { Image(systemName: "record.circle.fill") }
            } else {
                Label("Heute \(LHFormat.distance(today, miles: miles))", systemImage: "location.fill")
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: running == nil ? "record.circle" : "record.circle.fill").font(.title3).widgetAccentable()
                    if let running {
                        RunningTime(since: running.startedAt.addingTimeInterval(running.pausedSeconds ?? 0), end: running.pausedAt).font(.caption2).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                    } else {
                        Text("Start").font(.caption2)
                    }
                }
                .padding(4)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label(running == nil ? "LH2GPX" : (running!.pausedAt != nil ? "Pausiert" : running!.live ? "Live" : "Aufnahme"),
                      systemImage: running == nil ? "location.fill" : "record.circle.fill")
                    .font(.caption.weight(.semibold)).widgetAccentable()
                if let running {
                    RunningTime(since: running.startedAt.addingTimeInterval(running.pausedSeconds ?? 0), end: running.pausedAt).font(.headline)
                    Text("\(LHFormat.distance(running.distance, miles: miles)) · \(running.profile)").font(.caption)
                } else {
                    Text("Heute \(LHFormat.distance(today, miles: miles))").font(.headline)
                    Text("Tippen zum Öffnen").font(.caption).opacity(0.8)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            HStack(spacing: 14) {
                main
                if family == .systemMedium { side }
            }
            .foregroundStyle(.white)
        }
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(running == nil ? "Bereit" : (running!.pausedAt != nil ? "Pausiert" : running!.live ? "Live" : "Aufnahme"),
                  systemImage: running == nil ? "mountain.2.fill" : "record.circle.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(running == nil ? WidgetStyle.mint : .orange).widgetAccentable()
            if let running {
                RunningTime(since: running.startedAt.addingTimeInterval(running.pausedSeconds ?? 0), end: running.pausedAt).font(.title2.bold())
                // The timer counts on, the distance is as old as the last update of the widget.
                Text("\(LHFormat.distance(running.distance, miles: miles)) um \(moment.data!.updated.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).opacity(0.85)
            } else {
                Text(LHFormat.distance(today, miles: miles)).font(.title2.bold()).monospacedDigit()
                Text("heute").font(.caption).opacity(0.85)
            }
            Spacer(minLength: 0)
            if running == nil {
                Button(intent: StartRecordingIntent()) {
                    Label("Starten", systemImage: "play.fill").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(WidgetStyle.mint).foregroundStyle(.black)
            } else {
                HStack(spacing: 6) { PauseButton(paused: running?.pausedAt != nil); StopButton().labelStyle(.iconOnly) }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder private var side: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let running {
                if let shape = running.shape, !shape.isEmpty { RouteSketch(values: shape).frame(maxWidth: .infinity, maxHeight: .infinity) }
                else { Metric(title: "Profil", value: running.profile) }
                Metric(title: "Heute", value: LHFormat.distance(today, miles: miles))
            } else if let route = moment.data?.latest {
                Text("Letzte Strecke").font(.caption2).opacity(0.7)
                RouteSketch(values: route.shape).frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("\(LHFormat.distance(route.metres, miles: miles)) · \(LHFormat.duration(route.seconds))").font(.caption)
            } else {
                Text("Noch keine Strecke").font(.caption).opacity(0.8)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct RouteWidgetView: View {
    let moment: WidgetMoment
    let family: WidgetFamily

    private var miles: Bool { moment.data?.miles ?? false }

    var body: some View {
        if let route = moment.data?.latest {
            let day = route.start.formatted(.dateTime.weekday(.abbreviated).day().month())
            if family == .systemMedium {
                HStack(spacing: 14) {
                    RouteSketch(values: route.shape).frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(day).font(.caption.weight(.semibold)).foregroundStyle(WidgetStyle.mint)
                        Text(LHFormat.distance(route.metres, miles: miles)).font(.title2.bold()).monospacedDigit()
                        Metric(title: "Dauer", value: LHFormat.duration(route.seconds))
                        Metric(title: "Aufstieg", value: LHFormat.altitude(route.ascent, miles: miles))
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .foregroundStyle(.white)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    RouteSketch(values: route.shape, width: family == .systemLarge ? 5 : 3).frame(maxWidth: .infinity, maxHeight: .infinity)
                    if family == .systemLarge {
                        HStack(spacing: 18) {
                            Metric(title: day, value: LHFormat.distance(route.metres, miles: miles))
                            Metric(title: "Dauer", value: LHFormat.duration(route.seconds))
                            Metric(title: "Aufstieg", value: LHFormat.altitude(route.ascent, miles: miles))
                        }
                    } else {
                        Text(LHFormat.distance(route.metres, miles: miles)).font(.headline).monospacedDigit()
                        Text("\(day) · \(LHFormat.duration(route.seconds))").font(.caption2).opacity(0.85)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(.white)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").font(.title2).foregroundStyle(WidgetStyle.mint)
                Text("Noch keine Strecke").font(.caption).multilineTextAlignment(.center)
            }
            .foregroundStyle(.white)
        }
    }
}

enum DistancePeriod: String, CaseIterable, Sendable {
    case week, month, year
}

struct DistanceWidgetView: View {
    let moment: WidgetMoment
    let family: WidgetFamily
    var period: DistancePeriod = .week

    private struct Bar { let label: String; let metres: Double; let now: Bool }
    private var miles: Bool { moment.data?.miles ?? false }
    private var title: String {
        switch period {
        case .week: return "7 Tage"
        case .month: return "30 Tage"
        case .year: return String(year?.year ?? Calendar.current.component(.year, from: moment.date))
        }
    }
    /// Numbers of last year must not appear under the new year.
    private var year: WidgetSnapshot.Year? {
        moment.data?.year.flatMap { $0.year == Calendar.current.component(.year, from: moment.date) ? $0 : nil }
    }
    private var bars: [Bar] {
        guard let data = moment.data else { return [] }
        if period == .year {
            let month = Calendar.current.component(.month, from: moment.date)
            return (year?.months ?? []).enumerated().map { index, metres in
                Bar(label: String(Calendar.current.veryShortStandaloneMonthSymbols[index]), metres: metres, now: index + 1 == month)
            }
        }
        let days = data.lastDays(period == .week ? 7 : 30, until: moment.date)
        return days.enumerated().map { index, day in
            Bar(label: period == .week ? day.start.formatted(.dateTime.weekday(.narrow)) : "",
                metres: day.metres, now: index == days.count - 1)
        }
    }
    private var sum: Double { period == .year ? (year?.metres ?? 0) : bars.reduce(0) { $0 + $1.metres } }
    private var needsAccount: Bool { period == .year && year == nil }

    var body: some View {
        switch family {
        case .accessoryInline:
            Label("\(title): \(LHFormat.distance(sum, miles: miles))", systemImage: "chart.bar.fill")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "chart.bar.fill").font(.caption).widgetAccentable()
                    Text(short(sum)).font(.headline).monospacedDigit().minimumScaleFactor(0.6)
                    Text(miles ? "mi" : "km").font(.caption2)
                }
                .lineLimit(1).padding(4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title): \(LHFormat.distance(sum, miles: miles))")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                Text("\(title) · \(LHFormat.distance(sum, miles: miles))").font(.caption.weight(.semibold)).widgetAccentable()
                chart(labels: false)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(title, systemImage: "chart.bar.fill").font(.caption.weight(.bold)).foregroundStyle(WidgetStyle.mint)
                        Text(LHFormat.distance(sum, miles: miles)).font(.title2.bold()).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    if family != .systemSmall, let today = moment.data?.lastDays(1, until: moment.date).first {
                        Metric(title: "Heute", value: LHFormat.distance(today.metres, miles: miles))
                    }
                }
                if needsAccount {
                    Text(moment.data?.paired == true ? "Öffne die App, um das Jahr zu laden." : "Verbinde die App mit dem Webkonto.")
                        .font(.caption).opacity(0.85).lineLimit(3)
                    Spacer(minLength: 0)
                } else {
                    chart(labels: period != .month)
                }
                if family == .systemLarge { totals }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func short(_ metres: Double) -> String {
        let value = metres / (miles ? 1609.344 : 1000)
        return value.formatted(.number.precision(.fractionLength(value < 10 ? 1 : 0)).grouping(.never))
    }

    private func chart(labels: Bool) -> some View {
        let top = max(1, bars.map(\.metres).max() ?? 1)
        return HStack(alignment: .bottom, spacing: bars.count > 12 ? 2 : 5) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                VStack(spacing: 3) {
                    GeometryReader { space in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(bar.now ? Color.orange : WidgetStyle.mint)
                            .opacity(bar.metres > 0 ? 1 : 0.3)
                            .frame(height: max(3, space.size.height * bar.metres / top))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .widgetAccentable(bar.now)
                    }
                    if labels { Text(bar.label).font(.caption2).opacity(0.8) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verlauf \(title)")
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(.white.opacity(0.3))
            HStack(spacing: 18) {
                if let year {
                    Metric(title: "Jahr \(String(year.year))", value: LHFormat.distance(year.metres, miles: miles))
                    Metric(title: "Aktive Tage", value: "\(year.activeDays)")
                    Metric(title: "Serie", value: year.streak == 1 ? "1 Tag" : "\(year.streak) Tage")
                } else if let route = moment.data?.latest {
                    Metric(title: "Letzte Strecke", value: LHFormat.distance(route.metres, miles: miles))
                    Metric(title: "Dauer", value: LHFormat.duration(route.seconds))
                }
            }
            if let total = moment.data?.total { Metric(title: "Insgesamt", value: LHFormat.distance(total, miles: miles)) }
        }
    }
}

// MARK: - Goals, calendar, look-back

struct GoalsWidgetView: View {
    let moment: WidgetMoment
    let family: WidgetFamily

    private struct Goal: Identifiable { let id: String; let metres: Double; let goal: Double; var share: Double { min(1, metres / goal) } }
    private var miles: Bool { moment.data?.miles ?? false }
    private var goals: [Goal] {
        guard let data = moment.data else { return [] }
        return [("Woche", data.goalWeek, true), ("Monat", data.goalMonth, false)].compactMap { name, goal, week in
            goal.map { Goal(id: name, metres: data.sum(ofWeek: week, until: moment.date), goal: max(1, $0)) }
        }
    }

    var body: some View {
        let goals = goals
        switch family {
        case .accessoryCircular:
            if let goal = goals.first {
                Gauge(value: goal.share) { Image(systemName: "target") } currentValueLabel: { Text(goal.share, format: .percent.precision(.fractionLength(0))) }
                    .gaugeStyle(.accessoryCircularCapacity).widgetAccentable()
                    .accessibilityLabel("Ziel \(goal.id)")
            } else {
                ZStack { AccessoryWidgetBackground(); Image(systemName: "target").font(.title2) }.accessibilityLabel("Kein Ziel gesetzt")
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                if goals.isEmpty { Text("Kein Ziel gesetzt").font(.headline) }
                ForEach(goals) { goal in
                    Text("\(goal.id) \(LHFormat.distance(goal.metres, miles: miles))").font(.caption.weight(.semibold))
                    ProgressView(value: goal.share).widgetAccentable()
                }
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        default:
            if goals.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "target").font(.title2).foregroundStyle(WidgetStyle.mint)
                    Text("Setze in der App unter „Statistik“ ein Ziel.").font(.caption).multilineTextAlignment(.center)
                }
                .foregroundStyle(.white)
            } else {
                HStack(spacing: 14) { ForEach(family == .systemSmall ? Array(goals.prefix(1)) : goals) { ring($0) } }
                    .foregroundStyle(.white)
            }
        }
    }

    private func ring(_ goal: Goal) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(.white.opacity(0.16), lineWidth: 10)
                Circle().trim(from: 0, to: goal.share)
                    .stroke(goal.share >= 1 ? Color.orange : WidgetStyle.mint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90)).widgetAccentable()
                VStack(spacing: 0) {
                    if goal.share >= 1 { Image(systemName: "checkmark").font(.title3.bold()) }
                    else { Text(goal.share, format: .percent.precision(.fractionLength(0))).font(.title3.bold()).monospacedDigit() }
                    Text(goal.id).font(.caption2).opacity(0.8)
                }
            }
            .padding(5)
            Text("\(LHFormat.distance(goal.metres, miles: miles)) von \(LHFormat.distance(goal.goal, miles: miles))")
                .font(.caption2).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ziel \(goal.id): \(LHFormat.distance(goal.metres, miles: miles)) von \(LHFormat.distance(goal.goal, miles: miles))")
    }
}

/// The last weeks as squares; the brighter, the longer the way. Same steps as the calendar in the app.
struct CalendarWidgetView: View {
    let moment: WidgetMoment
    let family: WidgetFamily

    private var miles: Bool { moment.data?.miles ?? false }

    var body: some View {
        let weeks = (moment.data ?? WidgetSnapshot(updated: moment.date)).weeks(family == .systemSmall ? 6 : 12, until: moment.date)
        let days = weeks.joined().compactMap { $0 }, active = days.filter { $0.metres > 0 }.count
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label("\(weeks.count) Wochen", systemImage: "calendar").font(.caption.weight(.bold)).foregroundStyle(WidgetStyle.mint)
                Spacer(minLength: 0)
                if family != .systemSmall { Text(LHFormat.distance(days.reduce(0) { $0 + $1.metres }, miles: miles)).font(.caption.weight(.semibold)).monospacedDigit() }
            }
            HStack(spacing: 4) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    VStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 3).fill(color(week[index]))
                                .overlay { if let day = week[index], Calendar.current.isDate(day.start, inSameDayAs: moment.date) {
                                    RoundedRectangle(cornerRadius: 3).strokeBorder(.orange, lineWidth: 1.5) } }
                                .widgetAccentable((week[index]?.metres ?? 0) > 0)
                        }
                    }
                }
            }
            Text(active == 1 ? "1 aktiver Tag" : "\(active) aktive Tage").font(.caption2).opacity(0.85)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(active) aktive Tage in \(weeks.count) Wochen")
    }

    private func color(_ day: WidgetSnapshot.Day?) -> Color {
        guard let day else { return .clear }
        let m = day.metres
        return m <= 0 ? .white.opacity(0.1) : WidgetStyle.mint.opacity(m < 5000 ? 0.35 : m < 15000 ? 0.55 : m < 40000 ? 0.78 : 1)
    }
}

/// "Heute vor einem Jahr".
struct MemoryWidgetView: View {
    let moment: WidgetMoment
    let family: WidgetFamily

    private var miles: Bool { moment.data?.miles ?? false }

    var body: some View {
        if let memory = moment.data?.memory(on: moment.date) {
            if family == .accessoryRectangular {
                VStack(alignment: .leading, spacing: 2) {
                    Label(memory.title, systemImage: "clock.arrow.circlepath").font(.caption.weight(.semibold)).widgetAccentable()
                    Text(LHFormat.distance(memory.metres, miles: miles)).font(.headline)
                }
                .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath").font(.title2).foregroundStyle(WidgetStyle.mint).widgetAccentable()
                    Spacer(minLength: 0)
                    Text(memory.title).font(.caption.weight(.semibold)).lineLimit(2)
                    Text(LHFormat.distance(memory.metres, miles: miles)).font(.title2.bold()).monospacedDigit()
                    Text(memory.day.formatted(date: .abbreviated, time: .omitted)).font(.caption).opacity(0.85)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath").font(.title2)
                Text("Heute kein Weg in früheren Jahren").font(.caption).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
        }
    }
}
