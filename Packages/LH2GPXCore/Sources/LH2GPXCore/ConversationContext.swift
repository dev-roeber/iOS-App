import Foundation

/// Exactly one active factual scope. An unrelated question cannot silently
/// combine a country, trip and day filter from different earlier turns.
public enum ConversationContext: Sendable {
    case empty
    case period(HistoryFilter, distance: Bool)
    case destination(DestinationContext)
    case regional(RegionalScope)
    case travel(TravelPlan)

    public var filter: HistoryFilter? {
        if case .period(let filter, _) = self { return filter }
        return nil
    }
    public var wasDistance: Bool {
        if case .period(_, let distance) = self { return distance }
        return false
    }
    public var destination: DestinationContext? {
        if case .destination(let value) = self { return value }
        return nil
    }
    public var region: RegionalScope? {
        if case .regional(let value) = self { return value }
        return nil
    }
    public var travel: TravelPlan? {
        if case .travel(let value) = self { return value }
        return nil
    }

    /// Explicit references with no supported interpretation must stay local.
    /// Never broaden a scoped question into an unfiltered provider proposal.
    public static func isReference(_ text: String) -> Bool {
        let q = LocalQuery.normalized(text)
        let prefixes = ["und ", "and ", "davon ", "nur ", "only ", "those ",
                        "of those ", "daraus ", "was ist mit ", "what about ",
                        "zeige ausschließlich ", "show only "]
        return prefixes.contains(where: q.hasPrefix) ||
            ["dort","there","darauf","jeweils","them","davon","daraus"].contains(where: {
                q.split(separator:" ").contains(Substring($0))
            })
    }
}

/// A local tool selection is a typed value, not generated executable code.
public enum AssistantQueryPlan: Sendable {
    case filter(HistoryFilter)
    case longest(HistoryFilter?)
    case regional(RegionalDistanceQuery)
    case destination(DestinationContext)
    case travel(TravelPlan)
    case query(LocalQuery)
    case clarify
    case unresolved

    public static func parse(_ question: String, context: ConversationContext,
                             now: Date = .now, calendar: Calendar = .current) -> Self {
        guard LocalQuery.accepts(question) else { return .clarify }
        // A visit scope can seed a distance question, but a plain visit
        // follow-up retains its original visit semantics.
        let prior = context.region ?? context.destination.map { RegionalScope(country:$0.destination,interval:$0.interval) }
        if let value = RegionalDistanceQuery.parse(question,previous:context.region,now:now,calendar:calendar) {
            return .regional(value)
        }
        if context.region == nil, let prior,
           let value = RegionalDistanceQuery.parse(question,previous:prior,now:now,calendar:calendar),
           RegionalDistanceQuery.isDistanceReference(question) {
            return .regional(value)
        }
        if MapQuestion.parse(question) == .longestTrack {
            if let prior { return .regional(RegionalDistanceQuery(scope:prior,output:.longest)) }
            if context.travel != nil { return .clarify }
            return .longest(context.filter)
        }
        if let value = DestinationContext.parse(question, previous:context.destination, now:now, calendar:calendar) {
            return .destination(value)
        }
        if RegionalDistanceQuery.needsClarification(question,previous:context.region) { return .clarify }
        // An explicitly new period/activity query takes precedence over old trip state.
        if let value = HistoryFilter.parse(question, previous:context.filter, now:now, calendar:calendar) {
            return .filter(value)
        }
        if let value = TravelPlan.parse(question, previous:context.travel, calendar:calendar, now:now) {
            return value.output == .clarify ? .clarify : .travel(value)
        }
        if let filter = context.filter, filter.activity == nil, !filter.weekends,
           let value = LocalQuery.continuation(question, interval:filter.interval,
                                               wasDistance:context.wasDistance, now:now, calendar:calendar) {
            return .query(value)
        }
        if ConversationContext.isReference(question) { return .clarify }
        return .unresolved
    }
}

/// Conservative bounds for local free text, independent from cloud/gateway budgets.
public struct LocalTextInput: Sendable {
    public let prompt: String
    public let outputLimit: Int
    public init(question:String,history:[FreeChatPair] = [],limit:Int = 1024) throws {
        guard !question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              question.utf8.count <= 2400,
              !question.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) && $0.value != 10 && $0.value != 9 }) else {
            throw ProviderRequest.Failure.input
        }
        let prefix = history.map { "User: " + $0.question + "\nAssistant: " + $0.answer }.joined(separator:"\n\n")
        let combined = prefix.isEmpty ? question : "Earlier local conversation:\n" + prefix + "\n\nCurrent user question:\n" + question
        guard combined.utf8.count <= 2400 else { throw ProviderRequest.Failure.context }
        prompt = combined
        outputLimit = min(1024,max(128,limit))
    }
}
