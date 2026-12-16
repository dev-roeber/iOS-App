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
        guard ProviderAccess.enabled else { return .unavailable(String(localized: "KI ist ausgeschaltet.")) }
        switch SystemLanguageModel.default.availability {
        case .available:
            guard SystemLanguageModel.default.supportsLocale() else {
                return .unavailable(String(localized: "Das lokale Modell unterstützt die aktuelle Sprache nicht."))
            }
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

    static func summarize(_ day: Day) async throws {
        guard !DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy else { return }
        let de = Locale.current.language.languageCode == .german
        let date = day.date.formatted(date: .complete, time: .omitted)
        let tracks = day.displayTracks
        let visits = (day.visits ?? []).filter { !$0.isWaypoint }.count
        let distance = Formatting.distance(StatsModel.checkedDistance(for:day))
        var facts = [de ? "Erfasst wurden \(tracks.count) Wege und \(visits) Aufenthalte."
                        : "Recorded \(tracks.count) tracks and \(visits) visits."]
        let activities = Set((day.tracks ?? []).compactMap(\.activityType).map { ActivityName.display(for: $0) })
        if !activities.isEmpty {
            facts.append((de ? "Fortbewegung · " : "Travel · ") + activities.sorted().joined(separator: ", "))
        }
        if let longest = tracks.map(\.distanceMeters).filter({ $0.isFinite && $0 > 0 }).max() {
            facts.append((de ? "Längster Weg · " : "Longest trip · ") + Formatting.distance(longest))
        }
        if AppSettings.weatherEnabled, let weather = WeatherDetailService.cachedFacts(for: day) {
            facts.append(weather)
        }
        let text = await LocalIntelligence.report(date + " · " + distance, facts: facts)
        try Task.checkCancellation()
        guard !DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy,
              day.modelContext != nil,!day.isDeleted else { return }
        day.summaryText = text
    }
}
