import Foundation
import FoundationModels

/// Fragesuche: Apple Intelligence übersetzt eine Frage wie „Wo war ich im Mai?“
/// in einen Zeitraum und optional einen Ort. Gesucht wird dann in den eigenen Daten.
enum QuestionService {
    struct Interpretation: Equatable {
        var interval: DateInterval?
        var place: String?
    }

    @Generable
    nonisolated struct ParsedQuestion {
        @Guide(description: "Erster Tag des gefragten Zeitraums als JJJJ-MM-TT, leer wenn kein Zeitraum genannt ist")
        var startDate: String
        @Guide(description: "Letzter Tag des gefragten Zeitraums als JJJJ-MM-TT, leer wenn kein Zeitraum genannt ist")
        var endDate: String
        @Guide(description: "Ortsname, nach dem gefragt wird, sonst leer")
        var place: String
    }

    static func interpret(_ question: String) async throws -> Interpretation {
        let today = Date.now.formatted(.iso8601.year().month().day())
        let session = LanguageModelSession(instructions: """
            Du hilfst, Fragen an ein persönliches Bewegungstagebuch zu verstehen. Heute ist der \(today). \
            Bestimme den Zeitraum der Frage. „Im Mai“ ohne Jahr meint den letzten Mai, der schon begonnen hat. \
            „Letzte Woche“ meint Montag bis Sonntag der Vorwoche. Erfinde keinen Ort.
            """)
        let parsed = try await session.respond(to: question, generating: ParsedQuestion.self).content
        return Interpretation(
            interval: interval(from: parsed.startDate, to: parsed.endDate),
            place: parsed.place.trimmingCharacters(in: .whitespaces).isEmpty ? nil : parsed.place
        )
    }

    static func interval(from start: String, to end: String) -> DateInterval? {
        let style = Date.ISO8601FormatStyle().year().month().day()
        guard let first = try? style.parse(start), let last = try? style.parse(end), first <= last else { return nil }
        let calendar = Calendar.current
        let startDay = calendar.startOfDay(for: first)
        let endDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) ?? last
        return DateInterval(start: startDay, end: endDay)
    }

    /// Tage, die zur Frage passen. Ohne Apple Intelligence wird nur nach dem Text in Orts- und Wegnamen gesucht.
    static func matchingDays(_ days: [Day], interpretation: Interpretation) -> [Day] {
        days.filter { day in
            if let interval = interpretation.interval, !(interval.start..<interval.end).contains(day.date) { return false }
            if let place = interpretation.place, !day.mentions(place) { return false }
            return true
        }
    }
}

extension Day {
    func mentions(_ text: String) -> Bool {
        let names = (visits ?? []).compactMap(\.name) + (tracks ?? []).map(\.name) + [aiTitle].compactMap { $0 }
        return names.contains { $0.localizedStandardContains(text) }
    }
}
