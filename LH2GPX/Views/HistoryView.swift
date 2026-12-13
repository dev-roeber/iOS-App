import SwiftData
import SwiftUI

/// Alle Tage, neueste zuerst, nach Monat gruppiert.
struct HistoryView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]
    @State private var showingExport = false

    var body: some View {
        NavigationStack {
            Group {
                if days.isEmpty {
                    ContentUnavailableView(
                        "Noch keine Daten",
                        systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                        description: Text("Importiere deine Google-Zeitachse oder eine GPX-Datei in den Einstellungen.")
                    )
                } else {
                    List {
                        ForEach(months) { month in
                            Section(month.start.formatted(.dateTime.month(.wide).year())) {
                                ForEach(month.days) { day in
                                    NavigationLink(value: day) {
                                        DayRow(day: day)
                                    }
                                }
                            }
                        }
                    }
                    .screenBackground()
                }
            }
            .background(Theme.background)
            .navigationTitle("Tage")
            .toolbar {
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
        }
    }

    private var months: [MonthGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: days) {
            calendar.dateInterval(of: .month, for: $0.date)?.start ?? $0.date
        }
        return grouped.keys.sorted(by: >).map { MonthGroup(start: $0, days: grouped[$0] ?? []) }
    }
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
                Text(day.date.formatted(.dateTime.weekday(.wide).day().month()))
                    .font(.body)
                    .foregroundStyle(Theme.ink)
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
