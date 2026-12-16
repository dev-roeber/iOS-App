import Foundation

/// Zahlen mit Einheit. Beachtet die Einstellung „Einheiten“ (System, metrisch, imperial).
nonisolated enum Formatting {
    static var units: UnitPreference {
        UnitPreference(rawValue: UserDefaults.standard.string(forKey: AppSettings.unitsKey) ?? "") ?? .system
    }

    static var usesMetric: Bool {
        switch units {
        case .metric: true
        case .imperial: false
        case .system: Locale.current.measurementSystem != .us
        }
    }

    private static func format<U: Dimension>(_ value: Double, _ unit: U, digits: ClosedRange<Int> = 0...0, width: Measurement<U>.FormatStyle.UnitWidth = .abbreviated) -> String {
        Measurement(value: value, unit: unit).formatted(
            .measurement(width: width, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(digits)))
        )
    }

    static func distance(_ meters: Double) -> String {
        guard meters.isFinite, meters >= 0 else { return "—" }
        if usesMetric {
            if meters < 1000 { return format(meters, UnitLength.meters) }
            return format(meters / 1000, UnitLength.kilometers, digits: meters < 100_000 ? 0...1 : 0...0)
        }
        let miles = meters / 1609.344
        if miles < 0.1 { return format(meters * 3.28084, UnitLength.feet) }
        return format(miles, UnitLength.miles, digits: miles < 100 ? 0...1 : 0...0)
    }

    /// Strecke als Zahl in km bzw. mi, für Diagramm-Achsen.
    static func distanceValue(_ meters: Double) -> Double {
        usesMetric ? meters / 1000 : meters / 1609.344
    }

    static var distanceUnitSymbol: String { usesMetric ? "km" : "mi" }

    static func temperature(_ celsius: Double) -> String {
        let value = temperatureValue(celsius)
        guard value.isFinite else { return "—" }
        let rounded = value.rounded(.toNearestOrEven)
        let normalized = rounded == 0 ? 0.0 : rounded
        return usesMetric
            ? format(normalized, UnitTemperature.celsius, width: .narrow)
            : format(normalized, UnitTemperature.fahrenheit, width: .narrow)
    }

    static func temperatureValue(_ celsius: Double) -> Double {
        usesMetric ? celsius : celsius * 9 / 5 + 32
    }

    static func temperature(_ measurement: Measurement<UnitTemperature>) -> String {
        temperature(measurement.converted(to: .celsius).value)
    }

    static func elevation(_ meters: Double) -> String {
        guard meters.isFinite else { return "—" }
        return usesMetric ? format(meters, UnitLength.meters) : format(meters * 3.28084, UnitLength.feet)
    }

    static func elevationValue(_ meters: Double) -> Double {
        usesMetric ? meters : meters * 3.28084
    }

    static var elevationUnitSymbol: String { usesMetric ? "m" : "ft" }

    /// Geschwindigkeit aus Meter pro Sekunde.
    static func speed(_ metersPerSecond: Double) -> String {
        guard metersPerSecond.isFinite, metersPerSecond >= 0 else { return "—" }
        let value = usesMetric
            ? format(metersPerSecond * 3.6, UnitSpeed.kilometersPerHour, digits: 0...1)
            : format(metersPerSecond * 2.236936, UnitSpeed.milesPerHour, digits: 0...1)
        return value.replacingOccurrences(of: "/", with: "\u{2060}/\u{2060}")
    }

    static func speedValue(_ metersPerSecond: Double) -> Double {
        usesMetric ? metersPerSecond * 3.6 : metersPerSecond * 2.236936
    }

    static var speedUnitSymbol: String { usesMetric ? "km/h" : "mph" }

    static func speed(_ measurement: Measurement<UnitSpeed>) -> String {
        speed(measurement.converted(to: .metersPerSecond).value)
    }

    /// Niederschlag in mm bzw. Zoll.
    static func precipitation(_ measurement: Measurement<UnitLength>) -> String {
        usesMetric
            ? format(measurement.converted(to: .millimeters).value, UnitLength.millimeters, digits: 0...1)
            : format(measurement.converted(to: .inches).value, UnitLength.inches, digits: 0...2)
    }

    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    static func duration(from start: Date?, to end: Date?) -> String? {
        guard let start, let end, end > start else { return nil }
        return duration(end.timeIntervalSince(start))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        return Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
