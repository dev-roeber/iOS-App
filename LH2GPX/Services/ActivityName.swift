import Foundation

/// Deutsche Namen und Symbole für Google-Aktivitätstypen.
nonisolated enum ActivityName {
    static func display(for type: String?) -> String {
        switch normalized(type) {
        case "walking", "on_foot": String(localized: "Zu Fuß")
        case "running": String(localized: "Laufen")
        case "cycling", "on_bicycle": String(localized: "Fahrrad")
        case "in_passenger_vehicle", "in_vehicle", "driving", "in_car", "motorcycling": String(localized: "Auto")
        case "in_bus": String(localized: "Bus")
        case "in_subway", "in_tram": String(localized: "U-Bahn / Tram")
        case "in_train": String(localized: "Zug")
        case "flying": String(localized: "Flug")
        case "in_ferry", "sailing": String(localized: "Schiff")
        default: String(localized: "Unterwegs")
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
