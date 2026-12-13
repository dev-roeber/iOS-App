import Foundation
import Observation

/// Gemeinsamer Navigationszustand, damit Siri, Spotlight und Kurzbefehle
/// direkt zu einem Tag, einem Ort oder zum Assistenten springen können.
@Observable
final class AppNavigation {
    static let shared = AppNavigation()

    enum Tab: Hashable {
        case map, days, stats, more
    }

    var tab: Tab = .map
    /// Tag, der in „Tage“ geöffnet werden soll.
    var dayToOpen: Date?
    /// Suchtext, der in „Tage“ gesetzt werden soll (z. B. ein Ort aus Spotlight).
    var searchToApply: String?
    var showAssistant = false
    /// Frage, mit der der Assistent startet.
    var assistantQuestion: String?

    func open(day date: Date) {
        tab = .days
        dayToOpen = Calendar.current.startOfDay(for: date)
    }

    func search(_ text: String) {
        tab = .days
        searchToApply = text
    }

    func ask(_ question: String? = nil) {
        assistantQuestion = question
        showAssistant = true
    }
}
