import Foundation

/// Deutsche Namen und Symbole für Google-Aktivitätstypen.
nonisolated enum ActivityName {
    static func display(for type: String?) -> String {
        switch normalized(type) {
        case "walking", "on_foot": "Zu Fuß"
        case "running": "Laufen"
        case "cycling", "on_bicycle": "Fahrrad"
        case "in_passenger_vehicle", "in_vehicle", "driving", "in_car", "motorcycling": "Auto"
        case "in_bus": "Bus"
        case "in_subway", "in_tram": "U-Bahn / Tram"
        case "in_train": "Zug"
        case "flying": "Flug"
        case "in_ferry", "sailing": "Schiff"
        default: "Unterwegs"
        }
    }

    static func symbol(for type: String?) -> String {
        switch normalized(type) {
        case "walking", "on_foot": "figure.walk"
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
        (type ?? "").lowercased()
    }
}
