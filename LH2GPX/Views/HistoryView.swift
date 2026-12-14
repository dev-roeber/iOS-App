import SwiftData
import SwiftUI

/// Alle Tage, neueste zuerst, nach Monat gruppiert.
struct HistoryView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]
    @State private var showingExport = false
    @Environment(\.modelContext) private var context
    @State private var question = ""
    @State private var answer: QuestionAnswer?
    @State private var isAsking = false
    @State private var path: [Day] = []
    private var navigation = AppNavigation.shared

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if days.isEmpty {
                    NoDataView(title: "Noch keine Tage", symbol: "point.topleft.down.to.point.bottomright.curvepath")
                } else {
                    List {
                        if isAsking {
                            HStack(spacing: Theme.Spacing.s) {
                                ProgressView()
                                Text("Apple Intelligence denkt nach …")
                                    .foregroundStyle(Theme.ink2)
                            }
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
                                if DaySummaryService.status == .available {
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
                                    }
                                }
                                .onDelete { offsets in
                                    for index in offsets { context.delete(month.days[index]) }
                                    try? context.save()
                                }
                            }
                        }
                    }
                    .screenBackground()
                }
            }
            .background(Theme.background)
            .navigationTitle("Tage")
            .searchable(text: $question, prompt: Text("Frag: Wo war ich im Mai?"))
            .onSubmit(of: .search) {
                Task { await ask() }
            }
            .onChange(of: question) {
                if question.isEmpty { answer = nil }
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
            .onChange(of: navigation.dayToOpen, initial: true) { openRequestedDay() }
            .onChange(of: days.count) { openRequestedDay() }
            .onChange(of: navigation.searchToApply, initial: true) {
                guard let text = navigation.searchToApply else { return }
                navigation.searchToApply = nil
                path = []
                question = text
                Task { await ask() }
            }
        }
    }

    /// Springt zu einem Tag, den Siri oder Spotlight angefordert haben.
    private func openRequestedDay() {
        guard let date = navigation.dayToOpen, let day = days.first(where: { $0.date == date }) else { return }
        navigation.dayToOpen = nil
        path = [day]
    }

    private func ask() async {
        let text = question.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        isAsking = true
        defer { isAsking = false }

        var interpretation = QuestionService.Interpretation(interval: nil, place: text)
        var usedAI = false
        if DaySummaryService.status == .available,
           let result = try? await QuestionService.interpret(text) {
            interpretation = result
            usedAI = true
        }
        let found = QuestionService.matchingDays(days, interpretation: interpretation)
        answer = QuestionAnswer(days: found, summary: Self.summary(for: found, interpretation: interpretation, usedAI: usedAI))
    }

    private static func summary(for days: [Day], interpretation: QuestionService.Interpretation, usedAI: Bool) -> String {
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
            return usedAI ? String(localized: "Für \(scope) habe ich nichts gefunden.") : String(localized: "Keine Tage mit „\(place)“ gefunden.")
        }
        let distance = Formatting.distance(days.reduce(0) { $0 + $1.distanceMeters })
        return String(localized: "\(scope): \(days.count) Tage mit Daten, zusammen \(distance).")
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
                Text(Formatting.distance(day.distanceMeters))
                    .font(.display(.subheadline, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink2)
            }
            Spacer()
            if let symbol = day.weatherSymbol {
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
    @State private var file: GPXFile?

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
                if let file {
                    ShareLink(item: file, preview: SharePreview(file.fileName)) {
                        Label("Als GPX teilen", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        file = GPXExport.file(for: selected)
                    } label: {
                        Label("GPX-Datei erstellen", systemImage: "doc.badge.gearshape")
                    }
                    .disabled(selected.isEmpty)
                }
            }
            .onChange(of: from) { file = nil }
            .onChange(of: to) { file = nil }
            .screenBackground()
            .navigationTitle("Zeitraum exportieren")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
