#if DEBUG
import Foundation
import LH2GPXCore
import SwiftData

/// Beispieldaten für Entwicklung und Vorschauen, bis der Import fertig ist.
@MainActor
enum SampleData {
    static func insert(into context: ModelContext) {
        let calendar = Calendar.current
        for offset in 0..<5 {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: .now) else { continue }
            let day = Day(date: date)
            context.insert(day)

            let start = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: date) ?? date
            let points = (0..<40).map { step in
                TrackPoint(
                    latitude: 52.5200 + Double(step) * 0.0009 + Double(offset) * 0.004,
                    longitude: 13.4050 + sin(Double(step) / 6) * 0.004,
                    timestamp: start.addingTimeInterval(Double(step) * 45)
                )
            }
            let track = Track(name: "Beispielweg", source: .recording, points: points, activityType: "walking")
            track.day = day

            let visit = Visit(
                name: "Alexanderplatz",
                latitude: 52.5219,
                longitude: 13.4132,
                startDate: start.addingTimeInterval(-3600),
                endDate: start
            )
            visit.day = day
            day.recalculateDistance()
        }
        try? context.save()
    }

    static func deleteAll(in context: ModelContext) {
        try? context.delete(model: Track.self)
        try? context.delete(model: Visit.self)
        try? context.delete(model: Day.self)
        try? context.save()
    }
}
#endif
