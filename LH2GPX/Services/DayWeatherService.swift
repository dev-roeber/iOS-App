import CoreLocation
import Foundation
import LH2GPXCore
import SwiftData
import WeatherKit

/// Lädt das Tageswetter für einen Tag einmalig über WeatherKit und speichert es im `Day`.
/// So bleibt die Zahl der WeatherKit-Abrufe klein (Kontingent 500.000 pro Monat).
@MainActor
enum DayWeatherService {
    static func loadIfNeeded(for day: Day) async {
        guard !DataResetCoordinator.shared.busy, AppSettings.weatherEnabled, day.weatherFetchedAt == nil, let location = representativeLocation(of: day) else { return }
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: day.date) else { return }

        do {
            let forecast = try await WeatherService.shared.weather(
                for: location,
                including: .daily(startDate: day.date, endDate: end)
            )
            guard !Task.isCancelled,!DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy,
                  AppSettings.weatherEnabled, day.modelContext != nil,!day.isDeleted,
                  day.weatherFetchedAt == nil,let weather = forecast.first else { return }
            day.weatherSymbol = weather.symbolName
            day.temperatureMax = weather.highTemperature.converted(to: .celsius).value
            day.temperatureMin = weather.lowTemperature.converted(to: .celsius).value
            day.weatherFetchedAt = .now
        } catch {
            // Ohne gültiges WeatherKit-Signing oder ohne Netz bleibt das Wetter leer.
            // Beim nächsten Öffnen des Tages wird es erneut versucht.
        }
    }

    static func apply(_ detail: DayWeatherDetail, to day: Day) {
        guard !Task.isCancelled,!DataResetCoordinator.shared.busy,!ImportCoordinator.shared.busy,
              AppSettings.weatherEnabled,day.modelContext != nil,!day.isDeleted,let weather = detail.day, day.weatherFetchedAt.map({ $0 < detail.fetchedAt }) ?? true else { return }
        day.weatherSymbol = weather.symbolName
        day.temperatureMax = weather.highTemperature.converted(to:.celsius).value
        day.temperatureMin = weather.lowTemperature.converted(to:.celsius).value
        day.weatherFetchedAt = detail.fetchedAt
    }

    static func representativeLocation(of day: Day) -> CLLocation? {
        if let point = day.tracks?.lazy.compactMap({ $0.points.first }).first {
            return CLLocation(latitude: point.latitude, longitude: point.longitude)
        }
        if let visit = day.visits?.first {
            return CLLocation(latitude: visit.latitude, longitude: visit.longitude)
        }
        return nil
    }
}
