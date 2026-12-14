import LH2GPXCore
import SwiftData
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
    private var lastWasDistance = false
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
            let range = DistanceQuestion.range(question, followUp: lastWasDistance)
            lastWasDistance = range != nil
            if let range {
                let answer = try await Self.distanceAnswer(range)
                messages.append(Message(role: .assistant, text: answer))
                return
            }
            if let query = HistoryQuestion.parse(question) {
                let answer = try await HistoryAnswer.read(query, container: DataStore.shared)
                messages.append(Message(role: .assistant, text: answer))
                return
            }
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
        lastWasDistance = false
        session = Self.makeSession()
    }

    /// Einmalige Antwort ohne Chatverlauf, z. B. für Siri.
    static func answer(_ question: String) async throws -> String {
        if let range = DistanceQuestion.range(question) {
            return try await distanceAnswer(range)
        }
        if let query = HistoryQuestion.parse(question) {
            return try await HistoryAnswer.read(query, container: DataStore.shared)
        }
        return try await makeSession().respond(to: question).content
    }

    private static func distanceAnswer(_ range: Range<Date>) async throws -> String {
        let meters = try await sum(container: DataStore.shared, range: range)
        let end = Calendar.current.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.lowerBound
        let first = range.lowerBound.formatted(date: .abbreviated, time: .omitted)
        let last = end.formatted(date: .abbreviated, time: .omitted)
        let label = first == last ? first : first + " – " + last
        let value = meters.map { Formatting.distance($0) } ?? String(localized: "In diesem Zeitraum gibt es keine Daten.")
        return label + " · " + value
    }

    @concurrent
    private static func sum(container: ModelContainer, range: Range<Date>) async throws -> Double? {
        let start = range.lowerBound, end = range.upperBound
        let context = ModelContext(container)
        let descriptor = FetchDescriptor<Day>(predicate: #Predicate { $0.date >= start && $0.date < end })
        let rows = try context.fetch(descriptor)
        var total: Double?
        for row in rows where row.distanceMeters.isFinite && row.distanceMeters >= 0 {
            total = (total ?? 0) + row.distanceMeters
        }
        return total
    }
}
