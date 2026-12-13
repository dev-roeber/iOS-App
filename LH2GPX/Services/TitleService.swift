import Foundation
import FoundationModels
import SwiftData

/// Titel und Rückblick eines Tages teilen sich das CloudKit-Feld `aiSummary`
/// (Titel, Trennzeichen, Rückblick). So braucht das Schema kein neues Feld.
extension Day {
    nonisolated static let titleSeparator: Character = "\u{1E}"

    /// Von Apple Intelligence erzeugter Titel, z. B. „Radtour zum Ammersee“.
    var aiTitle: String? {
        get {
            guard let raw = aiSummary, let index = raw.firstIndex(of: Self.titleSeparator) else { return nil }
            let title = raw[..<index].trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : title
        }
        set { aiSummary = Self.combine(title: newValue, summary: summaryText) }
    }

    /// Rückblick ohne Titel.
    var summaryText: String? {
        get {
            guard let raw = aiSummary else { return nil }
            let text: Substring = raw.firstIndex(of: Self.titleSeparator).map { raw[raw.index(after: $0)...] } ?? raw[...]
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        set { aiSummary = Self.combine(title: aiTitle, summary: newValue) }
    }

    nonisolated static func combine(title: String?, summary: String?) -> String? {
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let summary = summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if title.isEmpty { return summary.isEmpty ? nil : summary }
        return title + String(titleSeparator) + summary
    }
}

extension Track {
    /// Name, wie er in Listen erscheint. Automatische Platzhalter werden durch die Aktivität ersetzt.
    var displayName: String {
        if TitleService.isPlaceholder(name), activityType != nil { return ActivityName.display(for: activityType) }
        return name
    }
}

/// Automatische Titel für Tage und Aufnahmen mit Apple Intelligence (auf dem Gerät).
enum TitleService {
    @Generable
    nonisolated struct GeneratedTitle {
        @Guide(description: "Kurzer, konkreter Titel mit zwei bis fünf Wörtern, ohne Datum, ohne Anführungszeichen, ohne Emoji")
        var title: String
    }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: AppSettings.autoTitlesKey) as? Bool ?? true
    }

    /// Platzhalternamen aus Import und Aufnahme, die ein besserer Titel ersetzen darf.
    nonisolated static func isPlaceholder(_ name: String) -> Bool {
        let placeholders = [
            String(localized: "Aufgezeichneter Verlauf"),
            String(localized: "Wiederhergestellte Aufnahme"),
            "Aufgezeichneter Verlauf", "Wiederhergestellte Aufnahme", "Beispielweg",
        ]
        if name.isEmpty || placeholders.contains(name) { return true }
        let prefixes = [String(localized: "Aufnahme"), "Aufnahme", "Recording"]
        return prefixes.contains { name.hasPrefix($0 + " ") && name.dropFirst($0.count + 1).first?.isNumber == true }
    }

    private static let instructions = """
        Du gibst Tagen und Wegen in einem persönlichen Bewegungstagebuch kurze, treffende Titel \
        wie „Radtour zum Ammersee“, „Arbeitstag in München“ oder „Regenspaziergang am Hafen“. \
        Nutze nur Orte und Aktivitäten aus den Fakten, erfinde nichts. Zwei bis fünf Wörter. \
        \(DaySummaryService.answerLanguageHint)
        """

    /// Erzeugt einen Titel für den Tag, wenn er noch keinen hat.
    @discardableResult
    static func titleIfNeeded(_ day: Day) async -> Bool {
        guard isEnabled, day.aiTitle == nil, DaySummaryService.status == .available,
              !(day.tracks ?? []).isEmpty || !(day.visits ?? []).isEmpty else { return false }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let result = try await session.respond(
                to: "Titel für diesen Tag:\n" + DaySummaryService.facts(for: day),
                generating: GeneratedTitle.self
            ).content
            day.aiTitle = clean(result.title)
            try? day.modelContext?.save()
            return day.aiTitle != nil
        } catch {
            return false
        }
    }

    /// Erzeugt einen Titel für einen Weg mit Platzhalternamen.
    static func titleIfNeeded(_ track: Track) async {
        guard isEnabled, isPlaceholder(track.name), track.source != .googleTimeline,
              DaySummaryService.status == .available else { return }
        var facts = ["Strecke: \(Formatting.distance(track.distanceMeters))"]
        if let duration = Formatting.duration(from: track.startDate, to: track.endDate) { facts.append("Dauer: \(duration)") }
        if let start = track.startDate { facts.append("Start: \(start.formatted(date: .complete, time: .shortened))") }
        let points = track.points
        if let first = points.first, let last = points.last {
            if let from = await PlaceNameService.name(latitude: first.latitude, longitude: first.longitude) {
                facts.append("Startort: \(from)")
            }
            if let to = await PlaceNameService.name(latitude: last.latitude, longitude: last.longitude) {
                facts.append("Zielort: \(to)")
            }
        }
        if let start = track.startDate, let end = track.endDate, end > start {
            facts.append("Durchschnittstempo: \(Formatting.speed(track.distanceMeters / end.timeIntervalSince(start)))")
        }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let result = try await session.respond(
                to: "Titel für diesen Weg (schätze die Aktivität aus dem Tempo):\n" + facts.joined(separator: "\n"),
                generating: GeneratedTitle.self
            ).content
            if let title = clean(result.title) {
                track.name = title
                try? track.modelContext?.save()
            }
        } catch {}
    }

    /// Titel für die neuesten Tage ohne Titel, z. B. nach einem Import.
    static func titleRecentDays(in context: ModelContext, limit: Int = 30, progress: (Int) -> Void = { _ in }) async -> Int {
        var descriptor = FetchDescriptor<Day>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 400
        let days = ((try? context.fetch(descriptor)) ?? []).filter { $0.aiTitle == nil }.prefix(limit)
        var count = 0
        for day in days {
            if await titleIfNeeded(day) { count += 1; progress(count) }
            if Task.isCancelled { break }
        }
        return count
    }

    private static func clean(_ raw: String) -> String? {
        let trimmed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"„“”'.«»"))
        guard !trimmed.isEmpty, trimmed.count <= 60 else { return nil }
        return trimmed
    }
}
