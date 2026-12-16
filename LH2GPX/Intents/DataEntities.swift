import AppIntents
import CoreSpotlight
import Foundation
import SwiftData

// MARK: Tage

/// Ein Tag als App-Entität: in Spotlight durchsuchbar und per Siri abrufbar.
nonisolated struct DayEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "Tag", numericFormat: "\(placeholder: .int) Tage")
    static let defaultQuery = DayQuery()

    /// Datum als JJJJ-MM-TT.
    let id: String
    let date: Date
    let title: String?
    let distanceText: String
    let places: [String]
    let activities: [String]

    var dateText: String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }

    var displayRepresentation: DisplayRepresentation {
        let subtitle = ([title == nil ? nil : dateText, distanceText] + [places.prefix(3).joined(separator: ", ")])
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return DisplayRepresentation(
            title: "\(title ?? dateText)",
            subtitle: "\(subtitle)",
            image: DisplayRepresentation.Image(systemName: "calendar")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.contentCreationDate = date
        set.keywords = places + activities + [dateText]
        set.contentDescription = ([distanceText] + activities + places).joined(separator: " · ")
        return set
    }
}

nonisolated struct DayQuery: EntityStringQuery {
    // Existing Spotlight identifiers are UTC date strings, independent of chat time zones.
    static let identifierStyle = Date.ISO8601FormatStyle().year().month().day()
    func entities(for identifiers: [String]) async throws -> [DayEntity] {
        await MainActor.run {
            let dates = Set(identifiers)
            return DataEntities.fetchDays(limit: nil).filter { dates.contains($0.date.formatted(Self.identifierStyle)) }.map(DataEntities.entity(for:))
        }
    }

    func entities(matching string: String) async throws -> [DayEntity] {
        await MainActor.run {
            DataEntities.fetchDays(limit: 1000)
                .filter { day in
                    day.mentions(string)
                        || (day.aiTitle?.localizedStandardContains(string) ?? false)
                        || day.date.formatted(.dateTime.day().month(.wide).year()).localizedStandardContains(string)
                }
                .prefix(30)
                .map(DataEntities.entity(for:))
        }
    }

    func suggestedEntities() async throws -> [DayEntity] {
        await MainActor.run { DataEntities.fetchDays(limit: 10).map(DataEntities.entity(for:)) }
    }
}

/// Öffnet einen Tag (auch beim Tippen auf ein Spotlight-Ergebnis).
struct OpenDayIntent: OpenIntent {
    static let title: LocalizedStringResource = "Tag öffnen"
    static let description = IntentDescription("Öffnet einen Tag mit Karte, Wetter und Rückblick.")

    @Parameter(title: "Tag")
    var target: DayEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppNavigation.shared.open(day: target.date)
        return .result()
    }
}

// MARK: Orte

/// Ein besuchter Ort als App-Entität.
nonisolated struct PlaceEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(name: "Ort", numericFormat: "\(placeholder: .int) Orte")
    static let defaultQuery = PlaceQuery()

    /// Der Ortsname.
    let id: String
    let visitCount: Int
    let lastVisit: Date?
    let latitude: Double
    let longitude: Double

    var displayRepresentation: DisplayRepresentation {
        var subtitle = String(localized: "\(visitCount)× besucht")
        if let lastVisit {
            subtitle += " · " + String(localized: "zuletzt \(lastVisit.formatted(date: .abbreviated, time: .omitted))")
        }
        return DisplayRepresentation(
            title: "\(id)",
            subtitle: "\(subtitle)",
            image: DisplayRepresentation.Image(systemName: "mappin.and.ellipse")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let set = defaultAttributeSet
        set.namedLocation = id
        set.latitude = NSNumber(value: latitude)
        set.longitude = NSNumber(value: longitude)
        set.lastUsedDate = lastVisit
        return set
    }
}

nonisolated struct PlaceQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [PlaceEntity] {
        await MainActor.run {
            let wanted = Set(identifiers)
            return DataEntities.places().filter { wanted.contains($0.id) }
        }
    }

    func entities(matching string: String) async throws -> [PlaceEntity] {
        await MainActor.run {
            Array(DataEntities.places().filter { $0.id.localizedStandardContains(string) }.prefix(30))
        }
    }

    func suggestedEntities() async throws -> [PlaceEntity] {
        await MainActor.run { Array(DataEntities.places().prefix(15)) }
    }
}

/// Zeigt alle Tage an einem Ort.
struct OpenPlaceIntent: OpenIntent {
    static let title: LocalizedStringResource = "Ort öffnen"
    static let description = IntentDescription("Zeigt alle Tage, an denen du an diesem Ort warst.")

    @Parameter(title: "Ort")
    var target: PlaceEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppNavigation.shared.search(target.id)
        return .result()
    }
}

/// „Wann war ich zuletzt am Ammersee?“
struct LastVisitIntent: AppIntent {
    static let title: LocalizedStringResource = "Letzter Besuch"
    static let description = IntentDescription("Sagt, wann du zuletzt an einem Ort warst.")

    @Parameter(title: "Ort")
    var place: PlaceEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let last = place.lastVisit else {
            return .result(dialog: "Ich habe keinen Besuch gefunden.")
        }
        let when = last.formatted(date: .complete, time: .omitted)
        return .result(dialog: "Zuletzt am \(when). Insgesamt warst du \(place.visitCount)-mal dort.")
    }
}

/// Assistent per Siri: stellt eine Frage an „Frag deine Wege“.
struct AskAssistantIntent: AppIntent {
    static var authenticationPolicy: IntentAuthenticationPolicy { .requiresLocalDeviceAuthentication }
    static let title: LocalizedStringResource = "Frag deine Wege"
    static let description = IntentDescription("Beantwortet eine Frage zu deinen Wegen, Strecken und Orten.")

    @Parameter(title: "Frage", requestValueDialog: "Was möchtest du wissen?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let answer = try await AssistantModel.answer(question)
        return .result(value: answer, dialog: "\(answer)")
    }
}

/// Öffnet den Assistenten in der App.
nonisolated struct OpenAssistantIntent: AppIntent {
    static let title: LocalizedStringResource = "Assistent öffnen"
    static let description = IntentDescription("Öffnet den Chat „Frag deine Wege“.")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppNavigation.shared.ask()
        return .result()
    }
}

// MARK: Daten und Spotlight-Index

@MainActor
enum DataEntities {
    static func fetchDays(limit: Int?) -> [Day] {
        var descriptor = FetchDescriptor<Day>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = limit
        return (try? DataStore.require().mainContext.fetch(descriptor)) ?? []
    }

    static func entity(for day: Day) -> DayEntity {
        DayEntity(
            id: day.date.formatted(DayQuery.identifierStyle),
            date: day.date,
            title: day.aiTitle,
            distanceText: Formatting.distance(StatsModel.checkedDistance(for:day)),
            places: Array(Set((day.visits ?? []).compactMap(\.name))).sorted(),
            activities: Array(Set((day.tracks ?? []).compactMap(\.activityType).map { ActivityName.display(for: $0) })).sorted()
        )
    }

    /// Alle benannten Orte, häufigste zuerst.
    static func places() -> [PlaceEntity] {
        let visits = (try? DataStore.require().mainContext.fetch(FetchDescriptor<Visit>())) ?? []
        var grouped: [String: (count: Int, last: Date?, lat: Double, lon: Double)] = [:]
        for visit in visits {
            guard let name = visit.name, !name.isEmpty, !visit.isWaypoint else { continue }
            var entry = grouped[name] ?? (0, nil, visit.latitude, visit.longitude)
            entry.count += 1
            if let start = visit.startDate, start > (entry.last ?? .distantPast) { entry.last = start }
            grouped[name] = entry
        }
        return grouped
            .map { PlaceEntity(id: $0.key, visitCount: $0.value.count, lastVisit: $0.value.last, latitude: $0.value.lat, longitude: $0.value.lon) }
            .sorted { $0.visitCount > $1.visitCount }
    }
}

@MainActor
enum SpotlightService {
    static var isEnabled: Bool {
        !AppSettings.uiTestMode && (UserDefaults.standard.object(forKey: AppSettings.spotlightKey) as? Bool ?? true)
    }

    private static var job: Task<Void, Error>?
    private static var generation = UUID()

    /// Serialize index mutation, including an opt-out or data reset during indexing.
    /// Always rebuild the derived index so deleted days and renamed places do not linger.
    @discardableResult
    static func reindexRecent(dayLimit: Int = 365) async -> Bool {
        guard isEnabled else { return true }
        let days = DataEntities.fetchDays(limit: dayLimit).map(DataEntities.entity(for:))
        let places = Array(DataEntities.places().prefix(300))
        let previous = job
        previous?.cancel()
        let token = UUID(); generation = token
        let next = Task<Void, Error> {
            _ = try? await previous?.value
            try Task.checkCancellation()
            guard isEnabled, token == generation else { return }
            try await rebuild(days: days, places: places)
        }
        job = next
        defer { if token == generation { job = nil } }
        do { try await next.value; return true } catch { return false }
    }

    static func removeAll() async throws {
        guard !AppSettings.uiTestMode else { return }
        let previous = job
        previous?.cancel()
        let token = UUID(); generation = token
        let next = Task<Void, Error> {
            _ = try? await previous?.value
            try await erase()
        }
        job = next
        defer { if token == generation { job = nil } }
        try await next.value
    }

    /// The index is created inside the nonisolated operation.
    private nonisolated static func rebuild(days: [DayEntity], places: [PlaceEntity]) async throws {
        let index = CSSearchableIndex(name: "LH2GPX")
        try await index.deleteAllSearchableItems()
        try Task.checkCancellation()
        try await index.indexAppEntities(days)
        try Task.checkCancellation()
        try await index.indexAppEntities(places)
    }

    private nonisolated static func erase() async throws {
        let index = CSSearchableIndex(name: "LH2GPX")
        try await index.deleteAllSearchableItems()
    }
}
