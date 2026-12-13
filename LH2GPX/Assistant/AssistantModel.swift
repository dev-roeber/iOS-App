import Foundation
import FoundationModels
import Observation

/// Chat „Frag deine Wege“: Apple Intelligence beantwortet Fragen zu den eigenen Daten
/// und ruft dafür die Werkzeuge in `AssistantTools` auf. Alles läuft auf dem Gerät.
@Observable
final class AssistantModel {
    struct Message: Identifiable, Equatable {
        enum Role { case user, assistant, error }
        let id = UUID()
        let role: Role
        var text: String
    }

    private(set) var messages: [Message] = []
    private(set) var isResponding = false
    private var session: LanguageModelSession

    static let suggestions: [LocalizedStringResource] = [
        "Wie weit war ich diesen Monat unterwegs?",
        "Wann war ich zuletzt am See?",
        "Was war meine längste Radtour?",
        "Vergleiche diesen und letzten Monat.",
        "An welchen Tagen war ich am meisten unterwegs?",
    ]

    init() {
        session = Self.makeSession()
    }

    static func makeSession() -> LanguageModelSession {
        let today = Date.now
        let calendar = Calendar.current
        let weekday = today.formatted(.dateTime.weekday(.wide))
        let monthStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        return LanguageModelSession(
            tools: [DaysTool(), TotalsTool(), PlaceTool(), LongestTracksTool()],
            instructions: """
                Du bist der Assistent eines persönlichen Bewegungstagebuchs. Heute ist \(weekday), der \
                \(AssistantData.iso(today)); dieser Monat begann am \(AssistantData.iso(monthStart)). \
                Beantworte Fragen zu Wegen, Strecken, Orten und Wetter ausschließlich mit den Werkzeugen. \
                Rechne Zeiträume selbst in JJJJ-MM-TT um. Antworte kurz und freundlich in höchstens vier Sätzen, \
                nenne konkrete Zahlen und Daten aus den Werkzeugen. Wenn die Werkzeuge nichts finden, sag das ehrlich \
                und erfinde nichts. Fragen ohne Bezug zu den Daten beantwortest du in einem Satz und lenkst freundlich zurück. \
                \(DaySummaryService.answerLanguageHint)
                """
        )
    }

    func send(_ text: String) async {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isResponding else { return }
        messages.append(Message(role: .user, text: question))
        isResponding = true
        defer { isResponding = false }
        do {
            let response = try await session.respond(to: question)
            messages.append(Message(role: .assistant, text: response.content))
        } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
            // Kontext voll: neu beginnen und die Frage noch einmal stellen.
            session = Self.makeSession()
            if let response = try? await session.respond(to: question) {
                messages.append(Message(role: .assistant, text: response.content))
            } else {
                messages.append(Message(role: .error, text: String(localized: "Das war zu viel auf einmal. Stell die Frage bitte etwas enger.")))
            }
        } catch LanguageModelSession.GenerationError.guardrailViolation {
            messages.append(Message(role: .error, text: String(localized: "Dazu kann ich leider nichts sagen.")))
        } catch {
            messages.append(Message(role: .error, text: String(localized: "Das hat nicht geklappt. Versuche es gleich noch einmal.")))
        }
    }

    func reset() {
        messages = []
        session = Self.makeSession()
    }

    /// Einmalige Antwort ohne Chatverlauf, z. B. für Siri.
    static func answer(_ question: String) async throws -> String {
        try await makeSession().respond(to: question).content
    }
}
