import Foundation
import LH2GPXCore

/// Fragesuche: Apple Intelligence übersetzt eine Frage wie „Wo war ich im Mai?“
/// in einen Zeitraum und optional einen Ort. Gesucht wird dann in den eigenen Daten.
enum QuestionService {
    struct Interpretation: Equatable {
        var interval: DateInterval?
        var place: String?
    }

    static func interpret(_ question: String) async throws -> Interpretation? {
        if let range = DistanceQuestion.range(question) {
            return Interpretation(interval: DateInterval(start: range.lowerBound, end: range.upperBound), place: nil)
        }
        guard let query = try await LocalIntelligence.plan(question), query.operation != .longest else { return nil }
        return Interpretation(interval: query.interval.map { DateInterval(start: $0.lowerBound, end: $0.upperBound) },
                              place: query.place)
    }

    /// Apply the same half-open interval as chat and Siri.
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
