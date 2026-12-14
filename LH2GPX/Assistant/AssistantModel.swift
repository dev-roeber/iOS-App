import LH2GPXCore
import SwiftData
import Foundation
import Observation

/// Chat and Siri use the same local read path. Only a period follow-up is retained.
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
    private var generation = UUID()

    static let suggestions: [LocalizedStringResource] = [
        "Wie weit war ich diesen Monat unterwegs?",
        "Wann war ich zuletzt am See?",
        "Was war meine längste Radtour?",
        "Vergleiche diesen und letzten Monat.",
        "An welchen Tagen war ich am meisten unterwegs?",
    ]

    func send(_ text: String) async {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isResponding else { return }
        let token = generation
        messages.append(Message(role: .user, text: question))
        isResponding = true
        defer { if token == generation { isResponding = false } }
        do {
            let result = try await Self.resolve(question, followUp: lastWasDistance)
            guard token == generation, !Task.isCancelled else { return }
            lastWasDistance = result.distance
            messages.append(Message(role: .assistant, text: result.text))
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            lastWasDistance = false
            messages.append(Message(role: .error, text: String(localized: "Das hat nicht geklappt. Versuche es gleich noch einmal.")))
        }
    }

    func reset() {
        generation = UUID()
        messages = []
        lastWasDistance = false
        isResponding = false
    }

    static func answer(_ question: String) async throws -> String {
        let result = try await resolve(question, followUp: false)
        return result.text
    }

    private static func resolve(_ question: String, followUp: Bool) async throws -> (text: String, distance: Bool) {
        let clarification = String(localized: "Bitte nenne einen eindeutigen Zeitraum oder Ort und stelle nur eine Frage.")
        guard LocalQuery.accepts(question) else { return (clarification, false) }
        let body: String
        var distance = false
        if let range = DistanceQuestion.range(question, followUp: followUp) {
            body = try await distanceAnswer(range)
            distance = true
        } else if let query = HistoryQuestion.parse(question) {
            body = try await HistoryAnswer.read(query, container: DataStore.shared)
        } else if let query = try await LocalIntelligence.plan(question) {
            body = try await LocalReader.read(query, container: DataStore.shared)
            distance = query.operation == .distance
        } else {
            return (clarification, false)
        }
        let source = String(localized: "Quelle: lokal gespeicherter Verlauf")
        return (body + "\n\n" + source, distance)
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
