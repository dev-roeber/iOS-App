import Foundation
import LH2GPXCore
import SwiftData

/// Titel und Rückblick eines Tages teilen sich das CloudKit-Feld `aiSummary`
/// (Titel, Trennzeichen, Rückblick). So braucht das Schema kein neues Feld.
extension Day {
    nonisolated static let titleSeparator: Character = "\u{1E}"

    private nonisolated var storedHeading: String? {
        guard let raw = aiSummary, let index = raw.firstIndex(of: Self.titleSeparator) else { return nil }
        return String(raw[..<index])
    }

    /// Suppress unverified legacy titles in history, Spotlight and assistant facts.
    nonisolated var aiTitle: String? {
        get {
            guard let title = storedHeading, DayHeading.current(title) else { return nil }
            return title
        }
        set { aiSummary = Self.combine(title: newValue, summary: summaryText) }
    }

    /// Rückblick ohne Titel.
    nonisolated var summaryText: String? {
        get {
            guard let raw = aiSummary else { return nil }
            let text: Substring = raw.firstIndex(of: Self.titleSeparator).map { raw[raw.index(after: $0)...] } ?? raw[...]
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        set { aiSummary = Self.combine(title: storedHeading, summary: newValue) }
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

/// Automatic headings use structured metadata, never model-generated locations.
enum TitleService {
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

    /// Enrich only the open day. Batch actions and recording never geocode a history.
    @discardableResult
    static func titleIfNeeded(_ day: Day, resolveCity: Bool = false) async -> Bool {
        guard !DataResetCoordinator.shared.busy,isEnabled, day.modelContext != nil else { return false }
        let moving = !(day.tracks ?? []).isEmpty
        guard moving || !(day.visits ?? []).isEmpty else { return false }
        let german = Locale.current.language.languageCode == .german
        let fallback = day.date.formatted(.dateTime.weekday(.wide))
        let neutral = DayHeading.make(city: nil, moving: moving, german: german, fallback: fallback)
        let old = day.aiTitle
        guard old == nil || (resolveCity && old == neutral) else { return false }
        var city: String?
        if resolveCity {
            let home = [String(localized: "Zuhause"), "Zuhause", "Home"]
            let visits = (day.visits ?? []).filter { !$0.isWaypoint && !home.contains($0.name ?? "") }
            func duration(_ visit: Visit) -> TimeInterval {
                guard let start = visit.startDate, let end = visit.endDate else { return 0 }
                return max(0, min(end, Calendar.current.date(byAdding: .day, value: 1, to: day.date) ?? end)
                    .timeIntervalSince(max(start, day.date)))
            }
            if let visit = visits.max(by: { duration($0) < duration($1) }) {
                city = await PlaceNameService.city(latitude: visit.latitude, longitude: visit.longitude)
            } else if let track = day.displayTracks.max(by: { $0.distanceMeters < $1.distanceMeters }),
                      let point = track.points.last(where: { $0.isValid }) {
                city = await PlaceNameService.city(latitude: point.latitude, longitude: point.longitude)
            }
        }
        guard !Task.isCancelled,!DataResetCoordinator.shared.busy,isEnabled,
              let context = day.modelContext, !day.isDeleted, day.aiTitle == old else { return false }
        let title = DayHeading.make(city: city, moving: moving, german: german, fallback: fallback)
        guard title != old else { return false }
        let previous = day.aiSummary
        day.aiTitle = title
        do { try context.save(); return true }
        catch { day.aiSummary = previous; return false }
    }

    /// Do not feed generated place names back into later summaries.
    static func titleIfNeeded(_ track: Track) async {
        guard !DataResetCoordinator.shared.busy,isEnabled, isPlaceholder(track.name), track.source != .googleTimeline else { return }
        let points = track.points
        guard let first = points.first, let last = points.last else { return }
        let from = DayHeading.locality(await PlaceNameService.city(latitude: first.latitude, longitude: first.longitude))
        let to = DayHeading.locality(await PlaceNameService.city(latitude: last.latitude, longitude: last.longitude))
        guard !Task.isCancelled,!DataResetCoordinator.shared.busy,isEnabled, !ImportCoordinator.shared.busy,
              let context = track.modelContext, !track.isDeleted, isPlaceholder(track.name) else { return }
        let previous = track.name
        if let from, let to, from != to {
            track.name = from + " → " + to
        } else if let city = to ?? from {
            track.name = city + " · " + Formatting.distance(track.distanceMeters)
        } else { return }
        do { try context.save() } catch { track.name = previous }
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
}
