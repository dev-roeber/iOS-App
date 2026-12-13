import Foundation
import FoundationModels

/// Tagesrückblick mit Apple Intelligence (Foundation Models, nur auf dem Gerät).
/// Braucht keine Capability: das On-Device-Modell ist ohne Entitlement nutzbar.
enum DaySummaryService {
    enum Status: Equatable {
        case available
        case unavailable(String)
    }

    static var status: Status {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable(String(localized: "Apple Intelligence ist in den Einstellungen ausgeschaltet."))
        case .unavailable(.modelNotReady):
            return .unavailable(String(localized: "Apple Intelligence wird noch vorbereitet. Versuche es später erneut."))
        case .unavailable(.deviceNotEligible):
            return .unavailable(String(localized: "Dieses Gerät unterstützt Apple Intelligence nicht."))
        @unknown default:
            return .unavailable(String(localized: "Apple Intelligence ist gerade nicht verfügbar."))
        }
    }

    /// Erzeugt zwei bis drei Sätze über den Tag und speichert sie im `Day`.
    static func summarize(_ day: Day) async throws {
        let session = LanguageModelSession(instructions: """
            Du schreibst kurze, freundliche Tagesrückblicke auf Deutsch für ein persönliches \
            Bewegungstagebuch. Höchstens drei Sätze. Erwähne das Wetter, wenn es den Tag geprägt hat. Erfinde keine Orte oder Zahlen, \
            nutze nur die gegebenen Fakten. \(answerLanguageHint)
            """)
        let response = try await session.respond(to: facts(for: day))
        day.summaryText = response.content
    }

    /// Antwortsprache passend zur Gerätesprache.
    static var answerLanguageHint: String {
        Locale.current.language.languageCode == .german ? "Antworte auf Deutsch." : "Antworte auf Englisch (write in English)."
    }

    static func facts(for day: Day) -> String {
        var lines = ["Datum: \(day.date.formatted(date: .complete, time: .omitted))"]
        lines.append("Gesamtstrecke: \(Formatting.distance(day.distanceMeters))")
        for track in day.tracks ?? [] where track.isGoogleActivity || track.source != .googleTimeline {
            var line = "Weg: \(Formatting.distance(track.distanceMeters))"
            if let activity = track.activityType { line += ", Aktivität \(activity)" }
            if let duration = Formatting.duration(from: track.startDate, to: track.endDate) { line += ", Dauer \(duration)" }
            if let start = track.startDate { line += ", Start \(start.formatted(date: .omitted, time: .shortened))" }
            lines.append(line)
        }
        for visit in day.visits ?? [] {
            var line = "Aufenthalt: \(visit.name ?? "unbekannter Ort")"
            if let start = visit.startDate, let end = visit.endDate {
                line += " von \(start.formatted(date: .omitted, time: .shortened)) bis \(end.formatted(date: .omitted, time: .shortened))"
            }
            lines.append(line)
        }
        if let weather = WeatherDetailService.cachedFacts(for: day) {
            lines.append(weather)
        } else if let symbol = day.weatherSymbol, let max = day.temperatureMax {
            lines.append("Wetter: \(symbol), bis \(Formatting.temperature(max))")
        }
        return lines.joined(separator: "\n")
    }
}
