import Foundation

// What the app leaves for its widgets. Widgets have no access to the app's own files and
// never load anything themselves; this one small file in the app group is all they get.

/// A route reduced to its outline: x, y, x, y … between 0 and 1, y pointing down. No coordinates.
enum RouteShape {
    static func make(_ points: [(lat: Double, lon: Double)], maxCount: Int = 48) -> [Double] {
        let valid = points.filter { $0.lat.isFinite && $0.lon.isFinite && abs($0.lat) <= 90 && abs($0.lon) <= 180 }
        guard valid.count >= 2, maxCount >= 2 else { return [] }
        let count = min(maxCount, valid.count)
        let picked = (0..<count).map { valid[$0 * (valid.count - 1) / (count - 1)] }
        let scale = cos(picked[0].lat * .pi / 180)
        let xs = picked.map { $0.lon * scale }, ys = picked.map { -$0.lat }
        let minX = xs.min()!, minY = ys.min()!
        let width = xs.max()! - minX, height = ys.max()! - minY
        let size = max(width, height)
        // Less than about 10 metres is only noise.
        guard size > 0.0001 else { return [] }
        let left = minX - (size - width) / 2, top = minY - (size - height) / 2
        var values: [Double] = []
        for index in picked.indices {
            let x: Double = (xs[index] - left) / size
            let y: Double = (ys[index] - top) / size
            values.append((x * 1000).rounded() / 1000)
            values.append((y * 1000).rounded() / 1000)
        }
        return values
    }
}

struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Recording: Codable, Equatable, Sendable {
        var startedAt: Date
        var distance: Double
        var points: Int
        var live: Bool
        var profile: String
        var pausedAt: Date?
        var pausedSeconds: Double?
        /// See RouteShape.
        var shape: [Double]?
    }
    /// The best of the earlier years for one of the next days.
    struct Memory: Codable, Equatable, Sendable {
        var on: Date
        var day: Date
        var years: Int
        var metres: Double
        var title: String { years == 1 ? "Heute vor einem Jahr" : "Heute vor \(years) Jahren" }
    }
    struct Day: Codable, Equatable, Sendable {
        var start: Date
        var metres: Double
    }
    struct Route: Codable, Equatable, Sendable {
        var start: Date
        var seconds: Double
        var metres: Double
        var ascent: Double
        var shape: [Double]
    }
    struct Year: Codable, Equatable, Sendable {
        var year: Int
        var metres: Double
        var months: [Double]
        var activeDays: Int
        var streak: Int
    }

    var updated: Date
    var recording: Recording?
    /// Only days with movement, at most the last `keptDays`.
    static let keptDays = 90
    var days: [Day] = []
    var latest: Route?
    /// From the Webkonto; missing without a paired account.
    var year: Year?
    var total: Double?
    var miles = false
    var paired = false
    /// Optional, because files of earlier versions do not have them. In metres.
    var goalWeek: Double?
    var goalMonth: Double?
    var memories: [Memory]?

    func memory(on now: Date, calendar: Calendar = .current) -> Memory? {
        memories?.first { calendar.isDate($0.on, inSameDayAs: now) }
    }

    /// Distance since Monday or since the first of the month.
    func sum(ofWeek week: Bool, until now: Date, calendar: Calendar = .current) -> Double {
        var iso = calendar
        iso.firstWeekday = 2
        guard let start = iso.dateInterval(of: week ? .weekOfYear : .month, for: now)?.start else { return 0 }
        return lastDays(31, until: now, calendar: calendar).filter { $0.start >= start }.reduce(0) { $0 + $1.metres }
    }

    /// Whole weeks from Monday, the last one is the current; nil for days to come.
    func weeks(_ count: Int, until now: Date, calendar: Calendar = .current) -> [[Day?]] {
        let today = (calendar.component(.weekday, from: now) + 5) % 7
        let days: [Day?] = lastDays((count - 1) * 7 + today + 1, until: now, calendar: calendar).map { $0 } + Array(repeating: nil, count: 6 - today)
        return stride(from: 0, to: days.count, by: 7).map { Array(days[$0..<($0 + 7)]) }
    }

    /// Distances of the last `count` days, oldest first, without gaps. The running recording is
    /// not stored yet and counts for today.
    func lastDays(_ count: Int, until now: Date, calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            var metres = days.filter { calendar.isDate($0.start, inSameDayAs: day) }.reduce(0) { $0 + $1.metres }
            if back == 0, let recording, calendar.isDate(recording.startedAt, inSameDayAs: now) { metres += recording.distance }
            return Day(start: day, metres: metres)
        }
    }

    // MARK: File in the app group

    static let group = "group.de.roeber.LH2GPXWrapper"

    static var url: URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("WidgetSnapshotV1.json")
        #else
        nil
        #endif
    }

    static func load(from file: URL? = url) -> WidgetSnapshot? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save(to file: URL? = url) throws {
        guard let file else { return }
        let data = try JSONEncoder().encode(self)
        #if os(iOS)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: file, options: .atomic)
        #endif
    }
}

extension WidgetSnapshot {
    /// Shown in the widget gallery of iOS, where no real data may appear.
    static func example(now: Date = Date(), calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let metres = [12600.0, 8400, 0, 5200, 3100, 7800, 16200, 2400, 9100, 4300]
        let days = (0..<84).compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { Day(start: $0, metres: metres[back % metres.count]) }
        }
        // An invented round trip along streets, metres to the east and north.
        let way: [(Double, Double)] = [
            (0, 0), (-40, 420), (60, 760), (40, 1120), (380, 1180), (700, 1150), (780, 1420), (1150, 1530),
            (1480, 1500), (1560, 1720), (1930, 1760), (2260, 1650), (2580, 1690), (2900, 1560), (2950, 1270), (2720, 1080),
            (2760, 800), (3060, 690), (3010, 350), (2640, 290), (2330, 360), (2190, 120), (1850, 60), (1560, 140),
            (1230, 90), (1120, -130), (760, -170), (420, -110), (300, 20)
        ]
        let loop = way.map { (lat: 47.5 + $0.1 / 111_195, lon: 11.0 + $0.0 / 75_120) }
        var example = WidgetSnapshot(updated: now, days: days.reversed())
        example.latest = Route(start: today.addingTimeInterval(8 * 3600), seconds: 5040, metres: 12600, ascent: 340, shape: RouteShape.make(loop))
        example.year = Year(year: calendar.component(.year, from: now), metres: 1_840_000,
                            months: [90_000, 110_000, 140_000, 170_000, 210_000, 230_000, 240_000, 220_000, 160_000, 120_000, 90_000, 60_000],
                            activeDays: 212, streak: 6)
        example.total = 9_350_000
        example.paired = true
        example.goalWeek = 60_000
        example.goalMonth = 250_000
        example.memories = [Memory(on: today, day: calendar.date(byAdding: .year, value: -1, to: today) ?? today, years: 1, metres: 18_400)]
        return example
    }
}
