import LH2GPXCore
import SwiftData
import Foundation
import Observation

/// Chat and Siri use the same local read path. Chat retains explicit local filters.
@Observable
final class AssistantModel {
    struct Message: Identifiable, Equatable {
        enum Role { case user, assistant, error }
        let id = UUID()
        let role: Role
        var text: String
        var interval: HistoryFilter? = nil
        var evidence: RecordedEvidence? = nil
        var route: String? = nil
        var completeFreeAnswer: String? = nil
    }

    private(set) var messages: [Message] = []
    private(set) var isResponding = false
    private var context: ConversationContext = .empty
    var lastDistanceAnswer: Bool { context.wasDistance }
    private var knowledge: TravelKnowledge?
    private struct Turn {
        let userID: UUID
        let question: String
        let typed: Bool
        let freeText: Bool
        let includeHistory: Bool
        let previous: ConversationContext
    }
    private var lastTurn: Turn?
    private var freeHistory: [FreeChatPair] = []
    private var freeHistoryScope: String?
    var historyPairCount: Int { freeHistory.count }
    var canRegenerate: Bool {
        lastTurn != nil && !isResponding && pending == nil && activeTask == nil
    }
    private var generation = UUID()
    private var activeTask: Task<Void, Never>?
    private var streamingID: UUID?
    var isStreaming: Bool { streamingID != nil }
    @ObservationIgnored private var streamBuffer = StreamPresentationBuffer()
    @ObservationIgnored private var streamStart = ContinuousClock.now

    private func beginStream(_ id: UUID) {
        streamBuffer = StreamPresentationBuffer()
        streamStart = .now
        streamingID = id
    }

    private func receiveStream(_ value: String, replaces: Bool, index: Int) {
        let duration = streamStart.duration(to: .now).components
        let time = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
        if let text = streamBuffer.receive(value, replaces: replaces, time: time) {
            messages[index].text = text
        }
    }

    private func flushStream(_ index: Int) {
        messages[index].text = streamBuffer.text
    }

    func start(_ text: String, typed: Bool = false, freeText: Bool = false, includeHistory: Bool = false) {
        guard !isResponding, pending == nil, activeTask == nil else { return }
        let token = generation
        activeTask = Task {
            await send(text, typed:typed, freeText:freeText, includeHistory:includeHistory)
            if token == generation { activeTask = nil }
        }
    }

    /// Recompute only the last turn from its original local scope and current
    /// settings. A one-time external grant is never reused automatically.
    func regenerate() {
        guard canRegenerate, let turn = lastTurn,
              let index = messages.firstIndex(where:{ $0.id == turn.userID }) else { return }
        context = turn.previous
        if let pair = freeHistory.last, pair.question == turn.question,
           messages.dropFirst(index).contains(where:{ $0.completeFreeAnswer == pair.answer }) { freeHistory.removeLast() }
        knowledge = nil // reload data; do not reuse an old result snapshot
        messages.removeSubrange(index...)
        lastTurn = nil
        start(turn.question,typed:turn.typed,freeText:turn.freeText,includeHistory:turn.includeHistory)
    }

    func stop() {
        activeTask?.cancel()
        activeTask = nil
        generation = UUID()
        pending = nil
        if let id = streamingID, let index = messages.firstIndex(where: { $0.id == id }) {
            flushStream(index)
            messages[index].text += "\n\n" + String(localized: "Abgebrochen – Antwort unvollständig.")
        }
        streamingID = nil
        isResponding = false
    }

    static let suggestions: [LocalizedStringResource] = [
        "Welche Länder habe ich seit 2015 besucht?",
        "Wie weit war ich diesen Monat unterwegs?",
        "Wann war ich zuletzt am See?",
        "Was war meine längste Radtour?",
        "Vergleiche diesen und letzten Monat.",
        "An welchen Tagen war ich am meisten unterwegs?",
    ]

    struct Pending: Identifiable {
        let id = UUID()
        let spec: ProviderRequest
        let question: String
        let scope: String
        var history: [FreeChatPair] = []
    }
    private struct NeedsConsent: Error {}
    var pending: Pending?
    private var chatGrant: String?

    func send(_ text: String, typed: Bool = false, freeText: Bool = false, includeHistory: Bool = false) async {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard pending == nil, !question.isEmpty, !isResponding else { return }
        let token = generation
        let user = Message(role:.user,text:question)
        lastTurn = Turn(userID:user.id,question:question,typed:typed,freeText:freeText,includeHistory:includeHistory,previous:context)
        messages.append(user)
        isResponding = true
        let trace = ProviderAccess.beginChat()
        var route = "local"
        var actualProvider = "On-device"
        var outcome = "Cancelled"
        var record = true
        defer {
            if record { ProviderAccess.finishChat(trace, provider:actualProvider, route:route, result:outcome) }
            if token == generation { isResponding = false }
        }
        do {
            if freeText {
                context = .empty
                knowledge = nil
                if ProviderAccess.enabled && ProviderAccess.provider == .apple {
                    actualProvider = AIProvider.apple.rawValue
                    route = "appleText"
                    outcome = await performAppleText(question,token:token,includeHistory:includeHistory)
                    return
                }
                let spec: ProviderRequest
                var history: [FreeChatPair] = []
                do {
                    let basic = try ProviderAccess.request(question,mode:.text)
                    let identity = basic.account + "|" + basic.model
                    if freeHistoryScope != identity { freeHistory = []; freeHistoryScope = identity }
                    if includeHistory { history = FreeChatPair.bounded(freeHistory) }
                    spec = history.isEmpty ? basic : try ProviderAccess.request(question,mode:.text,history:history)
                }
                catch {
                    actualProvider = ProviderAccess.provider.rawValue
                    route = "configuration"
                    outcome = ProviderAccess.explanation(error)
                    messages.append(Message(role:.error,text:outcome))
                    return
                }
                record = false // approved external processing owns its own trace
                let item = Pending(spec:spec, question:question, scope:ProviderAccess.sessionScope(spec),history:history)
                if history.isEmpty && (chatGrant == item.scope || UserDefaults.standard.string(forKey:ProviderAccess.grantKey) == item.scope) {
                    await perform(item,token)
                } else { pending = item }
                return
            }
            if MapQuestion.parse(question) == .busiestDay {
                let de = Locale.current.language.languageCode == .german
                guard let evidence = messages.dropLast().last?.evidence, evidence.places,
                      let day = try await evidence.longest(container:DataStore.require()),
                      let span = Calendar.current.dateInterval(of:.day,for:day.date) else {
                    if token == generation {
                        outcome = "Clarification"
                        messages.append(Message(role:.assistant,text:de ? "Für welche Besuchstage soll ich die Tagesstrecken vergleichen?" : "Which visit dates should I compare?",route:"local"))
                    }
                    return
                }
                guard token == generation else { return }
                let range = HistoryFilter(interval:span.start..<span.end)
                context = .period(range,distance:true)
                knowledge = nil
                let caption = de ? "Gesamte Tagesstrecke am Besuchstag, einschließlich Wegen außerhalb des Gebiets." : "Full distance on the visit date, including travel outside the area."
                outcome = "OK"
                messages.append(Message(role:.assistant,text:range.caption + " · " + Formatting.distance(day.distanceMeters) + "\n" + caption,interval:range,route:"local"))
                return
            }
            let plan = AssistantQueryPlan.parse(question,context:context)
            switch plan {
            case .regional(let query):
                let result = try await RecordedEvidence.regional(query,container:DataStore.require())
                guard token == generation,!Task.isCancelled else { return }
                context = .regional(query.scope)
                knowledge = nil
                outcome = "OK"
                messages.append(Message(role:.assistant,text:result.text + "\n\n" + String(localized:"Quelle: lokal gespeicherter Verlauf"),evidence:result,route:"local"))
                return
            case .destination(let next):
                if let result = try await RecordedEvidence.read(question,container:DataStore.require(),destination:next) {
                    guard token == generation, !Task.isCancelled else { return }
                    context = .destination(next)
                    knowledge = nil
                    outcome = "OK"
                    messages.append(Message(role:.assistant,text:result.text + "\n\n" + String(localized:"Quelle: lokal gespeicherter Verlauf"),evidence:result,route:"local"))
                    return
                }
            case .travel(let trip):
                let index: TravelKnowledge
                if !trip.fresh, let knowledge { index = knowledge }
                else { index = try await TravelKnowledge.load(DataStore.require()) }
                guard token == generation, !Task.isCancelled else { return }
                let result = try await index.evaluate(trip)
                guard token == generation, !Task.isCancelled else { return }
                context = .travel(trip)
                knowledge = index
                outcome = "OK"
                messages.append(Message(role:.assistant,text:result.text,evidence:result,route:"local"))
                return
            case .clarify:
                outcome = "Clarification"
                messages.append(Message(role:.assistant,text:Self.clarification(for:context),route:"local"))
                return
            case .unresolved:
                // A fresh question must not inherit hidden constraints.
                context = .empty
                knowledge = nil
            case .longest(let filter):
                let result = try await RecordedEvidence.longestTracks(filter,container:DataStore.require())
                guard token == generation,!Task.isCancelled else { return }
                outcome = "OK"
                messages.append(Message(role:.assistant,text:result.text + "\n\n" + String(localized:"Quelle: lokal gespeicherter Verlauf"),evidence:result,route:"local"))
                return
            case .filter, .query: break
            }
            let result = try await Self.resolve(question, plan:plan, typed:typed)
            guard token == generation, !Task.isCancelled else { return }
            if result.outcome != "Clarification" {
                context = result.context
                knowledge = nil
            }
            route = result.route
            actualProvider = route == "apple" ? AIProvider.apple.rawValue : "On-device"
            outcome = result.outcome
            messages.append(Message(role: .assistant, text: result.text, interval: result.interval, evidence: result.evidence,route:route))
        } catch is NeedsConsent {
            guard token == generation, !Task.isCancelled else { return }
            let spec: ProviderRequest
            do { spec = try ProviderAccess.request(question) }
            catch {
                route = "fallback"
                actualProvider = ProviderAccess.provider.rawValue
                outcome = await fallback(question, token, reason:ProviderAccess.explanation(error))
                return
            }
            record = false
            let item = Pending(spec: spec, question: question, scope: ProviderAccess.sessionScope(spec))
            if chatGrant == item.scope || UserDefaults.standard.string(forKey: ProviderAccess.grantKey) == item.scope {
                await perform(item, token)
            } else { pending = item }
        } catch {
            guard token == generation, !Task.isCancelled else { return }
            outcome = "Error"
            messages.append(Message(role: .error, text: String(localized: "Das hat nicht geklappt. Versuche es gleich noch einmal.")))
        }
    }

    enum Grant { case once, chat, always }
    func approve(_ item: Pending, _ grant: Grant) {
        guard (item.history.isEmpty || grant == .once), pending?.id == item.id, current(item) else { pending = nil; return }
        pending = nil
        if grant == .chat { chatGrant = item.scope }
        if grant == .always { UserDefaults.standard.set(item.scope, forKey: ProviderAccess.grantKey) }
        isResponding = true
        let token = generation
        activeTask = Task {
            await perform(item, token)
            if generation == token { isResponding = false; activeTask = nil }
        }
    }

    private func current(_ item: Pending) -> Bool {
        guard let spec = try? ProviderAccess.request(item.question, mode:item.spec.mode,history:item.history) else { return false }
        return ProviderAccess.sessionScope(spec) == item.scope
    }

    private func perform(_ item: Pending, _ token: UUID) async {
        guard token == generation, current(item), !Task.isCancelled else { return }
        let trace = ProviderAccess.beginChat()
        var route = item.spec.mode == .text ? "externalText" : "externalPlan"
        var outcome = "Cancelled"
        defer { ProviderAccess.finishChat(trace,provider:item.spec.provider.rawValue,route:route,result:outcome) }
        if item.spec.mode == .text {
            let message = Message(role:.assistant,text:"",route:route)
            messages.append(message)
            beginStream(message.id)
            defer { if token == generation { streamingID = nil } }
            do {
                let incomplete = try await ProviderAccess.stream(item.spec) { [self] delta in
                    guard token == generation, current(item), let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
                    receiveStream(delta, replaces: false, index: index)
                }
                guard token == generation, current(item), !Task.isCancelled,
                      let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
                flushStream(index)
                outcome = incomplete == nil ? "OK" : "Incomplete"
                if incomplete == nil {
                    let raw = messages[index].text
                    messages[index].completeFreeAnswer = raw
                    freeHistory = FreeChatPair.bounded(freeHistory + [FreeChatPair(question:item.question,answer:raw)])
                    freeHistoryScope = item.spec.account + "|" + item.spec.model
                }
                if let incomplete {
                    messages[index].text += "\n\n" + String(localized:"Antwort unvollständig:") + " " + incomplete
                }
                messages[index].text += "\n\n" + item.spec.provider.rawValue + " · " + item.spec.model + "\n" + String(localized:"Freie KI-Antwort · ohne Zugriff auf den Standortverlauf.")
            } catch {
                guard token == generation, !Task.isCancelled,
                      let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
                flushStream(index)
                outcome = ProviderAccess.explanation(error)
                messages[index].text += "\n\n" + ProviderAccess.explanation(error) + "\n" + String(localized:"Antwort unvollständig.")
            }
            return
        }
        do {
            let (query, usage) = try await ProviderAccess.perform(item.spec) { try item.spec.plan($0, question:item.question) }
            guard token == generation, current(item) else { return }
            UserDefaults.standard.set(usage, forKey: ProviderAccess.usageKey)
            let body = try await LocalReader.read(query, container: DataStore.require())
            guard token == generation, current(item), !Task.isCancelled else { return }
            let result = Resolution(text:body + "\n\n" + String(localized:"Quelle: lokal gespeicherter Verlauf") + "\n" + item.spec.provider.rawValue + " · " + item.spec.model,
                                    distance:query.operation == .distance,
                                    interval:Self.mapFilter(query),route:route,outcome:"OK")
            context = result.context
            knowledge = nil
            outcome = result.outcome
            messages.append(Message(role:.assistant,text:result.text,interval:result.interval,route:route))
        } catch {
            guard token == generation, current(item), !Task.isCancelled else { return }
            route = "fallback"
            outcome = await fallback(item.question, token, reason: ProviderAccess.explanation(error))
        }
    }

    private func performAppleText(_ question: String, token: UUID, includeHistory: Bool) async -> String {
        if freeHistoryScope != "apple-local" { freeHistory = []; freeHistoryScope = "apple-local" }
        if case .unavailable(let reason) = DaySummaryService.status {
            messages.append(Message(role:.error,text:reason,route:"appleText"))
            return "Error"
        }
        let input: LocalTextInput
        do {
            input = try LocalTextInput(question:question,history:includeHistory ? freeHistory : [],
                                       limit:UserDefaults.standard.object(forKey:ProviderAccess.appleBudgetKey) as? Int ?? 1024)
        } catch {
            messages.append(Message(role:.error,text:ProviderAccess.explanation(error),route:"appleText"))
            return "Error"
        }
        let message = Message(role:.assistant,text:"",route:"appleText")
        messages.append(message)
        beginStream(message.id)
        defer { if token == generation { streamingID = nil } }
        do {
            try await LocalIntelligence.streamText(input) { snapshot in
                guard token == generation, let index = messages.firstIndex(where:{ $0.id == message.id }) else { return }
                receiveStream(snapshot, replaces: true, index: index)
            }
            guard token == generation, !Task.isCancelled,
                  let index = messages.firstIndex(where:{ $0.id == message.id }) else { return "Cancelled" }
            flushStream(index)
            let raw = messages[index].text
            messages[index].completeFreeAnswer = raw
            freeHistory = FreeChatPair.bounded(freeHistory + [FreeChatPair(question:question,answer:raw)])
            let de = Locale.current.language.languageCode == .german
            messages[index].text += de ? "\n\nApple Intelligence · lokal · freie Antwort, keine verifizierten Standortfakten." : "\n\nApple Intelligence · on-device · free answer, not verified location facts."
            return "OK"
        } catch {
            guard token == generation, !Task.isCancelled,
                  let index = messages.firstIndex(where:{ $0.id == message.id }) else { return "Cancelled" }
            flushStream(index)
            messages[index].text += "\n\n" + ProviderAccess.explanation(error) + "\n" + String(localized:"Antwort unvollständig.")
            return "Error"
        }
    }

    var canExplainLocally: Bool {
        guard ProviderAccess.enabled, ProviderAccess.provider == .apple, !isResponding,pending == nil,activeTask == nil,
              let last = messages.last, last.role == .assistant,
              ["local","apple","externalPlan","fallback"].contains(last.route ?? "") else { return false }
        return last.text.utf8.count <= 1800
    }

    /// Keep the factual answer intact; a separately labelled generated
    /// interpretation is optional and only runs on the on-device model.
    func explainLocally() {
        guard canExplainLocally, let facts = messages.last?.text else { return }
        let token = generation
        isResponding = true
        activeTask = Task {
            let trace = ProviderAccess.beginChat()
            var outcome = "Cancelled"
            defer {
                ProviderAccess.finishChat(trace,provider:AIProvider.apple.rawValue,route:"appleSummary",result:outcome)
                if token == generation { isResponding = false; activeTask = nil; streamingID = nil }
            }
            let de = Locale.current.language.languageCode == .german
            let message = Message(role:.assistant,text:"",route:"appleSummary")
            messages.append(message)
            beginStream(message.id)
            do {
                let instruction = de ? "Erkläre ausschließlich diese vorliegenden Fakten verständlich. Erfinde keine zusätzlichen Daten, Zeiten oder Orte. Fakten:\n" : "Explain only these supplied facts clearly. Do not invent extra values, dates or places. Facts:\n"
                let input = try LocalTextInput(question:instruction + facts,limit:512)
                try await LocalIntelligence.streamText(input) { snapshot in
                    guard token == generation,let index = messages.firstIndex(where:{ $0.id == message.id }) else { return }
                    receiveStream(snapshot, replaces: true, index: index)
                }
                guard token == generation,!Task.isCancelled,
                      let index = messages.firstIndex(where:{ $0.id == message.id }) else { return }
                flushStream(index)
                messages[index].text += de ? "\n\nKI-Erläuterung · lokal erzeugt, Originalfakten oben prüfen." : "\n\nAI explanation · on-device, check original facts above."
                outcome = "OK"
            } catch {
                guard token == generation,!Task.isCancelled,
                      let index = messages.firstIndex(where:{ $0.id == message.id }) else { return }
                flushStream(index)
                messages[index].text += "\n\n" + ProviderAccess.explanation(error)
                outcome = "Error"
            }
        }
    }

    private func fallback(_ question: String, _ token: UUID, reason: String? = nil) async -> String {
        guard generation == token, !Task.isCancelled else { return "Cancelled" }
        let result = try? await Self.resolve(question,plan:AssistantQueryPlan.parse(question,context:context))
        guard generation == token, !Task.isCancelled else { return "Cancelled" }
        if let result, result.outcome != "Clarification" { context = result.context; knowledge = nil }
        let de = Locale.current.language.languageCode == .german
        let info = (de ? "Externer Anbieter: " : "External provider: ") + (reason ?? String(localized:"Externe Anfrage nicht nutzbar."))
        let local = result?.outcome == "Clarification" || result == nil
            ? (de ? "Die lokale Auswertung unterstützt diese Kombination noch nicht eindeutig. Es wurde keine Strecke berechnet. Beispiel: „Wie viele Kilometer bin ich 2022 in Norwegen gefahren?“" : "Local analysis could not resolve this combination. No distance was calculated. Try: “How far did I travel in Norway in 2022?”")
            : (result?.text ?? "—")
        messages.append(Message(role:.assistant,text:info + "\n\n" + local,interval:result?.interval,evidence:result?.evidence,route:"fallback"))
        return result?.outcome ?? "Error"
    }

    func reset() {
        stop()
        pending = nil
        chatGrant = nil
        context = .empty
        knowledge = nil
        generation = UUID()
        lastTurn = nil
        freeHistory = []
        freeHistoryScope = nil
        messages = []
        isResponding = false
    }

    static func answer(_ question: String) async throws -> String {
        let result = try await resolve(question, plan:AssistantQueryPlan.parse(question,context:.empty))
        return result.text
    }

    private struct Resolution {
        let text: String
        var distance = false
        var interval: HistoryFilter? = nil
        var evidence: RecordedEvidence? = nil
        var route = "local"
        var outcome = "OK"
        var context: ConversationContext {
            interval.map { .period($0,distance:distance) } ?? .empty
        }
    }

    private static func clarification(for context: ConversationContext) -> String {
        let de = Locale.current.language.languageCode == .german
        switch context {
        case .regional:
            return de ? "Meinst du ein anderes Land, einen Zeitraum, ein Verkehrsmittel oder einen Vergleich? Der bisherige Gebietsfilter bleibt erhalten." :
                        "Do you mean another country, a date range, a travel mode or a comparison? The current region is retained."
        case .destination:
            return de ? "Meinst du ein anderes Land oder einen Zeitraum? Zum Beispiel: „Und in Italien?“ oder „Nur 2019?“. Den bisherigen Filter behalte ich." :
                        "Do you mean another country or a date range? Try “And in Italy?” or “Only 2019?”. The current filter is retained."
        case .travel:
            return de ? "Welchen Reisefilter meinst du? Zum Beispiel „Davon nur Flugreisen“, „Nur Dänemark“ oder „Seit 2018“." :
                        "Which travel filter? Try “Only flights”, “Only Denmark” or “Since 2018”."
        case .period:
            return de ? "Welche Änderung am Zeitraum oder Verkehrsmittel meinst du? Der bisherige Filter bleibt erhalten." :
                        "Which date or activity filter should change? The current filter is retained."
        case .empty:
            return String(localized:"Bitte nenne einen eindeutigen Zeitraum oder Ort und stelle nur eine Frage.")
        }
    }

    private static func mapFilter(_ query: LocalQuery) -> HistoryFilter? {
        guard query.place == nil, !query.cycling, query.operation == .days || query.operation == .distance else { return nil }
        return query.interval.map { HistoryFilter(interval:$0) }
    }

    private static func resolve(_ question: String, plan: AssistantQueryPlan, typed: Bool = false) async throws -> Resolution {
        let clarification = Resolution(text:Self.clarification(for:.empty),outcome:"Clarification")
        guard LocalQuery.accepts(question) else { return clarification }
        let source = "\n\n" + String(localized:"Quelle: lokal gespeicherter Verlauf")
        switch plan {
        case .clarify: return clarification
        case .longest(let filter):
            let result = try await RecordedEvidence.longestTracks(filter,container:DataStore.require())
            return Resolution(text:result.text + source,evidence:result)
        case .regional(let query):
            let result = try await RecordedEvidence.regional(query,container:DataStore.require())
            return Resolution(text:result.text + source,evidence:result)
        case .filter(let filter):
            let body = try await filter.summary(in:DataStore.require())
            let q = LocalQuery.normalized(question)
            let map = ["und wo","wo war ich da","and where","zeige das auf der karte","show on map"].contains(q)
            return Resolution(text:body + source,distance:!map,interval:filter)
        case .query(let query):
            let body = try await LocalReader.read(query,container:DataStore.require())
            return Resolution(text:body + source,distance:query.operation == .distance,interval:mapFilter(query))
        case .destination(let destination):
            if let evidence = try await RecordedEvidence.read(question,container:DataStore.require(),destination:destination) {
                return Resolution(text:evidence.text + source,evidence:evidence)
            }
        case .travel(let trip):
            let index = try await TravelKnowledge.load(DataStore.require())
            let evidence = try await index.evaluate(trip)
            return Resolution(text:evidence.text,evidence:evidence)
        case .unresolved: break
        }
        if let kind = MapQuestion.parse(question), kind != .busiestDay {
            let evidence = try await RecordedEvidence.frequent(kind,container:DataStore.require())
            return Resolution(text:evidence.text,evidence:evidence)
        }
        if let evidence = try await RecordedEvidence.read(question,container:DataStore.require()) {
            return Resolution(text:evidence.text + source,evidence:evidence)
        }
        if let request = VisitIndex.Request.parse(question) {
            return Resolution(text:try await HistoryAnswer.visits(request,container:DataStore.require()) + source)
        }
        if let range = DistanceQuestion.range(question) {
            return Resolution(text:try await distanceAnswer(range) + source,distance:true,interval:HistoryFilter(interval:range))
        }
        if let query = HistoryQuestion.parse(question) {
            return Resolution(text:try await HistoryAnswer.read(query,container:DataStore.require()) + source)
        }
        let query: LocalQuery
        var route = "local"
        if let direct = LocalQuery.direct(question) { query = direct }
        else if typed && ProviderAccess.enabled && ProviderAccess.provider != .apple { throw NeedsConsent() }
        else if ProviderAccess.enabled, DaySummaryService.status == .available {
            route = "apple"
            guard let planned = try await LocalIntelligence.plan(question) else {
                return Resolution(text:clarification.text,route:route,outcome:"Clarification")
            }
            query = planned
        } else { return clarification }
        return Resolution(text:try await LocalReader.read(query,container:DataStore.require()) + source,
                          distance:query.operation == .distance,interval:mapFilter(query),route:route)
    }

    private static func distanceAnswer(_ range: Range<Date>) async throws -> String {
        let meters = try await sum(container: DataStore.require(), range: range)
        let end = Calendar.current.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.lowerBound
        let first = range.lowerBound.formatted(date: .abbreviated, time: .omitted)
        let last = end.formatted(date: .abbreviated, time: .omitted)
        let label = first == last ? first : first + " – " + last
        let value = meters.map { Formatting.distance($0) } ?? String(localized: "In diesem Zeitraum gibt es keine Daten.")
        return label + " · " + value + " · " + String(localized:"Plausibilitätsprüfung")
    }

    @concurrent
    private static func sum(container: ModelContainer, range: Range<Date>) async throws -> Double? {
        let stats = try await StatsModel.load(container:container,year:nil,interval:DateInterval(start:range.lowerBound,end:range.upperBound))
        return stats.dayCount == 0 ? nil : stats.totalMeters
    }
}
