import LH2GPXCore
import Foundation

/// Deutsche Namen und Symbole für Google-Aktivitätstypen.
nonisolated enum ActivityName {
    static func display(for type: String?) -> String {
        Mobility(type).label(german: Locale.current.language.languageCode == .german)
    }

    static func symbol(for type: String?) -> String {
        switch normalized(type) {
        case "walking", "on_foot": "figure.walk"
        case "skiing": "figure.skiing.downhill"
        case "running": "figure.run"
        case "cycling", "on_bicycle": "bicycle"
        case "in_passenger_vehicle", "in_vehicle", "driving", "in_car": "car.fill"
        case "motorcycling": "motorcycle"
        case "in_bus": "bus.fill"
        case "in_subway", "in_tram": "tram.fill"
        case "in_train": "train.side.front.car"
        case "flying": "airplane"
        case "in_ferry", "sailing": "ferry.fill"
        default: "location.fill"
        }
    }

    private static func normalized(_ type: String?) -> String {
        LocalQuery.normalized(type ?? "").replacingOccurrences(of: " ", with: "_")
    }
}
