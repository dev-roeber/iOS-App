import Foundation

public enum Mobility: String, Sendable, CaseIterable {
    case vehicle, motorcycle, bicycle, walking, running, flight, train, bus, tram, subway, ferry, skiing, unknown

    public init(_ value: String?) {
        switch LocalQuery.normalized(value ?? "") {
        case "in passenger vehicle", "in vehicle", "driving", "in car", "car": self = .vehicle
        case "motorcycling", "in motorcycle": self = .motorcycle
        case "cycling", "on bicycle", "biking": self = .bicycle
        case "walking", "on foot": self = .walking
        case "running": self = .running
        case "flying", "in flight", "flight": self = .flight
        case "in train", "train": self = .train
        case "in bus", "bus": self = .bus
        case "in tram", "tram": self = .tram
        case "in subway", "subway": self = .subway
        case "in ferry", "sailing", "ferry": self = .ferry
        case "skiing": self = .skiing
        default: self = .unknown
        }
    }

    public func label(german: Bool) -> String {
        switch self {
        case .vehicle: german ? "Personenfahrzeug" : "Passenger vehicle"
        case .motorcycle: german ? "Motorrad" : "Motorcycle"
        case .bicycle: german ? "Fahrrad" : "Bicycle"
        case .walking: german ? "Zu Fuß" : "Walking"
        case .running: german ? "Laufen" : "Running"
        case .flight: german ? "Flug" : "Flight"
        case .train: german ? "Zug" : "Train"
        case .bus: "Bus"
        case .tram: german ? "Straßenbahn" : "Tram"
        case .subway: german ? "U-Bahn" : "Subway"
        case .ferry: german ? "Schiff / Fähre" : "Boat / ferry"
        case .skiing: german ? "Skifahren" : "Skiing"
        case .unknown: german ? "Unbekannt" : "Unknown"
        }
    }

    public static func request(_ text: String) -> Self? {
        var q = LocalQuery.normalized(text)
        if ["zeig mir die strecken die ich mit dem flugzeug geflogen bin","zeige mir die strecken die ich mit dem flugzeug geflogen bin","wann bin ich geflogen","where did i fly"].contains(q) { return .flight }
        guard let prefix = ["zeige mir ","zeig mir ","zeige ","zeig ","show me ","show "].first(where: { q.hasPrefix($0) }) else { return nil }
        q.removeFirst(prefix.count)
        for word in ["alle ","sämtliche ","meine ","all ","my "] where q.hasPrefix(word) { q.removeFirst(word.count) }
        return switch q {
        case "flüge","flugreisen","flugstrecken","flights": .flight
        case "autofahrten","car trips": .vehicle
        case "motorradfahrten","motorcycle rides": .motorcycle
        case "bahnfahrten","zugfahrten","train rides": .train
        case "busfahrten","bus rides": .bus
        case "fahrten mit der u bahn","subway rides": .subway
        case "straßenbahnfahrten","tram rides": .tram
        case "fährfahrten","ferry rides": .ferry
        case "fahrradfahrten","radtouren","bike rides": .bicycle
        case "fußwege","walks": .walking
        case "läufe","runs": .running
        case "skifahrten","ski trips": .skiing
        case "unbekannten aktivitäten","unbekannte aktivitäten","unknown activities": .unknown
        default: nil
        }
    }
}

public enum MeasurementIssue: String, Sendable {
    case distance, time, speed
    public static func check(meters: Double, start: Date?, end: Date?) -> Self? {
        guard meters.isFinite, meters > 0 else { return .distance }
        guard let start, let end, end > start else { return .time }
        return meters * 3.6 / end.timeIntervalSince(start) > 1200 ? .speed : nil
    }
}

/// Conservative, non-destructive distance eligibility for dashboards. Missing
/// timing is explicitly unverified rather than treating an untimed GPX as zero.
public enum DashboardDistance: Equatable, Sendable {
    case accepted, unverified, excluded
    public static func assess(meters: Double, start: Date?, end: Date?) -> Self {
        guard meters.isFinite, meters >= 0 else { return .excluded }
        if meters == 0 { return .accepted }
        guard let start, let end, start.timeIntervalSinceReferenceDate.isFinite,
              end.timeIntervalSinceReferenceDate.isFinite, end > start else { return .unverified }
        return MeasurementIssue.check(meters: meters, start: start, end: end) == .speed ? .excluded : .accepted
    }
}
