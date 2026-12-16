import Foundation

/// A model may propose an operation and quote input. Only this parser assigns dates.
public struct LocalQuery: Sendable, Equatable {
    public enum Operation: String, Sendable { case distance, days, visits, longest, weather }
    public let operation: Operation
    public let interval: Range<Date>?
    public let place: String?
    public let cycling: Bool

    public static func accepts(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 1200 && value.count <= 480 &&
        value.rangeOfCharacter(from: .controlCharacters) == nil
    }

    public static func normalized(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    public static func direct(_ question: String, now: Date = .now, calendar: Calendar = .current) -> Self? {
        let q = normalized(question)
        switch q {
        case "was war meine längste radtour", "what was my longest bike ride":
            return Self(operation: .longest, interval: nil, place: nil, cycling: true)
        case "was war mein längster weg", "what was my longest trip":
            return Self(operation: .longest, interval: nil, place: nil, cycling: false)
        default: break
        }
        let patterns: [(String, Operation)] = [("zeige mir auf der karte wo ich ", .days), ("zeige meine wege ", .days), ("show my routes ", .days), ("wie weit war ich ", .distance), ("how far did i travel ", .distance), ("wo war ich ", Operation.days), ("where was i ", .days),
                             ("wie war das wetter ", .weather), ("what was the weather like ", .weather)]
        for (prefix, op) in patterns {
            guard q.hasPrefix(prefix) else { continue }
            var phrase = String(q.dropFirst(prefix.count))
            if prefix == "zeige mir auf der karte wo ich " && phrase.hasSuffix(" war") { phrase.removeLast(4) }
            if op == .distance && phrase.hasSuffix(" unterwegs") { phrase.removeLast(10) }
            if let range = dates(phrase, now: now, calendar: calendar) {
                return Self(operation: op, interval: range, place: nil, cycling: false)
            }
        }
        return nil
    }

    /// Only inherit an unfiltered time scope, never a hidden location or transport filter.
    public static func continuation(_ text: String, interval: Range<Date>, wasDistance: Bool,
                                    now: Date = .now, calendar: Calendar = .current) -> Self? {
        let q = normalized(text)
        let op: Operation
        switch q {
        case "und wie weit", "und wie viele kilometer", "and how far": op = .distance
        case "und wo", "wo war ich da", "and where": op = .days
        case "und das wetter", "and the weather": op = .weather
        default:
            guard let prefix = ["und ", "and "].first(where: { q.hasPrefix($0) }),
                  let range = dates(String(q.dropFirst(prefix.count)), now: now, calendar: calendar) else { return nil }
            return Self(operation: wasDistance ? .distance : .days, interval: range, place: nil, cycling: false)
        }
        return Self(operation: op, interval: interval, place: nil, cycling: false)
    }

    public static func validated(question: String, action: String, period: String, place: String,
                                 now: Date = .now, calendar: Calendar = .current) -> Self? {
        guard accepts(question), let op = Operation(rawValue: action) else { return nil }
        let q = normalized(question)
        let token = period.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = place.trimmingCharacters(in: .whitespacesAndNewlines)
        func quoted(_ text: String) -> Bool {
            !normalized(text).isEmpty && (" " + q + " ").contains(" " + normalized(text) + " ")
        }
        guard name.isEmpty || (name.count <= 80 && quoted(name) &&
            question.localizedCaseInsensitiveContains(name) && (op == .visits || op == .days)) else { return nil }
        if op == .visits && name.isEmpty { return nil }
        let padded = " " + q + " "
        switch op {
        case .distance:
            guard ["weit","strecke","kilometer","km","distance","far","miles"].contains(where: { q.contains($0) }) else { return nil }
        case .longest:
            guard q.contains("längst") || q.contains("longest") else { return nil }
        case .weather:
            guard ["wetter","temperatur","weather","temperature"].contains(where: { q.contains($0) }) else { return nil }
        case .visits, .days: break
        }
        if op == .distance || op == .longest {
            guard ![" nach "," von "," bis "," to "," from "," via "].contains(where: { padded.contains($0) }) else { return nil }
        }
        if q.contains("vergleich") || q.contains("compare") || q.contains(" vor einer ") { return nil }
        let range: Range<Date>?
        if token.isEmpty {
            guard op == .visits || op == .longest else { return nil }
            range = nil
        } else {
            guard quoted(token), let resolved = dates(token, now: now, calendar: calendar) else { return nil }
            range = resolved
        }
        // Never silently discard another temporal qualifier or an activity filter.
        let rest = padded.replacingOccurrences(of: " " + normalized(token) + " ", with: " ").replacingOccurrences(of: " " + normalized(name) + " ", with: " ")
        let months = ["januar","january","februar","february","märz","march","april","mai","may","juni","june",
                      "juli","july","august","september","oktober","october","november","dezember","december"]
        let timeWords = months + ["heute","gestern","woche","monat","jahr","today","yesterday","week","month","year","morgen","last"]
        let words = rest.split(separator: " ").map(String.init)
        guard !words.contains(where: { ($0 != "last" || op != .visits) && (timeWords.contains($0) || $0.contains(where: { $0.isNumber })) }) else { return nil }
        let bike = words.contains { ["rad","fahrrad","radtour","bike","cycling"].contains($0) }
        guard !bike || op == .longest else { return nil }
        guard !words.contains(where: { ["auto","zug","fuß","car","train","walking","running","laufen","bus"].contains($0) }) else { return nil }
        return Self(operation: op, interval: range, place: name.isEmpty ? nil : name, cycling: bike)
    }

    public static func dates(_ phrase: String, now: Date, calendar: Calendar) -> Range<Date>? {
        let q = normalized(phrase)
        if let range = DistanceQuestion.range(q, followUp: true, now: now, calendar: calendar) { return range }
        let today = calendar.startOfDay(for: now)
        if let count = ["letzte 7 tage":7, "letzten 7 tage":7, "last 7 days":7,
                        "letzte 30 tage":30, "letzten 30 tage":30, "last 30 days":30][q],
           let start = calendar.date(byAdding: .day, value: 1-count, to: today),
           let end = calendar.date(byAdding: .day, value: 1, to: today) { return start..<end }
        var words = q.split(separator: " ").map(String.init)
        if let first = words.first, ["am","im","in","on"].contains(first) { words.removeFirst() }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        func day(_ year: Int, _ month: Int, _ day: Int) -> Date? {
            guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
                  let date = cal.date(from: DateComponents(year: year, month: month, day: day)),
                  cal.component(.day, from: date) == day else { return nil }
            return date
        }
        if words.count == 3, let a = Int(words[0]), let b = Int(words[1]), let c = Int(words[2]) {
            let iso = words[0].count == 4
            guard (iso || words[2].count == 4), let start = day(iso ? a : c,b,iso ? c : a),
                  let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
            return start..<end
        }
        if words.count == 1, words[0].count == 4, let year = Int(words[0]),
           let start = day(year,1,1), let end = day(year+1,1,1) { return start..<end }
        guard (1...2).contains(words.count) else { return nil }
        let months = ["januar january","februar february","märz march","april","mai may","juni june","juli july",
                      "august","september","oktober october","november","dezember december"]
        guard let index = months.firstIndex(where: { $0.split(separator: " ").contains(Substring(words[0])) }) else { return nil }
        let current = cal.component(.year, from: now)
        var year = current - (index+1 > cal.component(.month, from: now) ? 1 : 0)
        if words.count == 2 {
            guard words[1].count == 4, let value = Int(words[1]) else { return nil }
            year = value
        }
        guard let start = day(year,index+1,1), let end = cal.date(byAdding: .month, value: 1, to: start) else { return nil }
        return start..<end
    }
}
