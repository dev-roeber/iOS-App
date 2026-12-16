import SwiftData
import LH2GPXCore
import Foundation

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
            case .week: calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: end)) ?? end
            case .month: calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: end)) ?? end
            case .year: calendar.dateInterval(of: .year, for: end)?.start ?? end
            }
            return DateInterval(start: start, end: end)
        }
    }

    static func review(container: ModelContainer, period: Period) async throws -> String {
        let interval = period.interval
        let stats = try await StatsModel.load(container: container, year: nil, interval: interval)
        guard stats.dayCount > 0 else {
            return String(localized: "In diesem Zeitraum gibt es keine Daten.")
        }
        let de = Locale.current.language.languageCode == .german
        let start = interval.start.formatted(date: .abbreviated, time: .omitted)
        let end = interval.end.formatted(date: .abbreviated, time: .omitted)
        let heading = start + " – " + end + " · " + Formatting.distance(stats.totalMeters)
        let average = Formatting.distance(stats.averageMeters)
        var facts = [
            de ? "An \(stats.dayCount) erfassten Tagen waren es im Schnitt \(average) pro Tag."
               : "The daily average was \(average) across \(stats.dayCount) recorded days.",
            (de ? "Orteinträge · " : "Place entries · ") + String(stats.visitCount)
        ]
        if stats.excludedTracks > 0 || stats.duplicateTracks > 0 || stats.unverifiedTracks > 0 || stats.unresolvedDays > 0 {
            facts.append(de ? "Plausibilitätsprüfung: Extremwerte und identische Mehrfachwege ausgeschlossen; fehlende Dauer bleibt ungeprüft." : "Plausibility check: extreme values and identical duplicate tracks excluded; missing duration remains unverified.")
        }
        if let best = stats.longestDay {
            let when = best.date.formatted(date: .abbreviated, time: .omitted)
            facts.append((de ? "Längste Tagesstrecke · " : "Longest daily distance · ") + when + " · " + Formatting.distance(best.distanceMeters))
        }
        for activity in stats.activities.prefix(3) {
            facts.append(activity.name + " · " + Formatting.distance(activity.meters))
        }
        if let high = stats.warmest, let low = stats.coldest, AppSettings.weatherEnabled {
            facts.append(Formatting.temperature(low) + " – " + Formatting.temperature(high))
        }
        if stats.streaks.longest > 1 {
            facts.append(de ? "Längste Serie · \(stats.streaks.longest) Tage" : "Longest streak · \(stats.streaks.longest) days")
        }
        return await LocalIntelligence.report(heading, facts: facts)
    }
}
