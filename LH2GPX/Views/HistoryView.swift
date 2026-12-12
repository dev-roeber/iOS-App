import SwiftData
import SwiftUI

/// Alle Tage, neueste zuerst, nach Monat gruppiert.
struct HistoryView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]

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
                }
            }
            .navigationTitle("Verlauf")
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
                Text(Formatting.distance(day.distanceMeters))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let symbol = day.weatherSymbol {
                Image(systemName: symbol)
                    .symbolRenderingMode(.multicolor)
            }
        }
    }
}
