import Foundation

// Splits, tempo, goals and calendar levels (tested on Linux). Same values as in the Android app.

enum TrackInsights {
    struct Split: Equatable, Identifiable, Sendable {
        let id: Int
        /// The last one is usually shorter than one unit.
        var metres: Double
        /// In motion.
        var seconds: Double
        var ascent: Double
        var speed: Double { seconds > 0 ? metres / seconds : 0 }
    }
    struct SpeedSample: Equatable, Identifiable, Sendable {
        let id: Int
        let metres: Double
        let speed: Double
    }
    struct Result: Equatable, Sendable {
        var splits: [Split] = []
        var speeds: [SpeedSample] = []
    }
    /// A piece of the line with one of five tempo levels.
    struct Piece: Equatable, Identifiable, Sendable {
        let id: Int
        let level: Int
        let points: [TrackPoint]
    }
    static let shortestRest = 100.0

    private static func steps(_ points: [TrackPoint]) -> [(from: TrackPoint, to: TrackPoint, metres: Double, seconds: Double)] {
        zip(points, points.dropFirst()).compactMap { a, b in
            guard b.follows(a) else { return nil }
            let seconds = b.time.timeIntervalSince(a.time)
            let metres = TrackAnalytics.haversine(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
            guard seconds > 0, metres / seconds <= RecordingGate.maximumSpeed else { return nil }
            return (a, b, metres, seconds)
        }
    }

    /// `unit` is 1000 metres or one mile.
    static func make(_ points: [TrackPoint], unit: Double) -> Result {
        guard unit > 0 else { return Result() }
        var result = Result()
        var current = Split(id: 1, metres: 0, seconds: 0, ascent: 0)
        var climb = ClimbCounter()
        var climbed = 0.0
        var total = 0.0
        var speeds: [(metres: Double, speed: Double)] = []
        if let altitude = points.first?.altitude { climb.add(altitude) }
        for step in steps(points) {
            let moving = step.metres / step.seconds >= 0.5
            var left = step.metres
            // A step may cross several limits, for example on a plane.
            while current.metres + left >= unit {
                let part = unit - current.metres
                if moving { current.seconds += step.seconds * part / step.metres }
                current.metres = unit
                current.ascent = climb.ascent - climbed
                climbed = climb.ascent
                result.splits.append(current)
                current = Split(id: current.id + 1, metres: 0, seconds: 0, ascent: 0)
                left -= part
            }
            current.metres += left
            if moving, step.metres > 0 { current.seconds += step.seconds * left / step.metres }
            if let altitude = step.to.altitude { climb.add(altitude) }
            total += step.metres
            speeds.append((total, step.metres / step.seconds))
        }
        current.ascent = climb.ascent - climbed
        if current.metres >= shortestRest { result.splits.append(current) }
        result.speeds = smooth(speeds, total: total)
        return result
    }

    /// Mean of 120 equal parts of the distance.
    private static func smooth(_ speeds: [(metres: Double, speed: Double)], total: Double, count: Int = 120) -> [SpeedSample] {
        guard total > 0 else { return [] }
        var sums = [(Double, Int)](repeating: (0, 0), count: count)
        for entry in speeds {
            let index = min(count - 1, Int(entry.metres / total * Double(count)))
            sums[index].0 += entry.speed
            sums[index].1 += 1
        }
        return sums.enumerated().compactMap { index, sum in
            sum.1 == 0 ? nil : SpeedSample(id: index, metres: (Double(index) + 0.5) / Double(count) * total, speed: sum.0 / Double(sum.1))
        }
    }

    /// Five levels at the quantiles of this track, 0 slow to 4 fast. Equal neighbours become one piece.
    static func pieces(_ points: [TrackPoint], maximum: Int = 400) -> [Piece] {
        let sections = TrackPoint.sections(points).filter { $0.count >= 2 }
        let length = sections.reduce(0) { $0 + $1.count }
        guard length >= 2 else { return [] }
        // Short blocks instead of single steps: fewer lines and less noise.
        let block = max(3, length / maximum)
        var raw: [(speed: Double, points: [TrackPoint])] = []
        for section in sections {
            var start = 0
            while start < section.count - 1 {
                let end = min(section.count - 1, start + block)
                let part = Array(section[start...end])
                let metres = zip(part, part.dropFirst()).reduce(0) {
                    $0 + TrackAnalytics.haversine(lat1: $1.0.lat, lon1: $1.0.lon, lat2: $1.1.lat, lon2: $1.1.lon)
                }
                raw.append((metres / max(0.1, part[part.count - 1].time.timeIntervalSince(part[0].time)), part))
                start = end
            }
        }
        // Standing still would shift all limits.
        let sorted = raw.map(\.speed).filter { $0 >= 0.5 }.sorted()
        let limits = sorted.isEmpty ? [] : (1...4).map { sorted[min(sorted.count - 1, sorted.count * $0 / 5)] }
        let even = (sorted.last ?? 0) - (sorted.first ?? 0) < 0.3
        var result: [Piece] = []
        for entry in raw {
            let level = entry.speed < 0.5 ? 0 : even ? 2 : limits.filter { entry.speed >= $0 }.count
            if let last = result.last, last.level == level, last.points.last == entry.points.first {
                result[result.count - 1] = Piece(id: last.id, level: level, points: last.points + entry.points.dropFirst())
            } else {
                result.append(Piece(id: result.count, level: level, points: entry.points))
            }
        }
        return result
    }

    /// For a shared picture: nobody needs to see where the user lives.
    static func hidingEnds(_ sections: [[TrackPoint]], metres: Double = 200) -> [[TrackPoint]] {
        guard let first = sections.first?.first, let last = sections.last?.last else { return [] }
        func near(_ p: TrackPoint) -> Bool {
            [first, last].contains { TrackAnalytics.haversine(lat1: p.lat, lon1: p.lon, lat2: $0.lat, lon2: $0.lon) < metres }
        }
        return cut(sections, where: near)
    }

    static func hidingZones(_ sections: [[TrackPoint]], zones: [(lat: Double, lon: Double, radius: Double)]) -> [[TrackPoint]] {
        cut(sections) { p in
            zones.contains { TrackAnalytics.haversine(lat1: p.lat, lon1: p.lon, lat2: $0.lat, lon2: $0.lon) < $0.radius }
        }
    }

    private static func cut(_ sections: [[TrackPoint]], where hidden: (TrackPoint) -> Bool) -> [[TrackPoint]] {
        sections.flatMap { section in
            section.split(whereSeparator: hidden).map(Array.init).filter { $0.count >= 2 }
        }
    }
}

/// Distance per week (from Monday) and per month. Stored in the account settings in metres.
enum Goals {
    static let week = "goal_week", month = "goal_month"

    static func value(_ key: String, in settings: [String: JSONValue]) -> Double? {
        guard case .number(let metres)? = settings[key], metres > 0, metres.isFinite else { return nil }
        return metres
    }

    static func weekInterval(_ now: Date, calendar: Calendar) -> DateInterval? {
        var iso = calendar
        iso.firstWeekday = 2
        return iso.dateInterval(of: .weekOfYear, for: now)
    }

    static func sum(_ days: [Date: DayBook.Sum], in interval: DateInterval?) -> Double {
        guard let interval else { return 0 }
        return days.reduce(0) { $1.key >= interval.start && $1.key < interval.end ? $0 + $1.value.metres : $0 }
    }
}

enum DayLevel {
    /// 0 nothing, then up to 5, 15, 40 km and more.
    static func of(_ metres: Double) -> Int {
        metres <= 0 ? 0 : metres < 5000 ? 1 : metres < 15000 ? 2 : metres < 40000 ? 3 : 4
    }

    /// Weeks from Monday with nil for days of other months.
    static func weeks(of month: Date, calendar: Calendar) -> [[Date?]] {
        guard let range = calendar.dateInterval(of: .month, for: month),
              let count = calendar.range(of: .day, in: .month, for: month)?.count else { return [] }
        let lead = (calendar.component(.weekday, from: range.start) + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead)
        cells += (0..<count).map { calendar.date(byAdding: .day, value: $0, to: range.start) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<($0 + 7)]) }
    }
}
