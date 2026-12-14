import Foundation

/// WeatherKit observations only. Never infer an activity from the weather.
@MainActor
enum WeatherInsightService {
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: AppSettings.weatherInsightKey) as? Bool ?? true
    }

    static func cached(for day: Day) -> String? {
        guard isEnabled, AppSettings.weatherEnabled else { return nil }
        return WeatherDetailService.cachedFacts(for: day)
    }

    static func clear() {
        // Also remove legacy generated sentences on explicit cache reset.
        try? FileManager.default.removeItem(at: URL.cachesDirectory.appending(path: "weather-insights.json"))
    }
}
