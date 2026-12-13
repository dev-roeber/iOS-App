import Foundation
import FoundationModels

/// Wetter-Einordnung: Apple Intelligence erklärt die Bedingungen eines Tages in einem Satz,
/// bezogen auf das, was an dem Tag unterwegs passiert ist. Nur lokal gespeichert.
@MainActor
enum WeatherInsightService {
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: AppSettings.weatherInsightKey) as? Bool ?? true
    }

    static func cached(for day: Day) -> String? {
        store[key(for: day.date)]
    }

    /// Liefert den Satz aus dem Speicher oder erzeugt ihn, sobald Wetterdetails vorliegen.
    static func insight(for day: Day) async -> String? {
        if let cached = cached(for: day) { return cached }
        guard isEnabled, AppSettings.weatherEnabled, DaySummaryService.status == .available,
              let weather = WeatherDetailService.cachedFacts(for: day) else { return nil }
        var facts = [weather, "Gesamtstrecke: \(Formatting.distance(day.distanceMeters))"]
        let activities = Set((day.tracks ?? []).compactMap(\.activityType)).map { ActivityName.display(for: $0) }
        if !activities.isEmpty { facts.append("Unterwegs: " + activities.sorted().joined(separator: ", ")) }
        let isToday = Calendar.current.isDateInToday(day.date)
        do {
            let session = LanguageModelSession(instructions: """
                Du ordnest das Wetter eines Tages in genau einem kurzen Satz ein, so wie ein ortskundiger \
                Freund: War es angenehm, nass, windig, heiß? Was hieß das für Wege draußen? \
                \(isToday ? "Der Tag ist heute." : "Der Tag liegt in der Vergangenheit, schreibe in der Vergangenheit.") \
                Nutze nur die Fakten, keine Zahlen wiederholen, keine Begrüßung. \(DaySummaryService.answerLanguageHint)
                """)
            let sentence = try await session.respond(to: facts.joined(separator: "\n")).content
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !sentence.isEmpty else { return nil }
            if !isToday { save(sentence, for: day.date) }
            return sentence
        } catch {
            return nil
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: url)
        memory = nil
    }

    // MARK: Speicher (eine kleine JSON-Datei im Cache-Ordner)

    private static var memory: [String: String]?

    private static var url: URL {
        URL.cachesDirectory.appending(path: "weather-insights.json")
    }

    private static var store: [String: String] {
        if let memory { return memory }
        let loaded = (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))) ?? [:]
        memory = loaded
        return loaded
    }

    private static func save(_ sentence: String, for date: Date) {
        var current = store
        current[key(for: date)] = sentence
        memory = current
        try? JSONEncoder().encode(current).write(to: url, options: .atomic)
    }

    private static func key(for date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }
}
