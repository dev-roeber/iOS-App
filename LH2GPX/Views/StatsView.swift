import SwiftData
import SwiftUI

/// Einfache Gesamtzahlen über alle Tage.
struct StatsView: View {
    @Query(sort: \Day.date, order: .reverse) private var days: [Day]

    var body: some View {
        NavigationStack {
            ScrollView {
                if days.isEmpty {
                    ContentUnavailableView("Noch keine Statistik", systemImage: "chart.bar", description: Text("Importiere Daten unter „Mehr“."))
                        .padding(.top, Theme.Spacing.xxl)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Theme.Spacing.m) {
                        tile("Strecke gesamt", Formatting.distance(total(days)))
                        tile("Tage", "\(days.count)")
                        tile("Strecke dieses Jahr", Formatting.distance(total(thisYear)))
                        tile("Tage dieses Jahr", "\(thisYear.count)")
                        tile("Längster Tag", Formatting.distance(longest?.distanceMeters ?? 0))
                        tile("Orte", "\(days.reduce(0) { $0 + ($1.visits?.count ?? 0) })")
                    }
                    .padding(Theme.Spacing.l)
                }
            }
            .background(Theme.background)
            .navigationTitle("Statistik")
        }
    }

    private var thisYear: [Day] {
        let year = Calendar.current.component(.year, from: .now)
        return days.filter { Calendar.current.component(.year, from: $0.date) == year }
    }

    private var longest: Day? {
        days.max { $0.distanceMeters < $1.distanceMeters }
    }

    private func total(_ days: [Day]) -> Double {
        days.reduce(0) { $0 + $1.distanceMeters }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String) -> some View {
        StatValue(title: title, value: value)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
    }
}
