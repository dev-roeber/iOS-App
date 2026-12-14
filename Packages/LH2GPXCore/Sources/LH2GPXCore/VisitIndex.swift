import Foundation

/// Scoped to one read transaction. No personal data is persisted by the index.
public struct VisitIndex: Sendable {
    private struct Entry: Sendable {
        let point: TrackPoint
        let date: Date
    }
    public enum Match: Equatable, Sendable {
        case missing, ambiguous
        case found(count: Int, first: Date, last: Date)
    }
    public struct Request: Sendable {
        public let name: String
        public let radius: Int?
        public static func parse(_ question: String) -> Self? {
            guard LocalQuery.accepts(question) else { return nil }
            let q = question.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ?.!"))
            for lead in ["wie oft war ich bei ", "how often was i at "] where q.hasPrefix(lead) {
                let name = String(q.dropFirst(lead.count))
                return name.isEmpty ? nil : Self(name: name, radius: nil)
            }
            for (lead, separator) in [("wie oft war ich im umkreis von ", " m um "), ("how often was i within ", " m of ")] where q.hasPrefix(lead) {
                let parts = String(q.dropFirst(lead.count)).components(separatedBy: separator)
                guard parts.count == 2, let meters = Int(parts[0]), (1...50000).contains(meters), !parts[1].isEmpty else { return nil }
                return Self(name: parts[1], radius: meters)
            }
            return nil
        }
    }

    private var labels: [String: Set<String>] = [:]
    private var byID: [String: [Entry]] = [:]
    private var bands: [Int: [Entry]] = [:]
    public init() {}

    public mutating func add(id: String?, name: String?, date: Date, point: TrackPoint) {
        guard point.isValid else { return }
        let key = id?.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = Entry(point: point, date: date)
        bands[Int(floor(point.latitude * 100)), default: []].append(entry)
        guard let key, !key.isEmpty else { return }
        byID[key, default: []].append(entry)
        if let name {
            let label = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty { labels[label, default: []].insert(key) }
        }
    }

    public func search(_ request: Request) -> Match {
        guard let ids = labels[request.name], let id = ids.first, let visits = byID[id],
              let anchor = visits.max(by: { $0.date < $1.date }) else { return .missing }
        guard ids.count == 1 else { return .ambiguous }
        var dates: [Date] = []
        if let meters = request.radius {
            // Latitude bands prefilter candidates, including across the antimeridian.
            let delta = Double(meters) / 110000
            let low = Int(floor((anchor.point.latitude - delta) * 100))
            let high = Int(floor((anchor.point.latitude + delta) * 100))
            for band in low...high {
                for candidate in bands[band] ?? [] where TrackStats.distance(anchor.point, candidate.point) <= Double(meters) {
                    dates.append(candidate.date)
                }
            }
        } else {
            dates = visits.map(\.date)
        }
        guard let first = dates.min(), let last = dates.max() else { return .missing }
        return .found(count: dates.count, first: first, last: last)
    }
}
