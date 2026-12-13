import Foundation
import FoundationModels

/// Wochen-, Monats- und Jahresrückblick mit Apple Intelligence (auf dem Gerät).
enum ReviewService {
    enum Period: String, CaseIterable, Identifiable {
        case week, month, year
        var id: String { rawValue }

        var title: LocalizedStringResource {
            switch self {
            case .week: "Letzte 7 Tage"
            case .month: "Letzte 30 Tage"
            case .year: "Dieses Jahr"
            }
        }

        var interval: DateInterval {
            let calendar = Calendar.current
            let end = Date.now
            let start: Date = switch self {
            case .week: calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: end)) ?? end
            case .month: calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: end)) ?? end
            case .year: calendar.dateInterval(of: .year, for: end)?.start ?? end
            }
            return DateInterval(start: start, end: end)
        }
    }

    static func review(of allDays: [Day], period: Period) async throws -> String {
        let interval = period.interval
        let days = allDays.filter { interval.contains($0.date) }
        guard !days.isEmpty else {
            return String(localized: "In diesem Zeitraum gibt es keine Daten.")
        }
        let session = LanguageModelSession(instructions: """
            Du schreibst einen kurzen, motivierenden Rückblick für ein persönliches Bewegungstagebuch. \
            Vier bis sechs Sätze, gern mit einer Auffälligkeit oder einem Vergleich. Nutze nur die gegebenen \
            Fakten, erfinde keine Orte oder Zahlen. Keine Aufzählungszeichen. \(DaySummaryService.answerLanguageHint)
            """)
        return try await session.respond(to: facts(days: days, label: String(localized: period.title))).content
    }

    static func facts(days: [Day], label: String) -> String {
        let stats = StatsModel(days: days)
        var lines = [
            "Zeitraum: \(label)",
            "Tage mit Daten: \(days.count)",
            "Gesamtstrecke: \(Formatting.distance(stats.totalMeters))",
            "Durchschnitt pro Tag: \(Formatting.distance(stats.averageMeters))",
            "Besuchte Orte: \(stats.visitCount)",
        ]
        if let best = stats.longestDay {
            lines.append("Aktivster Tag: \(best.date.formatted(date: .complete, time: .omitted)) mit \(Formatting.distance(best.distanceMeters))")
        }
        for activity in stats.activities.prefix(5) {
            lines.append("Fortbewegung \(activity.name): \(Formatting.distance(activity.meters))")
        }
        let places = stats.topPlaces()
        if !places.isEmpty {
            lines.append("Häufigste Orte: " + places.map { "\($0.name) (\($0.count)×)" }.joined(separator: ", "))
        }
        let temperatures = days.compactMap(\.temperatureMax)
        if let warmest = temperatures.max(), let coldest = days.compactMap(\.temperatureMin).min() {
            lines.append("Temperaturen zwischen \(Formatting.temperature(coldest)) und \(Formatting.temperature(warmest))")
        }
        let streaks = stats.streaks
        if streaks.longest > 1 { lines.append("Längste Serie: \(streaks.longest) Tage am Stück") }
        return lines.joined(separator: "\n")
    }
}
