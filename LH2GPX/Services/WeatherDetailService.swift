import CoreLocation
import Foundation
import MapKit
import Observation
import WeatherKit

/// Ausführliches Wetter eines vergangenen Tages (Tageswerte + Stundenverlauf).
/// Liegt nur lokal im Cache-Ordner, nicht in iCloud: so braucht das CloudKit-Schema
/// keine neuen Felder, und WeatherKit wird pro Tag nur einmal gefragt.
nonisolated struct DayWeatherDetail: Codable, Sendable {
    var day: DayWeather?
    var hours: [HourWeather]
    var fetchedAt: Date

    /// Niederschlagssumme aus den Stundenwerten.
    var precipitationTotal: Measurement<UnitLength> {
        let millimeters = hours.reduce(0) { $0 + $1.precipitationAmount.converted(to: .millimeters).value }
        return Measurement(value: millimeters, unit: .millimeters)
    }

    var maxGust: Measurement<UnitSpeed>? {
        hours.compactMap(\.wind.gust).max { $0.value < $1.value }
    }

    var maxUV: Int? {
        hours.map(\.uvIndex.value).max()
    }

    var averageHumidity: Double? {
        hours.isEmpty ? nil : hours.reduce(0) { $0 + $1.humidity } / Double(hours.count)
    }
}

@MainActor
enum WeatherDetailService {
    private static var cacheGeneration = UUID()
    /// Liefert das Wetter eines Tages, aus dem Cache oder frisch von WeatherKit.
    static func detail(for day: Day) async -> DayWeatherDetail? {
        guard !DataResetCoordinator.shared.busy, AppSettings.weatherEnabled,
              let location = DayWeatherService.representativeLocation(of: day),
              let end = Calendar.current.date(byAdding: .day, value: 1, to: day.date) else { return nil }
        let generation = cacheGeneration
        let url = cacheURL(for: day.date, location: location)
        let isPast = end <= .now
        if let cached = read(url), (isPast && cached.fetchedAt >= end) || cached.fetchedAt > .now.addingTimeInterval(-3600) {
            return cached
        }
        do {
            let (daily, hourly) = try await WeatherService.shared.weather(
                for: location,
                including: .daily(startDate: day.date, endDate: end),
                .hourly(startDate: day.date, endDate: end)
            )
            let detail = DayWeatherDetail(day: daily.first, hours: Array(hourly), fetchedAt: .now)
            guard !Task.isCancelled,!DataResetCoordinator.shared.busy, AppSettings.weatherEnabled, generation == cacheGeneration else { return nil }
            write(detail, to: url)
            return detail
        } catch {
            guard !Task.isCancelled,!DataResetCoordinator.shared.busy, AppSettings.weatherEnabled, generation == cacheGeneration else { return nil }
            return read(url)
        }
    }

    /// WeatherKit facts from the device cache.
    static func cachedFacts(for day: Day) -> String? {
        guard let location = DayWeatherService.representativeLocation(of: day),
              let detail = read(cacheURL(for: day.date, location: location)),
              let daily = detail.day else { return nil }
        let de = Locale.current.language.languageCode == .german
        var parts = [
            daily.condition.description,
            "\(Formatting.temperature(daily.lowTemperature)) – \(Formatting.temperature(daily.highTemperature))",
            (de ? "Niederschlag " : "Precipitation ") + Formatting.precipitation(detail.precipitationTotal),
            "Wind " + Formatting.speed(daily.wind.speed),
        ]
        if let uv = detail.maxUV { parts.append((de ? "UV-Index bis " : "UV index up to ") + String(uv)) }
        return parts.joined(separator: ", ")
    }

    static func clearCache() throws {
        cacheGeneration = UUID()
        if FileManager.default.fileExists(atPath:cacheDirectory.path) { try FileManager.default.removeItem(at:cacheDirectory) }
    }

    private static var cacheDirectory: URL {
        URL.cachesDirectory.appending(path: "weather", directoryHint: .isDirectory)
    }

    private static func cacheURL(for date: Date, location: CLLocation) -> URL {
        let day = String(Int(date.timeIntervalSince1970))
        let lat = (location.coordinate.latitude * 100).rounded() / 100
        let lon = (location.coordinate.longitude * 100).rounded() / 100
        return cacheDirectory.appending(path: "\(day)_\(lat)_\(lon).json")
    }

    private static func read(_ url: URL) -> DayWeatherDetail? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DayWeatherDetail.self, from: data)
    }

    private static func write(_ detail: DayWeatherDetail, to url: URL) {
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(detail) {
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        }
    }
}

/// Aktuelles Wetter, Vorhersage und Warnungen für einen Ort (Karte).
@MainActor
@Observable
final class LiveWeatherModel {
    private(set) var weather: Weather?
    private(set) var location: CLLocation?
    private(set) var placeName: String?
    private(set) var errorText: String?
    private(set) var isLoading = false
    @ObservationIgnored private var lastLoad: Date?

    /// Lädt höchstens alle 15 Minuten neu.
    func refresh(fallback: CLLocation?, force: Bool = false) async {
        guard !DataResetCoordinator.shared.busy, AppSettings.weatherEnabled else { return }
        guard !isLoading else { return }
        let manager = CLLocationManager()
        let authorized = [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
        guard let target = (authorized ? manager.location : nil) ?? fallback else {
            errorText = String(localized: "Kein Ort für das Wetter bekannt.")
            return
        }
        if !force, let lastLoad, lastLoad > .now.addingTimeInterval(-900), weather != nil,
           let location, location.distance(from:target) < 1000 { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await WeatherService.shared.weather(for: target)
            guard !Task.isCancelled,!DataResetCoordinator.shared.busy, AppSettings.weatherEnabled else { return }
            weather = result
            location = target
            lastLoad = .now
            errorText = nil
            placeName = await Self.name(for: target)
        } catch {
            errorText = String(localized: "Wetter nicht verfügbar.")
        }
    }

    private static func name(for location: CLLocation) async -> String? {
        guard let request = MKReverseGeocodingRequest(location: location),
              let item = try? await request.mapItems.first else { return nil }
        return item.address?.shortAddress ?? item.name
    }
}
