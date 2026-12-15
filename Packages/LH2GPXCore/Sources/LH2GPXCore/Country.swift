import Foundation

/// Natural Earth 1:10m land polygons. Results describe recorded stays, not border crossings.
public struct Country: Sendable {
    public let code: String
    public let whereAsked: Bool
    private static let names: [String:String] = {
        var result: [String:String] = [:]
        for code in Locale.Region.isoRegions.map(\.identifier).sorted() where code.count == 2 {
            for locale in [Locale(identifier: "de_DE"), Locale(identifier: "en_US")] {
                if let name = locale.localizedString(forRegionCode: code) {
                    result[LocalQuery.normalized(name)] = code
                }
            }
        }
        for (alias, code) in ["usa":"US","u s a":"US","vereinigten staaten":"US","vereinigten staaten von amerika":"US","united states of america":"US","uk":"GB","niederlanden":"NL","holland":"NL","dänemark":"DK","daenemark":"DK"] {
            result[alias] = code
        }
        return result
    }()

    private static let states = ["DE-HH":"Hamburg","DE-BE":"Berlin","DE-HB":"Bremen","DE-BY":"Bayern","DE-SN":"Sachsen","DE-RP":"Rheinland-Pfalz","DE-SL":"Saarland","DE-SH":"Schleswig-Holstein","DE-NI":"Niedersachsen","DE-NW":"Nordrhein-Westfalen","DE-BW":"Baden-Württemberg","DE-BB":"Brandenburg","DE-MV":"Mecklenburg-Vorpommern","DE-HE":"Hessen","DE-TH":"Thüringen","DE-ST":"Sachsen-Anhalt"]
    public var displayName: String { Self.states[code] ?? Locale.current.localizedString(forRegionCode:code) ?? code }

    public static func destination(_ question: String) -> Self? { parse(question, statesAllowed:true) }
    public static func parse(_ question: String, statesAllowed: Bool = false) -> Self? {
        let q = LocalQuery.normalized(question)
        let prefixes = ["war ich mal in ","war ich einmal in ","wann war ich in ","wo war ich in ","war ich schon mal in ","war ich schon einmal in ","war ich jemals in ","war ich in ","when was i in ","where was i in ","have i ever been to ","have i been to "]
        guard let prefix = prefixes.first(where: { q.hasPrefix($0) }) else { return nil }
        return named(String(q.dropFirst(prefix.count)), statesAllowed:statesAllowed,
                     whereAsked:prefix.hasPrefix("wo ") || prefix.hasPrefix("where "))
    }

    public static func named(_ text:String, statesAllowed:Bool = true, whereAsked:Bool = false) -> Self? {
        var name = LocalQuery.normalized(text)
        if let article = ["den ","der ","the ","dem "].first(where: { name.hasPrefix($0) }) { name.removeFirst(article.count) }
        if statesAllowed, let state = states.first(where:{ LocalQuery.normalized($0.value) == name }) {
            return Country(code:state.key,whereAsked:whereAsked)
        }
        guard let code = names[name] else { return nil }
        return Country(code:code,whereAsked:whereAsked)
    }

    private struct Edge: Sendable { let x,y,u,v: Double }
    private var bands: [Int:[Edge]] = [:]
    private init(code: String, whereAsked: Bool) {
        self.code = code
        self.whereAsked = whereAsked
    }

    public func indexed() throws -> Self {
        guard let url = Bundle.module.url(forResource: code, withExtension: "bin", subdirectory: "Borders") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let bytes = try Data(contentsOf: url)
        var result = self
        var i = 0
        func number() throws -> Int {
            guard i + 4 <= bytes.count else { throw CocoaError(.fileReadCorruptFile) }
            defer { i += 4 }
            return bytes.withUnsafeBytes { Int(Int32(littleEndian: $0.loadUnaligned(fromByteOffset: i, as: Int32.self))) }
        }
        while i < bytes.count {
            try Task.checkCancellation()
            let rings = try number()
            guard rings > 0 else { throw CocoaError(.fileReadCorruptFile) }
            for _ in 0..<rings {
                let count = try number()
                guard count >= 4 else { throw CocoaError(.fileReadCorruptFile) }
                var x = try Double(number()) / 1e6, y = try Double(number()) / 1e6
                for _ in 1..<count {
                    let u = try Double(number()) / 1e6, v = try Double(number()) / 1e6
                    if y != v {
                        let edge = Edge(x:x,y:y,u:u,v:v)
                        for band in Int(floor(min(y,v)*10))...Int(floor(max(y,v)*10)) {
                            result.bands[band, default: []].append(edge)
                        }
                    }
                    x = u
                    y = v
                }
            }
        }
        return result
    }

    public func contains(_ point: TrackPoint) -> Bool {
        guard point.isValid else { return false }
        let x = point.longitude, y = point.latitude
        var inside = false
        for edge in bands[Int(floor(y*10))] ?? [] where (edge.y > y) != (edge.v > y) {
            if x < edge.x + (edge.u-edge.x)*(y-edge.y)/(edge.v-edge.y) { inside.toggle() }
        }
        return inside
    }
}

extension Country: CustomStringConvertible {
    public var description: String { code }
}

extension Country {
    /// Keep only one polygon index in memory during the bulk lookup.
    public static func classify(_ points: [TrackPoint]) throws -> [String?] {
        guard let files = Bundle.module.resourceURL?.appendingPathComponent("Borders") else { throw CocoaError(.fileNoSuchFile) }
        let codes = try FileManager.default.contentsOfDirectory(atPath: files.path)
            .filter { $0.count == 6 && $0.hasSuffix(".bin") }.map { String($0.dropLast(4)) }.sorted()
        guard !codes.isEmpty else { throw CocoaError(.fileNoSuchFile) }
        var result = [String?](repeating:nil, count:points.count)
        var remaining = points.indices.filter { points[$0].isValid }
        for code in codes {
            if remaining.isEmpty { break }
            let border = try Country(code:code, whereAsked:false).indexed()
            remaining.removeAll { i in
                guard border.contains(points[i]) else { return false }
                result[i] = code
                return true
            }
        }
        return result
    }
}

/// Explicit local destination context. A new destination replaces the old one;
/// a year correction retains it. No raw conversation is sent to a provider.
public struct DestinationContext: Sendable {
    public let destination: Country
    public let interval: Range<Date>?

    public static func parse(_ question: String, previous: Self?,
                             now: Date = .now, calendar: Calendar = .current) -> Self? {
        guard LocalQuery.accepts(question) else { return nil }
        if let direct = Country.destination(question) {
            return Self(destination: direct, interval: nil)
        }
        let normalized = LocalQuery.normalized(question)
        let words = normalized.split(separator:" ").map(String.init)
        if words.count >= 4 {
            for split in stride(from:words.count-1,through:3,by:-1) {
                if let direct = Country.destination(words.prefix(split).joined(separator:" ")),
                   let range = RegionalScope.dates(words.dropFirst(split).joined(separator:" "),now:now,calendar:calendar) {
                    return Self(destination:direct,interval:range)
                }
            }
        }
        for prefix in ["wann war ich ","wo war ich ","when was i ","where was i "] where normalized.hasPrefix(prefix) {
            let body = String(normalized.dropFirst(prefix.count))
            if let split = body.range(of:" in "),
               let interval = RegionalScope.dates(String(body[..<split.lowerBound]),now:now,calendar:calendar),
               let country = Country.named(String(body[split.upperBound...]),whereAsked:prefix.hasPrefix("wo ") || prefix.hasPrefix("where ")) {
                return Self(destination:country,interval:interval)
            }
        }
        guard let previous else { return nil }
        for prefix in ["und in ", "and in ", "and what about ", "was ist mit "] where normalized.hasPrefix(prefix) {
            let name = String(normalized.dropFirst(prefix.count))
            let intent = previous.destination.whereAsked ? "wo war ich in " : "wann war ich in "
            guard let next = Country.destination(intent + name) else { continue }
            return Self(destination: next, interval: previous.interval)
        }
        for prefix in ["nur ", "only ", "und im ", "and in "] where normalized.hasPrefix(prefix) {
            let phrase = String(normalized.dropFirst(prefix.count))
            guard let interval = RegionalScope.dates(phrase, now: now, calendar: calendar) else { continue }
            return Self(destination: previous.destination, interval: interval)
        }
        return nil
    }
}
