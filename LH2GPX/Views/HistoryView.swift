import SwiftData
import SwiftUI

/// Alle Tage, neueste zuerst, nach Monat gruppiert.
struct HistoryView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]
    @State private var showingExport = false
    @State private var deleteFailed = false
    @Environment(\.modelContext) private var context
    @State private var question = ""
    @State private var answer: QuestionAnswer?
    @State private var isAsking = false
    @State private var searchTask: Task<Void,Never>?
    @State private var searchGeneration = UUID()
    @State private var submittedQuestion = ""
    @State private var path: [Day] = []
    private var navigation = AppNavigation.shared

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if days.isEmpty {
                    NoDataView(title: "Noch keine Tage", symbol: "point.topleft.down.to.point.bottomright.curvepath").accessibilityIdentifier("days.empty")
                } else {
                    List {
                        if isAsking {
                            MotionLoadingLabel(title: "Suche in deinen Wegen …")
                        } else if let answer {
                            Section {
                                Label {
                                    Text(answer.summary)
                                        .foregroundStyle(Theme.ink)
                                } icon: {
                                    Image(systemName: "sparkles")
                                        .foregroundStyle(Theme.accent)
                                }
                                ForEach(answer.days) { day in
                                    NavigationLink(value: day) {
                                        DayRow(day: day)
                                    }
                                }
                                Group {
                                    Button {
                                        navigation.ask(question)
                                    } label: {
                                        Label("Im Assistenten weiterfragen", systemImage: "bubble.left.and.text.bubble.right")
                                    }
                                }
                            } header: {
                                Text("Antwort")
                            }
                        }
                        ForEach(answer == nil ? months : []) { month in
                            Section(month.start.formatted(.dateTime.month(.wide).year())) {
                                ForEach(month.days) { day in
                                    NavigationLink(value: day) {
                                        DayRow(day: day)
                                    }.accessibilityIdentifier("history.day")
                                    .deleteDisabled(ImportCoordinator.shared.busy || ImportCoordinator.shared.recoveryAvailable || ImportCoordinator.shared.recoveryError)
                                }
                                .onDelete { offsets in
                                    guard !DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy,!ImportCoordinator.shared.recoveryAvailable,!ImportCoordinator.shared.recoveryError else { return }
                                    let writer = ModelContext(context.container)
                                    writer.autosaveEnabled = false
                                    do {
                                        for index in offsets {
                                            if let day = writer.model(for:month.days[index].persistentModelID) as? Day { writer.delete(day) }
                                        }
                                        try writer.save()
                                        Task { await SpotlightService.reindexRecent() }
                                    } catch { writer.rollback(); deleteFailed = true }
                                }
                            }
                        }
                    }
                    .screenBackground()
                }
            }
            .background(Theme.background)
            .navigationTitle("Tage")
            .alert("Tag konnte nicht gelöscht werden",isPresented:$deleteFailed) { Button("OK") {} }
            .searchable(text: $question, prompt: Text("Frag: Wo war ich im Mai?"))
            .onSubmit(of: .search) {
                startSearch()
            }
            .onChange(of: question) {
                if submittedQuestion != question.trimmingCharacters(in: .whitespacesAndNewlines) {
                    searchTask?.cancel(); searchGeneration = UUID()
                    answer = nil; isAsking = false
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AssistantToolbarButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingExport = true
                    } label: {
                        Label("Exportieren", systemImage: "square.and.arrow.up")
                    }
                    .disabled(days.isEmpty)
                }
            }
            .sheet(isPresented: $showingExport) {
                RangeExportSheet(days: days)
                    .presentationDetents([.medium])
            }
            .navigationDestination(for: Day.self) { day in
                DayDetailView(day: day)
            }
            .onDisappear { searchTask?.cancel(); searchGeneration = UUID(); isAsking = false }
            .onChange(of: DataResetCoordinator.shared.busy) { _, busy in
                if busy { searchTask?.cancel(); searchGeneration = UUID(); answer = nil; path = []; isAsking = false }
            }
            .onChange(of: ImportCoordinator.shared.busy) { _, busy in
                if busy { searchTask?.cancel(); searchGeneration = UUID(); answer = nil; isAsking = false }
            }
            .onChange(of: navigation.dayToOpen, initial: true) { openRequestedDay() }
            .onChange(of: days.count) { openRequestedDay() }
            .onChange(of:navigation.placeToApply,initial:true) {
                guard let target = navigation.placeToApply else { return }
                navigation.placeToApply = nil
                path = []; searchTask?.cancel(); searchGeneration = UUID(); isAsking = false
                submittedQuestion = target.name
                question = target.name
                let matching = days.filter { day in
                    (day.visits ?? []).contains { DataEntities.placeKey($0) == target.id }
                }
                let distance = Formatting.distance(StatsModel.checkedDistance(for:matching))
                answer = QuestionAnswer(days:matching,summary:String(localized:"\(target.name): \(matching.count) Tage · geprüfte Strecke \(distance)."))
            }
            .onChange(of: navigation.searchToApply, initial: true) {
                guard let text = navigation.searchToApply else { return }
                navigation.searchToApply = nil
                path = []
                question = text
                startSearch()
            }
        }
    }

    /// Springt zu einem Tag, den Siri oder Spotlight angefordert haben.
    private func openRequestedDay() {
        guard let date = navigation.dayToOpen, let day = days.first(where: { $0.date == date }) else { return }
        navigation.dayToOpen = nil
        path = [day]
    }

    private func startSearch() {
        searchTask?.cancel()
        submittedQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = UUID(); searchGeneration = token
        searchTask = Task { await ask(token) }
    }
    private func ask(_ token: UUID) async {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !ImportCoordinator.shared.busy, token == searchGeneration else { return }
        isAsking = true
        defer { if token == searchGeneration { isAsking = false; searchTask = nil } }

        var interpretation = QuestionService.Interpretation(interval: nil, place: text)
        var interpreted = false
        if let result = try? await QuestionService.interpret(text) {
            interpretation = result
            interpreted = true
        }
        guard !Task.isCancelled, token == searchGeneration,
              !ImportCoordinator.shared.busy, text == question.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        let found = QuestionService.matchingDays(days, interpretation: interpretation)
        answer = QuestionAnswer(days: found, summary: Self.summary(for: found, interpretation: interpretation, interpreted: interpreted))
    }

    private static func summary(for days: [Day], interpretation: QuestionService.Interpretation, interpreted: Bool) -> String {
        var scope = ""
        if let interval = interpretation.interval {
            let last = interval.end.addingTimeInterval(-1)
            let from = interval.start.formatted(date: .abbreviated, time: .omitted)
            let to = last.formatted(date: .abbreviated, time: .omitted)
            scope = String(localized: "\(from) bis \(to)")
        }
        if let place = interpretation.place {
            let quoted = String(localized: "„\(place)“")
            scope += scope.isEmpty ? quoted : ", " + quoted
        }
        guard !days.isEmpty else {
            let place = interpretation.place ?? ""
            return interpreted ? String(localized: "Für \(scope) habe ich nichts gefunden.") : String(localized: "Keine Tage mit „\(place)“ gefunden.")
        }
        let distance = Formatting.distance(StatsModel.checkedDistance(for:days))
        return String(localized: "\(scope): \(days.count) Tage mit Daten, geprüfte Strecke: \(distance).")
    }

    private var months: [MonthGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: days) {
            calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date
        }
        return grouped.keys.sorted(by: >).map { MonthGroup(start: $0, days: grouped[$0] ?? []) }
    }
}

private struct QuestionAnswer {
    let days: [Day]
    let summary: String
}

private struct MonthGroup: Identifiable {
    let start: Date
    let days: [Day]
    var id: Date { start }
}

private struct DayRow: View {
    let day: Day
    @AppStorage(AppSettings.weatherEnabledKey) private var weatherEnabled = true

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                if let title = day.aiTitle {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Text(day.date.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink2)
                } else {
                    Text(day.date.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                }
                Text(Formatting.distance(StatsModel.checkedDistance(for:day)))
                    .font(.display(.subheadline, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink2)
            }
            Spacer()
            if weatherEnabled, let symbol = day.weatherSymbol {
                Image(systemName: symbol)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Theme.weather)
            }
        }
        .listRowBackground(Theme.surface)
    }
}

/// Export eines Zeitraums als eine GPX-Datei.
private struct RangeExportSheet: View {
    let days: [Day]
    @State private var from: Date
    @State private var to: Date

    init(days: [Day]) {
        self.days = days
        let newest = days.first?.date ?? .now
        _to = State(initialValue: newest)
        _from = State(initialValue: Calendar.current.date(byAdding: .day, value: -6, to: newest) ?? newest)
    }

    private var selected: [Day] {
        let start = Calendar.current.startOfDay(for: from)
        let end = Calendar.current.startOfDay(for: to)
        return days.filter { $0.date >= start && $0.date <= end }
    }

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Von", selection: $from, in: ...to, displayedComponents: .date)
                DatePicker("Bis", selection: $to, in: from..., displayedComponents: .date)
                LabeledContent("Tage mit Daten", value: "\(selected.count)")
                GPXExportButton(days: selected)
            }
            .screenBackground()
            .navigationTitle("Zeitraum exportieren")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
