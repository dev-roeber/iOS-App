import Foundation

public enum MapQuestion: Sendable {
    case busiestDay, route, place, longestTrack
    public static func parse(_ question:String) -> Self? {
        switch LocalQuery.normalized(question) {
        case "zeige mir die längste strecke auf der karte", "zeige die längste strecke auf der karte",
             "zeige die längste strecke", "welche war die längste strecke", "längste strecke auf der karte",
             "show my longest route on the map", "show longest route", "longest route": .longestTrack
        case "welcher tag davon war die meiste strecke", "an welchem tag davon bin ich am weitesten gefahren", "welcher tag davon hatte die längste strecke", "which of those days had the longest distance": .busiestDay
        case "welche strecke fahre ich am öftesten", "welche strecke fahre ich am häufigsten", "welche strecke fahre ich am meisten", "what is my most frequent route": .route
        case "welchen ort habe ich am häufigsten besucht", "welchen ort habe ich am öftesten besucht", "wo war ich am häufigsten", "which place have i visited most often": .place
        default: nil
        }
    }

    public static func cell(_ point: TrackPoint) -> String? {
        guard point.isValid else { return nil }
        return "\(Int((point.latitude*500).rounded()))/\(Int((point.longitude*300).rounded()))"
    }
    public static func connection(_ points:[TrackPoint]) -> String? {
        guard let a = points.first, let b = points.last, let x = cell(a), let y = cell(b),
              x != y, TrackStats.distance(a,b) >= 300 else { return nil }
        return [x,y].sorted().joined(separator:"|")
    }
}
