import Combine
import CoreData
import LH2GPXCore
import Charts
import SwiftData
import SwiftUI

/// Statistik: Kennzahlen, Monatsverlauf, Fortbewegung, Wochentage, Rekorde und KI-Rückblick.
struct StatsView: View {
    @Environment(\.motionPolicy) private var motion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var refreshing = false
    @State private var refreshFailed = false
    @State private var loadingRequest: UUID?
    @State private var diskPreview: StatsModel.CachedTotals?
    @State private var dayCache: StatsModel.DashboardCache?
    @State private var dirtyIDs: Set<PersistentIdentifier>?
    @State private var pendingRefresh = false
    @State private var lastCompleted: Date?
    @State private var selectedActivity: String?
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var year: Int?
    @State private var snapshot: StatsModel?
    @State private var revision = 0
    @State private var failed = false
    @State private var years: [Int] = []
    @State private var cache: [Int: StatsModel] = [:]
    @State private var previews: [Int: StatsModel] = [:]
    @State private var cacheValid = false
    @State private var monthMetric: MonthMetric = .distance
    @State private var selectedMonth: Date?
    @State private var showAllMonths = false
    @State private var selectedWeekday: String?

    private enum MonthMetric: String, CaseIterable {
        case distance, cumulative, days, moving
        var title: LocalizedStringKey {
            switch self {
            case .distance: "Strecke"
            case .cumulative: "Kumulierte Strecke"
            case .days: "Erfasste Tage"
            case .moving: "Tage mit Strecke"
            }
        }
        var isDistance: Bool { self == .distance || self == .cumulative }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if failed {
                    Button("Erneut versuchen") { revision += 1 }
                        .padding()
                } else if let stats = snapshot, stats.years.isEmpty {
                    if refreshing || ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning {
                        MotionLoadingLabel(title: "Statistik wird aktualisiert …").padding()
                    } else if refreshFailed {
                        Button("Aktualisierung fehlgeschlagen · erneut versuchen") { invalidate() }.padding()
                    } else {
                        NoDataView(title: "Noch keine Statistik", symbol: "chart.bar")
                            .accessibilityIdentifier("stats.empty")
                            .padding(.top, Theme.Spacing.xxl)
                    }
                } else if snapshot == nil, let cached = diskPreview {
                    VStack(alignment:.leading,spacing:Theme.Spacing.m) {
                        MotionLoadingLabel(title:"Letzte Auswertung · wird überprüft …")
                        Text(cached.date.formatted()).font(.caption).foregroundStyle(Theme.ink2)
                        StatValue(title:"Strecke · letzter Stand",value:Formatting.distance(cached.meters))
                        StatValue(title:"Erfasste Tage",value:cached.dayCount.formatted())
                    }.frame(maxWidth:.infinity,alignment:.leading).cardStyle().padding()
                } else if let stats = snapshot {
                    LazyVStack(spacing: Theme.Spacing.m) {
                        if refreshing || ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning {
                            MotionLoadingLabel(title: "Statistik wird aktualisiert …")
                                .frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                        } else if refreshFailed {
                            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                                Text("Letzte Auswertung · nicht aktuell").font(.caption).foregroundStyle(Theme.ink2)
                                Button("Aktualisierung fehlgeschlagen · erneut versuchen") { invalidate() }
                            }.frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                        }
                        overview(stats)
                        if stats.detailsReady { qualitySummary(stats) }
                        else {
                            Text("Entfernungen sind noch ungeprüfte gespeicherte Werte. Die Diagramme folgen nach der Plausibilitätsprüfung.")
                                .font(.caption).foregroundStyle(Theme.ink2).cardStyle()
                        }
                        NavigationLink {
                            WrappedView(yearlySnapshots: cacheValid ? cache : [:])
                        } label: {
                            Label("LH2GPX Wrapped", systemImage: "sparkles.rectangle.stack")
                                .font(.display(.headline))
                                .frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                        }.buttonStyle(MotionPressStyle()).accessibilityIdentifier("stats.wrapped")
                        ReviewCard()
                        if stats.detailsReady {
                            monthsCard(stats)
                            yearComparisonCard(stats)
                        }
                        NavigationLink {
                            QualityInspector()
                        } label: {
                            Label(Locale.current.language.languageCode == .german ? "Datenqualität · alle Jahre" : "Data quality · all years", systemImage: "checkmark.shield")
                                .frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                        }
                        if stats.detailsReady {
                            weekdayCard(stats)
                            recordsCard(stats)
                            activitiesCard(stats)
                            placesCard(stats)
                        } else {
                            MotionLoadingLabel(title: "Orte und Wege werden ausgewertet …")
                            .frame(maxWidth: .infinity)
                            .cardStyle()
                        }
                    }
                    .padding(Theme.Spacing.l)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .overlay {
                if snapshot == nil && diskPreview == nil && !failed {
                    if ImportCoordinator.shared.busy { Text("Statistik wird nach dem Import aktualisiert.").padding() }
                    else if ImportCoordinator.shared.benchmarkRunning { Text("Statistik wird nach dem Benchmark aktualisiert.").padding() }
                    else { DeferredMapStatsProgress(title: "Statistik wird geladen …") }
                }
            }
            .navigationTitle("Statistik")
            .refreshable { invalidate() }
            .task(id: revision) { await reload() }
            .onChange(of: year) {
                snapshot = cache[year ?? 0] ?? previews[year ?? 0]
                diskPreview = nil
                selectedMonth = nil
                selectedWeekday = nil
                selectedActivity = nil
                // Changing the year must not hide a failed refresh or falsely
                // mark an older cache as current.
                if snapshot == nil && loadingRequest == nil { invalidate() }
            }
            .onChange(of: phase) { if phase == .active, lastCompleted.map({ Date.now.timeIntervalSince($0) > 60 }) ?? true { invalidate() } }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { notification in
                if !DataResetCoordinator.shared.busy && !ImportCoordinator.shared.busy { invalidate(updated: Self.updatedOnly(notification)) }
            }
            .onChange(of:DataResetCoordinator.shared.busy) { _, busy in
                if busy {
                    cacheValid = false; cache = [:]; previews = [:]; dayCache = nil
                    dirtyIDs = nil; snapshot = nil; diskPreview = nil
                    loadingRequest = nil; pendingRefresh = false; revision += 1
                } else { invalidate() }
            }
            .onChange(of:ImportCoordinator.shared.busy) { _, busy in
                if busy {
                    cacheValid = false; dayCache = nil; dirtyIDs = nil
                    diskPreview = nil; try? StatsModel.CachedTotals.clear()
                    pendingRefresh = false; loadingRequest = nil; revision += 1
                } else { invalidate() }
            }
            .onChange(of: ImportCoordinator.shared.benchmarkRunning) { _, busy in
                if busy {
                    pendingRefresh = false; loadingRequest = nil; revision += 1
                } else { invalidate() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).receive(on: RunLoop.main)) { _ in invalidate() }
            .navigationDestination(for: PersistentIdentifier.self) { id in
                StatsDayDestination(id: id)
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

    private static func updatedOnly(_ notification: Notification) -> Set<PersistentIdentifier>? {
        func ids(_ key:ModelContext.NotificationKey) -> Set<PersistentIdentifier>? {
            if let value = notification.userInfo?[key.rawValue] as? Set<PersistentIdentifier> { return value }
            if let value = notification.userInfo?[key.rawValue] as? [PersistentIdentifier] { return Set(value) }
            return nil
        }
        // Missing metadata is never interpreted as an empty change set.
        guard let inserted = ids(.insertedIdentifiers), inserted.isEmpty,
              let deleted = ids(.deletedIdentifiers), deleted.isEmpty,
              let updated = ids(.updatedIdentifiers), !updated.isEmpty else { return nil }
        return updated
    }

    private func invalidate(updated: Set<PersistentIdentifier>? = nil) {
        if cacheValid { dirtyIDs = updated }
        else if let old = dirtyIDs, let updated { dirtyIDs = old.union(updated) }
        else { dirtyIDs = nil }
        cacheValid = false
        diskPreview = nil
        try? StatsModel.CachedTotals.clear()
        refreshing = snapshot != nil
        refreshFailed = false
        if loadingRequest != nil { pendingRefresh = true; return }
        guard !DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy, !ImportCoordinator.shared.benchmarkRunning else { return }
        revision += 1
    }

    private func reload() async {
        guard !DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy, !ImportCoordinator.shared.benchmarkRunning else { return }
        let requested = revision
        let token = UUID()
        failed = false
        refreshFailed = false
        if cacheValid, let cached = cache[year ?? 0] {
            snapshot = cached; refreshing = false; return
        }
        refreshing = snapshot != nil
        loadingRequest = token
        pendingRefresh = false
        let updated = dirtyIDs
        dirtyIDs = []
        defer {
            if loadingRequest == token {
                loadingRequest = nil; refreshing = false
                if Task.isCancelled {
                    // In-flight update IDs were consumed but not committed.
                    // Retry with a full scan on the next appearance.
                    cacheValid = false; dayCache = nil; dirtyIDs = nil
                }
                if pendingRefresh && !Task.isCancelled && !ImportCoordinator.shared.busy && !ImportCoordinator.shared.benchmarkRunning {
                    pendingRefresh = false; revision += 1
                }
            }
        }
        do {
            try await Task.sleep(for: .milliseconds(100))
            // Only scan the scalar preview on cold start. Keep a completed
            // snapshot (marked stale) visible across subsequent refreshes.
            if cache.isEmpty {
                let stored = await Task.detached(priority:.utility) { StatsModel.CachedTotals.read() }.value
                try Task.checkCancellation()
                guard requested == revision else { return }
                if year == nil && !pendingRefresh { diskPreview = stored }
                let raw = try await StatsModel.prepareDashboard(container: context.container)
                try Task.checkCancellation()
                guard requested == revision else { return }
                previews = raw
                years = raw[0]?.years ?? []
                if let year, !years.contains(year) { self.year = nil }
                snapshot = raw[year ?? 0] ?? raw[0]
                diskPreview = nil
            }
            let dashboard = try await StatsModel.completeDashboard(container:context.container,previous:dayCache,updated:updated)
            let result = dashboard.snapshots
            try Task.checkCancellation()
            guard requested == revision else { return }
            dayCache = dashboard.cache
            cache = result; previews.removeAll()
            years = result[0]?.years ?? []
            if let year, !years.contains(year) { self.year = nil }
            snapshot = result[year ?? 0] ?? result[0]
            lastCompleted = .now
            cacheValid = !pendingRefresh
            if cacheValid, let overall = result[0], overall.dayCount > 0 {
                StatsModel.CachedTotals.store(overall)
            } else if result[0]?.dayCount == 0 { try? StatsModel.CachedTotals.clear() }
        } catch {
            if !Task.isCancelled, requested == revision {
                cacheValid = false; dayCache = nil; dirtyIDs = nil
                diskPreview = nil
                if snapshot == nil { failed = true } else { refreshFailed = true }
            }
        }
    }

    /// Dieses Jahr gegen das Vorjahr, aufsummiert.
    @ViewBuilder
    private func yearComparisonCard(_ stats: StatsModel) -> some View {
        let calendar = Calendar.current
        let current = stats.currentYear
        let previous = current - 1
        let thisYear = stats.thisYear
        let lastYear = stats.lastYear
        if (lastYear.last?.meters ?? 0) > 0 || (thisYear.last?.meters ?? 0) > 0 {
            let now = thisYear.last?.meters ?? 0
            let then = stats.previousMeters
            card("Vergleich mit dem Vorjahr", symbol: "chart.line.uptrend.xyaxis") {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    if then > 0 {
                        let change = (now - then) / then
                        let isCurrent = current == calendar.component(.year, from: .now)
                        Group {
                            if change >= 0 {
                                if isCurrent { Text("\(Formatting.percent(change)) mehr als \(String(previous)) bis heute") }
                                else { Text("\(Formatting.percent(change)) mehr als \(String(previous))") }
                            } else {
                                if isCurrent { Text("\(Formatting.percent(-change)) weniger als \(String(previous)) bis heute") }
                                else { Text("\(Formatting.percent(-change)) weniger als \(String(previous))") }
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

    private func qualitySummary(_ stats: StatsModel) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label("Plausibilitätsprüfung", systemImage: "checkmark.shield").font(.display(.headline))
                .accessibilityIdentifier("stats.checked")
            Text("Statistik aus gespeicherten Wegen, ohne markierte Extremwerte und byte-identische Mehrfachwege. Originaldaten unverändert.")
                .font(.caption).foregroundStyle(Theme.ink2)
            if abs(stats.rawTotalMeters - stats.totalMeters) > 1 {
                record("Gespeicherte Tagessummen", Formatting.distance(stats.rawTotalMeters), detail: nil)
            }
            if stats.excludedTracks > 0 { record("Ausgeschlossene Wege", stats.excludedTracks.formatted(), detail: nil) }
            if stats.duplicateTracks > 0 { record("Identische Mehrfachwege", stats.duplicateTracks.formatted(), detail: nil) }
            if stats.duplicateDays > 0 { record("Zusätzliche Tagesdatensätze", stats.duplicateDays.formatted(), detail: nil) }
            if stats.unverifiedTracks > 0 { record("Ohne prüfbare Dauer", stats.unverifiedTracks.formatted(), detail: nil) }
            if stats.unresolvedDays > 0 { record("Tage ohne zugehörige Wege", stats.unresolvedDays.formatted(), detail: nil) }
            Text("Grenze: 1.200 km/h im Durchschnitt. Fehlende Zeitangaben bleiben enthalten und sind ungeprüft.")
                .font(.caption2).foregroundStyle(Theme.ink2)
        }.frame(maxWidth: .infinity, alignment: .leading).cardStyle()
    }

    private func overview(_ stats: StatsModel) -> some View {
        LazyVGrid(columns: Array(repeating:GridItem(.flexible()),count:typeSize.isAccessibilitySize ? 1 : 2), spacing: Theme.Spacing.m) {
            tile(stats.detailsReady ? "Strecke" : "Strecke · ungeprüft", Formatting.distance(stats.totalMeters), symbol: "point.topleft.down.to.point.bottomright.curvepath")
            tile("Tage", stats.dayCount.formatted(), symbol: "calendar")
            tile(stats.detailsReady ? "Ø pro Tag" : "Ø pro Tag · ungeprüft", Formatting.distance(stats.averageMeters), symbol: "divide")
            tile("Orteinträge", stats.detailsReady ? stats.visitCount.formatted() : "…", symbol: "mappin.and.ellipse")
            tile("Wege", stats.detailsReady ? stats.trackCount.formatted() : "…", symbol: "point.topleft.down.to.point.bottomright.curvepath")
            tile("Routenpunkte", stats.detailsReady ? stats.pointCount.formatted() : "…", symbol: "location.fill")
        }
    }

    private func monthValue(_ month: StatsRollup.HistoryMonth) -> Double {
        switch monthMetric {
        case .distance: Formatting.distanceValue(month.meters)
        case .cumulative: Formatting.distanceValue(month.cumulativeMeters)
        case .days: Double(month.recordedDays)
        case .moving: Double(month.movingDays)
        }
    }

    private func monthsCard(_ stats: StatsModel) -> some View {
        let allMonths = stats.historyMonths
        let cutoff = allMonths.last.flatMap { Calendar.current.date(byAdding: .month, value: -23, to: $0.month) }
        let recent = allMonths.filter { month in cutoff.map { month.month >= $0 } ?? true }
        let canNarrow = recent.count < allMonths.count
        let months = showAllMonths || !canNarrow ? allMonths : recent
        let selected = selectedMonth.flatMap { date in months.first { Calendar.current.isDate($0.month, equalTo: date, toGranularity: .month) } }
        return card("Monatsverlauf", symbol: "chart.bar.fill") {
            Picker("Kennzahl", selection: $monthMetric) {
                ForEach(MonthMetric.allCases, id: \.self) { metric in
                    Text(metric.title).tag(metric)
                }
            }
            .pickerStyle(.menu)
            if canNarrow {
                Toggle("Gesamten Monatsverlauf anzeigen", isOn: $showAllMonths)
                    .font(.subheadline)
                if !showAllMonths {
                    Text("Letzte 24 Monate im Datenbestand. Gesamtsummen bleiben unverändert.")
                        .font(.caption).foregroundStyle(Theme.ink2)
                }
            }
            if monthMetric == .cumulative {
                Text("Kumulierte Strecke seit Beginn des gewählten Statistikzeitraums.")
                    .font(.caption).foregroundStyle(Theme.ink2)
            }
            Chart {
                ForEach(months) { month in
                    if monthMetric == .cumulative {
                        LineMark(x: .value("Monat", month.month), y: .value("Strecke", monthValue(month)))
                            .foregroundStyle(Theme.accent)
                    } else {
                        BarMark(x: .value("Monat", month.month, unit: .month), y: .value("Wert", monthValue(month)))
                            .foregroundStyle(Theme.accent.opacity(selected == nil || selected?.id == month.id ? 1 : 0.35))
                            .cornerRadius(3)
                    }
                }
                if let selected {
                    RuleMark(x: .value("Monat", selected.month)).foregroundStyle(Theme.ink2)
                }
            }
            .chartXSelection(value: Binding(get: { selectedMonth }, set: { value in
                selectedMonth = value.flatMap { Calendar.current.dateInterval(of: .month, for: $0)?.start }
            }))
            .onChange(of: showAllMonths) { selectedMonth = nil }
            .animation(motion.charts ? motion.animation(.content) : nil, value: monthMetric)
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
            .chartYAxisLabel(monthMetric.isDistance ? Formatting.distanceUnitSymbol : "Tage")
            .frame(height: typeSize.isAccessibilitySize ? 250 : 210)
            Picker("Monat auswählen", selection: $selectedMonth) {
                Text("Monat auswählen").tag(Date?.none)
                ForEach(months) { month in
                    Text(month.month, format: .dateTime.month(.wide).year()).tag(Date?.some(month.month))
                }
            }
            .pickerStyle(.menu)
            if let selected {
                record("Strecke", Formatting.distance(selected.meters), detail: nil)
                record("Kumulierte Strecke", Formatting.distance(selected.cumulativeMeters), detail: nil)
                record("Erfasste Tage", selected.recordedDays.formatted(), detail: nil)
                record("Tage mit Strecke", selected.movingDays.formatted(), detail: nil)
                NavigationLink {
                    StatsMonthDestination(month: selected.month)
                } label: { Label("Tage dieses Monats", systemImage: "calendar") }
            }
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
                    .foregroundStyle(Theme.accent.opacity(selectedActivity == nil || selectedActivity == activity.name ? 1 : 0.35).gradient)
                    .cornerRadius(4)
                    .annotation(position: .trailing) {
                        Text(Formatting.distance(activity.meters))
                            .font(.caption2)
                            .foregroundStyle(Theme.ink2)
                    }
                }
                .chartXAxis(.hidden)
                .chartYSelection(value: $selectedActivity)
                .frame(height: CGFloat(activities.count) * 34 + 10)
                Picker("Verkehrsmittel auswählen", selection: $selectedActivity) {
                    Text("Alle").tag(String?.none)
                    ForEach(activities) { activity in
                        Text(activity.name).tag(String?.some(activity.name))
                    }
                }
                .pickerStyle(.menu)
                if let activity = activities.first(where: { $0.name == selectedActivity }) {
                    record("Strecke", Formatting.distance(activity.meters), detail: activity.name)
                }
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
                .foregroundStyle(Theme.contour.opacity(selectedWeekday == nil || selectedWeekday == day.label ? 1 : 0.35).gradient)
                .cornerRadius(4)
            }
            .chartXSelection(value: $selectedWeekday)
            .chartYAxisLabel(Formatting.distanceUnitSymbol)
            .frame(height: 140)
            if let selected = stats.weekdays.first(where: { $0.label == selectedWeekday }) {
                record("Ø pro Tag", Formatting.distance(selected.averageMeters), detail: selected.label)
            }
        }
    }

    private func recordsCard(_ stats: StatsModel) -> some View {
        let streaks = stats.streaks
        return card("Rekorde", symbol: "trophy.fill") {
            VStack(spacing: Theme.Spacing.m) {
                if let day = stats.longestDay {
                    if let id = stats.longestID {
                        NavigationLink(value: id) {
                            record("Längster Tag", Formatting.distance(day.distanceMeters), detail: day.date.formatted(date: .abbreviated, time: .omitted))
                        }
                    } else {
                        record("Längster Tag", Formatting.distance(day.distanceMeters), detail: day.date.formatted(date: .abbreviated, time: .omitted))
                    }
                }
                if let track = stats.longestTrack {
                    record("Längster Weg", Formatting.distance(track.distanceMeters),
                           detail: track.name)
                }
                record("Längste Serie", String(localized: "\(streaks.longest) Tage"), detail: nil)
                record("Aktuelle Serie", String(localized: "\(streaks.current) Tage"), detail: nil)
            }
        }
    }

    @ViewBuilder
    private func placesCard(_ stats: StatsModel) -> some View {
        let places = stats.places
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
                .contentTransition(motion.charts ? .numericText() : .identity)
                .animation(motion.charts ? motion.animation(.numeric) : nil, value: value)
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
    @Environment(\.motionPolicy) private var motion
    @Environment(\.modelContext) private var context
    @State private var period: ReviewService.Period = .week
    @State private var text: String?
    @State private var isGenerating = false
    @State private var failed = false

    var body: some View {
        Group {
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
                    .disabled(isGenerating)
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
            .motionFeedback(.success, trigger: text, enabled: motion.haptics) { _, new in new != nil }
        }
    }

    private func generate() async {
        isGenerating = true
        failed = false
        defer { isGenerating = false }
        do {
            let result = try await ReviewService.review(container: context.container, period: period)
            withAnimation(motion.animation(.content)) { text = result }
        } catch {
            failed = true
        }
    }
}

private struct StatsMonthDestination: View {
    @Query private var days: [Day]
    private let month: Date

    init(month: Date) {
        self.month = month
        let end = Calendar.current.date(byAdding: .month, value: 1, to: month) ?? month
        _days = Query(filter: #Predicate<Day> { $0.date >= month && $0.date < end },
                      sort: \Day.date, order: .reverse)
    }

    var body: some View {
        List(days) { day in
            NavigationLink(value: day.persistentModelID) {
                HStack {
                    Text(day.date, format: .dateTime.day().month().year())
                    Spacer()
                    Text(Formatting.distance(day.distanceMeters))
                }
            }
        }
        .navigationTitle(month.formatted(.dateTime.month(.wide).year()))
    }
}

private struct StatsDayDestination: View {
    @Query private var matches: [Day]
    init(id: PersistentIdentifier) {
        _matches = Query(filter: #Predicate<Day> { $0.persistentModelID == id })
    }

    var body: some View {
        if let day = matches.first { DayDetailView(day: day) }
        else { NoDataView(title: "Noch keine Statistik", symbol: "chart.bar") }
    }
}

/// Keep the screen full width even when a short load has no visible content.
struct DeferredMapStatsProgress: View {
    @Environment(\.motionPolicy) private var motion
    let title: LocalizedStringKey
    @State private var visible = false

    var body: some View {
        Color.clear
            .overlay {
                if visible {
                    MotionLoadingLabel(title: title)
                        .padding(Theme.Spacing.l)
                        .cardStyle()
                        .transition(.opacity)
                }
            }
            .allowsHitTesting(false)
            .task {
                do { try await Task.sleep(for: .milliseconds(200)) }
                catch { return }
                guard !Task.isCancelled else { return }
                withAnimation(motion.animation(.content)) { visible = true }
            }
    }
}
