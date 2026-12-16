import Charts
import Combine
import CoreData
import LH2GPXCore
import SwiftData
import SwiftUI

/// A user-selected local recap. A trip is a manually chosen date range, not an
/// inferred trip or a generated story. Nothing is sent to an AI service.
struct WrappedView: View {
    var yearlySnapshots: [Int: StatsModel] = [:]
    private enum Period: String, CaseIterable {
        case year, month, trip
        var title: LocalizedStringKey {
            switch self {
            case .year: "Jahresrückblick"
            case .month: "Monatsrückblick"
            case .trip: "Reiserückblick"
            }
        }
    }
    private struct Request: Equatable {
        let interval: DateInterval
        let id = UUID()
    }
    @Environment(\.modelContext) private var context
    @Environment(\.motionPolicy) private var motion
    @Environment(\.scenePhase) private var scenePhase
    @State private var period = Period.year
    @State private var anchor = Date.now
    @State private var end = Date.now
    @State private var request: Request?
    @State private var result: StatsModel?
    @State private var failed = false
    @State private var page = 0
    @State private var autoplay = false
    @State private var cacheUsable = true
    @State private var resultStale = false

    private var interval: DateInterval? {
        let calendar = Calendar.current
        switch period {
        case .year: return calendar.dateInterval(of: .year, for: anchor)
        case .month: return calendar.dateInterval(of: .month, for: anchor)
        case .trip:
            let start = calendar.startOfDay(for: anchor)
            guard end >= start,
                  let upper = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: end)),
                  upper > start, upper <= (calendar.date(byAdding:.day,value:366,to:start) ?? start) else { return nil }
            return DateInterval(start: start, end: upper)
        }
    }

    var body: some View {
        ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                selection
                if request == nil, !failed {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        Label("Dein persönlicher Rückblick", systemImage: "sparkles.rectangle.stack")
                            .font(.display(.headline))
                        if cacheUsable, period == .year, let stats = yearlySnapshots[Calendar.current.component(.year, from: anchor)] {
                            Text(Formatting.distance(stats.totalMeters)).font(.display(.largeTitle)).foregroundStyle(Theme.accent)
                            Text("\(stats.dayCount) erfasste Tage · \(stats.trackCount) Wege")
                                .font(.subheadline).foregroundStyle(Theme.ink2)
                        }
                        Label("Strecke, Monatsverlauf, Rekorde und Orte", systemImage: "chart.bar.xaxis")
                            .font(.subheadline).foregroundStyle(Theme.ink2)
                        Text("Vier Karten mit deinen vorhandenen Daten. Du bestimmst Zeitraum und Wiedergabe.")
                            .font(.caption).foregroundStyle(Theme.ink2)
                    }.frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                }
                if let result, let request {
                    if result.dayCount == 0 {
                        ContentUnavailableView("Keine Daten im Zeitraum", systemImage: "calendar.badge.exclamationmark")
                    } else {
                        recap(result, request: request).id("wrapped.recap")
                    }
                } else if failed {
                    VStack(alignment:.leading) {
                        Label("Rückblick konnte nicht geladen werden", systemImage: "exclamationmark.triangle")
                        Button("Erneut versuchen") { if let interval { clear(); request = Request(interval:interval) } }
                            .buttonStyle(.glass)
                    }.cardStyle()
                } else if request != nil {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        MotionLoadingLabel(title: "Rückblick wird vorbereitet …")
                        Button("Abbrechen") { clear() }.buttonStyle(.glass)
                    }.frame(maxWidth: .infinity, alignment: .leading).cardStyle()
                }
            }
            .padding(Theme.Spacing.l)
        }
        .onChange(of: result?.dayCount) {
            if let result, result.dayCount > 0 {
                withAnimation(motion.animation(.navigation)) { reader.scrollTo("wrapped.recap", anchor: .top) }
            }
        }
        }
        .background(Theme.background)
        .navigationTitle("LH2GPX Wrapped")
        .task(id: request) {
            guard let request, !ImportCoordinator.shared.busy, !ImportCoordinator.shared.benchmarkRunning else { return }
            do {
                let year = Calendar.current.component(.year, from: request.interval.start)
                let value: StatsModel
                if cacheUsable, Calendar.current.dateInterval(of: .year, for: request.interval.start) == request.interval,
                   let cached = yearlySnapshots[year] {
                    value = cached
                } else {
                    value = try await StatsModel.load(container: context.container, year: nil, interval: request.interval)
                }
                try Task.checkCancellation()
                guard self.request == request else { return }
                result = value
            } catch {
                if !Task.isCancelled, self.request == request { failed = true }
            }
        }
        .task(id: autoplay) {
            guard autoplay else { return }
            while autoplay && page < 3 {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard autoplay, !Task.isCancelled else { return }
                withAnimation(motion.animation(.content)) { page += 1 }
            }
            autoplay = false
        }
        .onChange(of: scenePhase) { _, value in if value != .active { autoplay = false } }
        .onChange(of: motion.level) { _, value in if value < .balanced { autoplay = false } }
        .onDisappear { autoplay = false }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in cacheUsable = false; if request != nil { resultStale = true } }
        .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).receive(on: RunLoop.main)) { _ in cacheUsable = false; if request != nil { resultStale = true } }
        .onChange(of: period) { clear() }
        .onChange(of: anchor) { clear() }
        .onChange(of: end) { clear() }
        .onChange(of: ImportCoordinator.shared.busy) { _, busy in if busy { cacheUsable = false; clear() } }
        .onChange(of: ImportCoordinator.shared.benchmarkRunning) { _, busy in if busy { clear() } }
    }

    private func clear() {
        request = nil; result = nil; failed = false; resultStale = false; page = 0; autoplay = false
    }

    private var selection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Label("Deine Wege im Rückblick", systemImage: "sparkles")
                .font(.display(.title2))
            Picker("Zeitraum", selection: $period) {
                ForEach(Period.allCases, id: \.self) { value in Text(value.title).tag(value) }
            }
            DatePicker(period == .trip ? "Beginn" : "Datum im Zeitraum", selection: $anchor, displayedComponents: .date)
            if period == .trip {
                DatePicker("Ende", selection: $end, displayedComponents: .date)
                Text("Reisezeitraum selbst wählen · bis zu 366 Tage").font(.caption).foregroundStyle(.secondary)
            }
            Button {
                guard let interval else { return }
                clear(); request = Request(interval: interval)
            } label: {
                Label("Rückblick erstellen", systemImage: "play.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("wrapped.create")
            .disabled(interval == nil || (request != nil && result == nil && !failed) || ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning)
            Text("Lokale Auswertung der gespeicherten Daten. Keine KI-Anfrage und kein automatisches Teilen.")
                .font(.caption).foregroundStyle(.secondary)
        }.cardStyle()
    }

    private func recap(_ stats: StatsModel, request: Request) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(request.interval.start.formatted(date: .abbreviated, time: .omitted) + " – " +
                 request.interval.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))
                .font(.subheadline).foregroundStyle(.secondary)
            Text("Momentaufnahme bei Erstellung · Originaldaten unverändert").font(.caption2).foregroundStyle(Theme.ink2)
            if resultStale {
                Label("Daten seit der Erstellung möglicherweise geändert.", systemImage: "arrow.clockwise")
                    .font(.caption).foregroundStyle(Theme.ink2)
                Button("Rückblick aktualisieren") { clear(); self.request = Request(interval: request.interval) }
                    .buttonStyle(.glass)
            }
            HStack(spacing: 5) {
                ForEach(0..<4) { index in
                    Capsule().fill(index <= page ? Theme.accent : Theme.ink2.opacity(0.25)).frame(height: 4)
                }
            }.accessibilityHidden(true)
            Text("Karte \(page + 1) von 4").font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("wrapped.page")
            if stats.excludedTracks > 0 || stats.duplicateTracks > 0 || stats.unverifiedTracks > 0 || stats.unresolvedDays > 0 {
                Text("Plausibilitätsprüfung wie in der Statistik; markierte Extremwerte und identische Mehrfachwege nicht in der Streckensumme.")
                    .font(.caption).foregroundStyle(Theme.ink2)
            }
            pageContent(stats)
                .id(page)
                .transition(.opacity)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()
            HStack {
                Button {
                    autoplay = false
                    withAnimation(motion.animation(.content)) { page = max(0, page - 1) }
                } label: { Label("Zurück", systemImage: "chevron.left") }
                    .buttonStyle(.glass).disabled(page == 0)
                Spacer()
                Button {
                    autoplay = false
                    withAnimation(motion.animation(.content)) { page = min(3, page + 1) }
                } label: { Label("Weiter", systemImage: "chevron.right") }
                    .buttonStyle(.glassProminent).disabled(page == 3)
            }
            Button {
                if page == 3 && !autoplay { page = 0 }
                autoplay.toggle()
            } label: {
                Label(autoplay ? "Pause" : "Automatisch abspielen", systemImage: autoplay ? "pause.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .disabled(motion.level < .balanced)
            NavigationLink {
                HistoryMapResult(filter: HistoryFilter(interval: request.interval.start..<request.interval.end))
            } label: {
                Label("Karte und Statistik", systemImage: "map").frame(maxWidth: .infinity)
            }.buttonStyle(.glass)
        }
    }

    @ViewBuilder private func pageContent(_ stats: StatsModel) -> some View {
        switch page {
        case 0:
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                Label("Deine Strecke", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.display(.headline))
                Text(Formatting.distance(stats.totalMeters)).font(.display(.largeTitle)).foregroundStyle(Theme.accent)
                    .monospacedDigit().minimumScaleFactor(0.6)
                StatValue(title: "Erfasste Tage", value: stats.dayCount.formatted())
                StatValue(title: "Wege", value: stats.trackCount.formatted())
                StatValue(title: "Routenpunkte", value: stats.pointCount.formatted())
            }
        case 1:
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Label("Monatsverlauf", systemImage: "chart.bar.fill").font(.display(.headline))
                Chart(stats.historyMonths) { month in
                    BarMark(x: .value("Monat", month.month, unit: .month),
                            y: .value("Strecke", Formatting.distanceValue(month.meters)))
                        .foregroundStyle(Theme.accent)
                }
                .chartYAxisLabel(Formatting.distanceUnitSymbol)
                .frame(height: 200)
                StatValue(title: "Ø pro Tag", value: Formatting.distance(stats.averageMeters))
            }
        case 2:
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                Label("Rekorde", systemImage: "trophy.fill").font(.display(.headline))
                if let day = stats.longestDay {
                    StatValue(title: "Längster Tag", value: Formatting.distance(day.distanceMeters))
                    Text(day.date.formatted(date: .long, time: .omitted)).foregroundStyle(.secondary)
                }
                if let track = stats.longestTrack {
                    StatValue(title: "Längster Weg", value: Formatting.distance(track.distanceMeters))
                    Text(track.name).foregroundStyle(.secondary)
                }
                StatValue(title: "Längste Serie", value: stats.streaks.longest.formatted())
            }
        default:
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Label("Häufigste Orte", systemImage: "mappin.and.ellipse").font(.display(.headline))
                StatValue(title: "Orteinträge", value: stats.visitCount.formatted())
                ForEach(stats.places) { place in
                    HStack { Text(place.name); Spacer(); Text(place.count.formatted()).monospacedDigit() }
                }
                if stats.places.isEmpty { Text("Keine benannten Orte").foregroundStyle(.secondary) }
                Text("Nur gespeicherte Ortsnamen und erfasste Aufenthalte. Kein vollständiger Reiseverlauf.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
