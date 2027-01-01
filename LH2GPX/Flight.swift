import Foundation

// Flight along a track, height relief and year in 3D: everything but the drawing (tested on Linux).
// Same values as in the Android app.

/// A track as the camera flies it: evenly by distance, gaps and pauses are skipped.
struct FlightPath: Sendable {
    struct Spot: Equatable, Sendable {
        var lat: Double, lon: Double
        var time: Date
        var altitude: Double?
        /// Metres per second, smoothed like the speed profile.
        var speed: Double
        var metres: Double
        /// Line of the track, and how much of it lies behind.
        var part: Int
        var share: Double
    }

    let parts: [[TrackPoint]]
    let total: Double
    /// Metres from the start for every point.
    private let marks: [[Double]]
    private let speeds: [TrackInsights.SpeedSample]

    /// nil if there is not enough way to fly along.
    init?(_ sections: [[TrackPoint]], speeds: [TrackInsights.SpeedSample]) {
        var total = 0.0
        var parts: [[TrackPoint]] = [], marks: [[Double]] = []
        for section in sections where section.count >= 2 {
            var row = [total]
            for (a, b) in zip(section, section.dropFirst()) {
                total += TrackAnalytics.haversine(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
                row.append(total)
            }
            parts.append(section)
            marks.append(row)
        }
        guard total >= 50 else { return nil }
        self.parts = parts
        self.marks = marks
        self.total = total
        self.speeds = speeds
    }

    /// Length of the flight at normal pace.
    var seconds: Double { min(60, 20 + 2 * total / 1000) }
    /// From the camera to the place it looks at.
    var cameraDistance: Double { min(12_000, max(500, total / 6)) }

    func spot(_ fraction: Double) -> Spot { spot(metres: fraction.isFinite ? fraction * total : 0) }

    func spot(metres wanted: Double) -> Spot {
        let metres = min(total, max(0, wanted))
        let part = Self.index(marks.count) { marks[$0][0] <= metres }
        let row = marks[part]
        let at = min(row.count - 2, Self.index(row.count) { row[$0] <= metres })
        let a = parts[part][at], b = parts[part][at + 1]
        let step = row[at + 1] - row[at]
        let t = step > 0 ? min(1, max(0, (metres - row[at]) / step)) : 0
        let altitude: Double? = if let low = a.altitude, let high = b.altitude { low + (high - low) * t } else { a.altitude ?? b.altitude }
        let length = row[row.count - 1] - row[0]
        return Spot(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t,
                    time: a.time.addingTimeInterval(b.time.timeIntervalSince(a.time) * t), altitude: altitude,
                    speed: speeds.min { abs($0.metres - metres) < abs($1.metres - metres) }?.speed ?? 0,
                    metres: metres, part: part, share: length > 0 ? min(1, max(0, (metres - row[0]) / length)) : 1)
    }

    /// Degrees from north towards a place 3 % of the way ahead.
    func heading(_ fraction: Double) -> Double {
        let ahead = min(2000, max(60, total * 0.03))
        let target = min(total, max(0, fraction * total) + ahead)
        // Near the end the last piece decides, otherwise the camera would spin on the spot.
        let a = spot(metres: min(fraction * total, target - min(ahead, total) * 0.3)), b = spot(metres: target)
        let east = (b.lon - a.lon) * cos(a.lat * .pi / 180), north = b.lat - a.lat
        guard east != 0 || north != 0 else { return 0 }
        return (atan2(east, north) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Turns gently, always the shorter way round.
    static func turned(_ from: Double, to: Double, seconds: Double) -> Double {
        let difference = (to - from + 540).truncatingRemainder(dividingBy: 360) - 180
        return (from + difference * (1 - exp(-max(0, seconds) / 0.8)) + 360).truncatingRemainder(dividingBy: 360)
    }

    /// Last index for which the condition holds, which is true up to some point; at least 0.
    private static func index(_ count: Int, _ holds: (Int) -> Bool) -> Int {
        var low = 0, high = count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if holds(middle) { low = middle } else { high = middle - 1 }
        }
        return low
    }
}

/// The track as a band whose upper edge is the altitude. The longer side measures 1, north is -z.
struct TrackRelief: Equatable, Sendable {
    struct Node: Equatable, Sendable {
        var x: Double, height: Double, z: Double
        /// Tempo level of the way to this node.
        var level: Int
        /// No band from the node before.
        var starts: Bool
    }
    let nodes: [Node]
    /// How much the heights are exaggerated.
    let factor: Int
    let lowest: Double, highest: Double
    let width: Double, depth: Double

    /// nil without altitudes or if the way is practically flat.
    init?(_ pieces: [TrackInsights.Piece], maximum: Int = 400) {
        var all: [(point: TrackPoint, level: Int, starts: Bool)] = []
        for piece in pieces {
            let joined = all.last.map { $0.point == piece.points.first } ?? false
            for (index, point) in piece.points.enumerated() where index > 0 || !joined {
                all.append((point, piece.level, index == 0))
            }
        }
        let altitudes = all.compactMap(\.point.altitude)
        guard all.count >= 2, altitudes.count >= 2, let low = altitudes.min(), let high = altitudes.max(), high - low >= 10 else { return nil }
        var kept: [(point: TrackPoint, level: Int, starts: Bool, altitude: Double)] = []
        let count = min(maximum, all.count)
        var previous = -1
        var last = altitudes[0]
        for number in 0..<count {
            let index = number * (all.count - 1) / (count - 1)
            for entry in all[(previous + 1)...index] { if let altitude = entry.point.altitude { last = altitude } }
            kept.append((all[index].point, all[index].level, all[(previous + 1)...index].contains { $0.starts }, last))
            previous = index
        }
        let lats = all.map(\.point.lat), lons = all.map(\.point.lon)
        let middle = (lat: (lats.min()! + lats.max()!) / 2, lon: (lons.min()! + lons.max()!) / 2)
        let perLat = 111_194.93, perLon = perLat * cos(middle.lat * .pi / 180)
        let width = (lons.max()! - lons.min()!) * perLon, depth = (lats.max()! - lats.min()!) * perLat
        let size = max(width, depth)
        guard size >= 20 else { return nil }
        factor = max(1, Int(0.25 * size / (high - low)))
        lowest = low
        highest = high
        self.width = width / size
        self.depth = depth / size
        let scale = Double(factor) / size
        nodes = kept.map { entry in
            Node(x: (entry.point.lon - middle.lon) * perLon / size, height: (entry.altitude - low) * scale,
                 z: -(entry.point.lat - middle.lat) * perLat / size, level: entry.level, starts: entry.starts)
        }
    }
}

/// One year as a field of bars: a row per month, a column per day.
enum YearRelief {
    struct Bar: Equatable, Sendable {
        let day: Date
        let month: Int, number: Int
        let metres: Double
        /// 0...1, root of the share of the longest day.
        let height: Double
    }

    static func make(_ days: [Date: DayBook.Sum], year: Int, calendar: Calendar) -> [Bar] {
        guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let count = calendar.range(of: .day, in: .year, for: start)?.count else { return [] }
        let list = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map { calendar.startOfDay(for: $0) }
        let longest = list.compactMap { days[$0]?.metres }.max() ?? 0
        return list.map { day in
            let metres = days[day]?.metres ?? 0
            return Bar(day: day, month: calendar.component(.month, from: day), number: calendar.component(.day, from: day),
                       metres: metres, height: longest > 0 ? (metres / longest).squareRoot() : 0)
        }
    }

    /// Years with at least one way, newest first.
    static func years(_ days: [Date: DayBook.Sum], calendar: Calendar) -> [Int] {
        Set(days.filter { $0.value.metres > 0 }.keys.map { calendar.component(.year, from: $0) }).sorted(by: >)
    }
}
