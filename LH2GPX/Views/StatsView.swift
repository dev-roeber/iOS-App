import Charts
import SwiftData
import SwiftUI

/// Statistik: Kennzahlen, Monatsverlauf, Fortbewegung, Wochentage, Rekorde und KI-Rückblick.
struct StatsView: View {
    @Query(sort: \Day.date, order: .reverse) private var allDays: [Day]
    @State private var year: Int?

    var body: some View {
        NavigationStack {
            ScrollView {
                if allDays.isEmpty {
                    ContentUnavailableView("Noch keine Statistik", systemImage: "chart.bar", description: Text("Importiere Daten unter „Mehr“."))
                        .padding(.top, Theme.Spacing.xxl)
                } else {
                    let stats = StatsModel(days: days)
                    VStack(spacing: Theme.Spacing.m) {
                        ReviewCard(days: allDays)
                        overview(stats)
                        monthsCard(StatsModel(days: allDays))
                        yearComparisonCard(StatsModel(days: allDays))
                        heatmapLink
                        activitiesCard(stats)
                        weekdayCard(stats)
                        recordsCard(stats)
                        placesCard(stats)
                    }
                    .padding(Theme.Spacing.l)
                }
            }
            .background(Theme.background)
            .navigationTitle("Statistik")
            .navigationDestination(for: Day.self) { day in
                DayDetailView(day: day)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AssistantToolbarButton()
                }
                if !years.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Picker("Zeitraum", selection: $year) {
                                Text("Alle Jahre").tag(Int?.none)
                                ForEach(years, id: \.self) { year in
                                    Text(verbatim: "\(year)").tag(Int?.some(year))
                                }
                            }
                        } label: {
                            Label(year.map { "\($0)" } ?? String(localized: "Alle Jahre"), systemImage: "calendar")
                                .labelStyle(.titleAndIcon)
                        }
                    }
                }
            }
        }
    }

    private var years: [Int] {
        Set(allDays.map { Calendar.current.component(.year, from: $0.date) }).sorted(by: >)
    }

    private var days: [Day] {
        guard let year else { return allDays }
        return allDays.filter { Calendar.current.component(.year, from: $0.date) == year }
    }

    /// Dieses Jahr gegen das Vorjahr, aufsummiert.
    @ViewBuilder
    private func yearComparisonCard(_ stats: StatsModel) -> some View {
        let calendar = Calendar.current
        let current = year ?? calendar.component(.year, from: .now)
        let previous = current - 1
        let thisYear = stats.cumulative(year: current)
        let lastYear = stats.cumulative(year: previous)
        if (lastYear.last?.meters ?? 0) > 0 || (thisYear.last?.meters ?? 0) > 0 {
            let today = thisYear.last?.dayOfYear ?? 365
            let now = thisYear.last?.meters ?? 0
            let then = stats.total(year: previous, untilDayOfYear: today)
            card("Vergleich mit dem Vorjahr", symbol: "chart.line.uptrend.xyaxis") {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    if then > 0 {
                        let change = (now - then) / then
                        Group {
                            if change >= 0 {
                                Text("\(Formatting.percent(change)) mehr als \(String(previous)) bis heute")
                            } else {
                                Text("\(Formatting.percent(-change)) weniger als \(String(previous)) bis heute")
                            }
                        }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(change >= 0 ? Theme.accent : Theme.ink2)
                    }
                    Chart {
                        ForEach(lastYear) { value in
                            LineMark(x: .value("Tag", value.dayOfYear), y: .value("Strecke", Formatting.distanceValue(value.meters)))
                                .foregroundStyle(by: .value("Jahr", String(value.year)))
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                        }
                        ForEach(thisYear) { value in
                            LineMark(x: .value("Tag", value.dayOfYear), y: .value("Strecke", Formatting.distanceValue(value.meters)))
                                .foregroundStyle(by: .value("Jahr", String(value.year)))
                                .lineStyle(StrokeStyle(lineWidth: 3))
                        }
                    }
                    .chartForegroundStyleScale([String(previous): Theme.ink2.opacity(0.6), String(current): Theme.accent])
                    .chartXScale(domain: 1...366)
                    .chartXAxis {
                        AxisMarks(values: [1, 91, 182, 274]) { value in
                            AxisValueLabel {
                                if let day = value.as(Int.self),
                                   let date = calendar.date(from: DateComponents(year: current, day: day)) {
                                    Text(date, format: .dateTime.month(.abbreviated))
                                }
                            }
                        }
                    }
                    .chartYAxisLabel(Formatting.distanceUnitSymbol)
                    .frame(height: 180)
                    .accessibilityLabel(Text("Strecke \(String(current)) gegen \(String(previous))"))
                }
            }
        }
    }

    private var heatmapLink: some View {
        NavigationLink {
            HeatmapView(days: days, title: year.map { String($0) } ?? String(localized: "Alle Jahre"))
        } label: {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: "flame.fill")
                    .font(.title2)
                    .foregroundStyle(Color("HeatLine"))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heatmap")
                        .font(.display(.headline))
                        .foregroundStyle(Theme.ink)
                    Text("Alle Wege auf einer Karte, häufige Strecken leuchten")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink2)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(Theme.ink2)
            }
            .cardStyle()
        }
        .buttonStyle(.plain)
    }

    private func overview(_ stats: StatsModel) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.m) {
            tile("Strecke", Formatting.distance(stats.totalMeters), symbol: "point.topleft.down.to.point.bottomright.curvepath")
            tile("Tage", "\(stats.days.count)", symbol: "calendar")
            tile("Ø pro Tag", Formatting.distance(stats.averageMeters), symbol: "divide")
            tile("Orte", "\(stats.visitCount)", symbol: "mappin.and.ellipse")
        }
    }

    private func monthsCard(_ stats: StatsModel) -> some View {
        let months = stats.months()
        return card("Letzte 12 Monate", symbol: "chart.bar.fill") {
            Chart(months) { month in
                BarMark(
                    x: .value("Monat", month.month, unit: .month),
                    y: .value("Strecke", Formatting.distanceValue(month.meters))
                )
                .foregroundStyle(Theme.accent.gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 2)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .chartYAxisLabel(Formatting.distanceUnitSymbol)
            .frame(height: 180)
        }
    }

    @ViewBuilder
    private func activitiesCard(_ stats: StatsModel) -> some View {
        let activities = Array(stats.activities.prefix(8))
        if !activities.isEmpty {
            card("Fortbewegung", symbol: "figure.walk.motion") {
                Chart(activities) { activity in
                    BarMark(
                        x: .value("Strecke", Formatting.distanceValue(activity.meters)),
                        y: .value("Art", activity.name)
                    )
                    .foregroundStyle(Theme.accent.gradient)
                    .cornerRadius(4)
                    .annotation(position: .trailing) {
                        Text(Formatting.distance(activity.meters))
                            .font(.caption2)
                            .foregroundStyle(Theme.ink2)
                    }
                }
                .chartXAxis(.hidden)
                .frame(height: CGFloat(activities.count) * 34 + 10)
            }
        }
    }

    private func weekdayCard(_ stats: StatsModel) -> some View {
        card("Ø Strecke je Wochentag", symbol: "calendar.day.timeline.left") {
            Chart(stats.weekdays) { day in
                BarMark(
                    x: .value("Tag", day.label),
                    y: .value("Strecke", Formatting.distanceValue(day.averageMeters))
                )
                .foregroundStyle(Theme.contour.gradient)
                .cornerRadius(4)
            }
            .chartYAxisLabel(Formatting.distanceUnitSymbol)
            .frame(height: 140)
        }
    }

    private func recordsCard(_ stats: StatsModel) -> some View {
        let streaks = stats.streaks
        return card("Rekorde", symbol: "trophy.fill") {
            VStack(spacing: Theme.Spacing.m) {
                if let day = stats.longestDay {
                    NavigationLink(value: day) {
                        record("Längster Tag", Formatting.distance(day.distanceMeters), detail: day.date.formatted(date: .abbreviated, time: .omitted))
                    }
                }
                if let track = stats.longestTrack {
                    record("Längster Weg", Formatting.distance(track.distanceMeters),
                           detail: track.activityType != nil ? ActivityName.display(for: track.activityType) : track.name)
                }
                record("Längste Serie", String(localized: "\(streaks.longest) Tage"), detail: nil)
                record("Aktuelle Serie", String(localized: "\(streaks.current) Tage"), detail: nil)
            }
        }
    }

    @ViewBuilder
    private func placesCard(_ stats: StatsModel) -> some View {
        let places = stats.topPlaces()
        if !places.isEmpty {
            card("Häufigste Orte", symbol: "mappin.and.ellipse") {
                VStack(spacing: Theme.Spacing.s) {
                    ForEach(places) { place in
                        HStack {
                            Text(place.name).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(verbatim: "\(place.count)×")
                                .monospacedDigit()
                                .foregroundStyle(Theme.ink2)
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
    }

    private func record(_ title: LocalizedStringKey, _ value: String, detail: String?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(Theme.ink)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(Theme.ink2)
                }
            }
            Spacer()
            Text(value)
                .font(.display(.subheadline))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String, symbol: String) -> some View {
        HStack(alignment: .top) {
            StatValue(title: title, value: value)
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .foregroundStyle(Theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func card<Content: View>(_ title: LocalizedStringKey, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Label(title, systemImage: symbol)
                .font(.display(.subheadline))
                .foregroundStyle(Theme.ink)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }
}

/// Rückblick per Apple Intelligence für einen wählbaren Zeitraum.
private struct ReviewCard: View {
    let days: [Day]
    @State private var period: ReviewService.Period = .week
    @State private var text: String?
    @State private var isGenerating = false
    @State private var failed = false

    var body: some View {
        if DaySummaryService.status == .available {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack {
                    Label("Rückblick", systemImage: "sparkles")
                        .font(.display(.subheadline))
                        .foregroundStyle(Theme.accent)
                    Spacer()
                    Picker("Zeitraum", selection: $period) {
                        ForEach(ReviewService.Period.allCases) { period in
                            Text(period.title).tag(period)
                        }
                    }
                    .labelsHidden()
                }
                if let text {
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .transition(.opacity)
                } else if failed {
                    Text("Der Rückblick konnte nicht erstellt werden.")
                        .font(.caption)
                        .foregroundStyle(Theme.ink2)
                }
                Button {
                    Task { await generate() }
                } label: {
                    if isGenerating {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Label(text == nil ? "Rückblick erstellen" : "Neu erstellen", systemImage: "sparkles")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(isGenerating)
            }
            .cardStyle()
            .onChange(of: period) { text = nil }
            .sensoryFeedback(.success, trigger: text)
        }
    }

    private func generate() async {
        isGenerating = true
        failed = false
        defer { isGenerating = false }
        do {
            let result = try await ReviewService.review(of: days, period: period)
            withAnimation { text = result }
        } catch {
            failed = true
        }
    }
}
