import Foundation

// What the map shows and when (tested on Linux): period, playing through, "Wann war ich hier?", rain radar times.

/// The ways of one period. Written as text, for example "2022", "2022-08" or "2022-08-14".
enum MapSpan: Hashable, Sendable {
    case newest, all, year(Int), month(Int, Int), day(Int, Int, Int)

    init(day: Date, calendar: Calendar) {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        self = .day(c.year ?? 0, c.month ?? 1, c.day ?? 1)
    }

    /// The same kind of period around another day.
    func moved(to day: Date, calendar: Calendar) -> MapSpan {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        switch self {
        case .year: return .year(c.year ?? 0)
        case .month: return .month(c.year ?? 0, c.month ?? 1)
        case .day: return .day(c.year ?? 0, c.month ?? 1, c.day ?? 1)
        default: return self
        }
    }

    /// nil for periods without a beginning and an end.
    func interval(_ calendar: Calendar) -> DateInterval? {
        switch self {
        case .newest, .all: return nil
        case .year(let y): return calendar.date(from: DateComponents(year: y)).flatMap { calendar.dateInterval(of: .year, for: $0) }
        case .month(let y, let m): return calendar.date(from: DateComponents(year: y, month: m)).flatMap { calendar.dateInterval(of: .month, for: $0) }
        case .day(let y, let m, let d): return calendar.date(from: DateComponents(year: y, month: m, day: d)).flatMap { calendar.dateInterval(of: .day, for: $0) }
        }
    }

    /// The nearest period of the same kind with ways before or after this one. `days` in order.
    func neighbour(_ forward: Bool, days: [Date], calendar: Calendar) -> MapSpan? {
        guard let own = interval(calendar) else { return nil }
        let found = forward ? days.first { $0 >= own.end } : days.last { $0 < own.start }
        return found.map { moved(to: $0, calendar: calendar) }
    }
}

/// A way on the map with the rectangle around it, so that a search need not look at every point.
struct MapWay: Sendable {
    let track: UUID
    let local: Bool
    /// Part of a long history such as an import: the day is opened instead of the whole.
    let history: Bool
    let way: Way
    let south, north, west, east: Float

    init?(track: UUID, local: Bool, history: Bool, way: Way) {
        guard way.places.count >= 4 else { return nil }
        self.track = track
        self.local = local
        self.history = history
        self.way = way
        var s = Float.infinity, n = -Float.infinity, w = Float.infinity, e = -Float.infinity
        for index in stride(from: 0, to: way.places.count - 1, by: 2) {
            s = min(s, way.places[index]); n = max(n, way.places[index])
            w = min(w, way.places[index + 1]); e = max(e, way.places[index + 1])
        }
        south = s; north = n; west = w; east = e
    }

    /// Metres from a place to the way, nil if it is farther away than `reach`.
    func distance(lat: Double, lon: Double, within reach: Double) -> Double? {
        let high = reach / 111_195, scale = max(0.01, cos(lat * .pi / 180)), wide = high / scale
        guard lat >= Double(south) - high, lat <= Double(north) + high, lon >= Double(west) - wide, lon <= Double(east) + wide else { return nil }
        // Flat around the place, good enough for some kilometres.
        func flat(_ index: Int) -> (x: Double, y: Double) {
            ((Double(way.places[index + 1]) - lon) * scale * 111_195, (Double(way.places[index]) - lat) * 111_195)
        }
        var best = Double.infinity, a = flat(0)
        for index in stride(from: 2, to: way.places.count - 1, by: 2) {
            let b = flat(index), dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
            let t = length > 0 ? min(1, max(0, -(a.x * dx + a.y * dy) / length)) : 0
            let x = a.x + t * dx, y = a.y + t * dy
            best = min(best, x * x + y * y)
            a = b
        }
        return best <= reach * reach ? best.squareRoot() : nil
    }
}

/// Distance per day for the calendar, with the months and years that have any.
struct DayTable: Equatable, Sendable {
    struct Sum: Equatable, Sendable { var metres = 0.0; var days = 0 }
    private(set) var days: [Date: Double] = [:]
    /// Beginnings of the months with ways, from old to new.
    private(set) var months: [Date] = []
    /// The newest day with ways.
    private(set) var last: Date?
    private(set) var byMonth: [Date: Sum] = [:]
    private(set) var byYear: [Int: Sum] = [:]
    /// From new to old.
    var years: [Int] { byYear.keys.sorted(by: >) }

    init() {}
    init(_ list: [Date: Double], calendar: Calendar) {
        days = list.filter { $0.value > 0 }
        last = days.keys.max()
        var month: DateInterval?, year = 0
        for day in days.keys.sorted() {
            if month.map({ day >= $0.end }) ?? true {
                month = calendar.dateInterval(of: .month, for: day)
                year = calendar.component(.year, from: day)
                if let month { months.append(month.start) }
            }
            guard let month, let metres = days[day] else { continue }
            byMonth[month.start, default: Sum()].metres += metres
            byMonth[month.start, default: Sum()].days += 1
            byYear[year, default: Sum()].metres += metres
            byYear[year, default: Sum()].days += 1
        }
    }

    func neighbour(of month: Date, forward: Bool) -> Date? {
        forward ? months.first { $0 > month } : months.last { $0 < month }
    }

    /// The same month of another year, else the last one before it with ways, else the first one of that year.
    func month(in year: Int, like month: Date, calendar: Calendar) -> Date? {
        let wanted = calendar.component(.month, from: month)
        let own = months.filter { calendar.component(.year, from: $0) == year }
        return own.last { calendar.component(.month, from: $0) <= wanted } ?? own.first
    }

    /// Where the calendar opens: the chosen period, else the newest month with ways.
    func start(for span: MapSpan, calendar: Calendar) -> Date? {
        guard let range = span.interval(calendar) else { return months.last }
        if case .year = span { return months.last { range.contains($0) && $0 < range.end } ?? months.last }
        let month = calendar.dateInterval(of: .month, for: range.start)?.start
        return months.last { $0 == month } ?? months.last
    }

    /// Distance without unit for a small field.
    static func short(_ metres: Double, miles: Bool, locale: Locale = .current) -> String {
        let value = metres / (miles ? 1609.344 : 1000)
        if value < 0.05 { return "•" }
        return value.formatted(.number.precision(.fractionLength(value < 9.95 ? 1 : 0)).grouping(.never).locale(locale))
    }
}

/// All ways of this phone, read once and kept until the data changes.
struct MapBook: Sendable {
    struct Day: Sendable, Equatable { var metres = 0.0; var ways = 0 }
    /// From old to new.
    var ways: [MapWay] = []
    var days: [Date: Day] = [:]
    /// Days with ways, from old to new.
    var order: [Date] = []
    var table = DayTable()
    private var starts: [Date] = []

    init() {}
    init(_ list: [MapWay], calendar: Calendar) {
        ways = list.sorted { $0.way.start < $1.way.start }
        // The same day for most neighbours: asking the calendar for every way is slow.
        var current: DateInterval?
        for item in ways {
            if current.map({ item.way.start < $0.start || item.way.start >= $0.end }) ?? true { current = calendar.dateInterval(of: .day, for: item.way.start) }
            guard let day = current?.start else { starts.append(item.way.start); continue }
            starts.append(day)
            days[day, default: Day()].metres += item.way.metres
            days[day, default: Day()].ways += 1
        }
        order = days.keys.sorted()
        table = DayTable(days.mapValues(\.metres), calendar: calendar)
    }

    static func read(from store: SyncStore, running: UUID?, calendar: Calendar) -> MapBook {
        let state = store.state
        let uploaded = Set(state.tracks.values.filter(\.loaded).compactMap(\.client))
        var list: [MapWay] = []
        for recording in store.localRecordings() where recording.id != running && !uploaded.contains(recording.id) {
            list += Way.make(recording.points, spacing: 5).compactMap { MapWay(track: recording.id, local: true, history: false, way: $0) }
        }
        for (id, track) in state.tracks where track.loaded {
            if Task.isCancelled { return MapBook() }
            list += store.ways(id, spacing: 5).compactMap { MapWay(track: id, local: false, history: track.isHistory, way: $0) }
        }
        return MapBook(list, calendar: calendar)
    }

    /// "Neueste" are the newest 60 tracks. Long histories stay out unless there is nothing else.
    func ways(in span: MapSpan, calendar: Calendar) -> [MapWay] {
        switch span {
        case .all: return ways
        case .newest:
            let single = ways.filter { !$0.history }, list = single.isEmpty ? ways : single
            var tracks: Set<UUID> = [], from = list.count
            while from > 0, single.isEmpty ? list.count - from < 60 : tracks.count < 60 || tracks.contains(list[from - 1].track) {
                from -= 1
                tracks.insert(list[from].track)
            }
            return Array(list[from...])
        default:
            guard let range = span.interval(calendar) else { return [] }
            return zip(starts, ways).filter { $0.0 >= range.start && $0.0 < range.end }.map(\.1)
        }
    }

    /// Days with a way near a place, the newest first.
    func visits(lat: Double, lon: Double, within reach: Double) -> [Date] {
        var found: [Date] = []
        for (day, item) in zip(starts, ways).reversed() where found.last != day {
            if item.distance(lat: lat, lon: lon, within: reach) != nil { found.append(day) }
        }
        return found
    }
}

/// Playing the ways of a period in the order of time. Runs by distance, so that nights and gaps take no time.
struct Replay: Sendable {
    let ways: [MapWay]
    /// Metres before each way, at the end the sum.
    private let before: [Double]
    var metres: Double { before.last ?? 0 }
    /// 20 seconds and 0.2 per way, at most a minute.
    var seconds: Double { min(60, 20 + 0.2 * Double(ways.count)) }

    init(_ ways: [MapWay]) {
        self.ways = ways
        before = ways.reduce(into: [0]) { $0.append($0.last! + max(1, $1.way.metres)) }
    }

    struct Spot: Equatable, Sendable { var index: Int; var share: Double; var lat, lon: Double; var metres: Double }

    /// The way that is drawn at the moment, how much of it, and where the point is. `progress` 0...1.
    func spot(_ progress: Double) -> Spot? {
        guard !ways.isEmpty else { return nil }
        let goal = min(1, max(0, progress)) * metres
        var low = 0, high = ways.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if before[middle] <= goal { low = middle } else { high = middle - 1 }
        }
        let places = ways[low].way.places
        let share = min(1, (goal - before[low]) / (before[low + 1] - before[low]))
        var steps: [Double] = []
        for index in stride(from: 2, to: places.count - 1, by: 2) {
            steps.append(TrackAnalytics.haversine(lat1: Double(places[index - 2]), lon1: Double(places[index - 1]), lat2: Double(places[index]), lon2: Double(places[index + 1])))
        }
        var rest = share * steps.reduce(0, +), at = 0
        while at < steps.count - 1, rest > steps[at] { rest -= steps[at]; at += 1 }
        let t = steps[at] > 0 ? min(1, rest / steps[at]) : 1
        func mix(_ a: Float, _ b: Float) -> Double { Double(a) + (Double(b) - Double(a)) * t }
        return Spot(index: low, share: share, lat: mix(places[at * 2], places[at * 2 + 2]), lon: mix(places[at * 2 + 1], places[at * 2 + 3]), metres: goal)
    }
}

/// Rain radar of the Deutscher Wetterdienst: one picture of the whole country per time, so the service never learns where the user is.
enum Radar {
    /// Web Mercator in metres.
    static let west = 300_000.0, south = 5_700_000.0, east = 1_900_000.0, north = 7_600_000.0
    static let width = 720, height = 855
    static let step: TimeInterval = 900

    /// From one hour back to two hours ahead. Measured every five minutes; the newest needs some minutes to arrive.
    static func times(now: Date) -> [Date] {
        let newest = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 300).rounded(.down) * 300 - 300)
        return (-4...7).map { newest.addingTimeInterval(Double($0) * step) }
    }

    static func url(_ time: Date) -> URL {
        let format = ISO8601DateFormatter()
        var parts = URLComponents(string: "https://maps.dwd.de/geoserver/dwd/wms")!
        parts.queryItems = ["service": "WMS", "version": "1.3.0", "request": "GetMap", "layers": "dwd:Niederschlagsradar", "styles": "",
                            "format": "image/png", "transparent": "true", "crs": "EPSG:3857",
                            "bbox": "\(west),\(south),\(east),\(north)", "width": "\(width)", "height": "\(height)", "time": format.string(from: time)]
            .sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return parts.url!
    }

    private static let source: [(Int, Int, Int)] = [(51, 255, 255), (26, 204, 154), (1, 153, 52), (77, 179, 27), (153, 204, 1), (204, 230, 1), (255, 255, 1),
                                                    (255, 196, 1), (255, 137, 1), (255, 69, 1), (254, 0, 0), (229, 0, 76), (204, 0, 152), (102, 0, 203)]
    /// From light blue for drizzle to violet for cloudbursts: red, green, blue, opacity.
    static let colors: [(UInt8, UInt8, UInt8, UInt8)] = [
        (150, 205, 250, 110), (110, 180, 245, 140), (70, 150, 235, 165), (40, 120, 220, 180), (25, 90, 200, 190), (20, 65, 170, 200), (250, 220, 70, 205),
        (250, 190, 40, 210), (245, 150, 30, 215), (240, 105, 30, 220), (225, 50, 40, 225), (200, 20, 80, 230), (165, 20, 140, 235), (110, 20, 170, 240)]

    /// The picture also shows the range of the radar in grey and its border in pink; only rain stays. RGBA in place, premultiplied.
    static func recolor(_ pixels: inout [UInt8]) {
        var known: [UInt32: Int] = [:]
        for at in stride(from: 0, to: pixels.count - 3, by: 4) {
            guard pixels[at + 3] > 200 else {
                if pixels[at + 3] > 0 { for k in 0..<4 { pixels[at + k] = 0 } }
                continue
            }
            let key = UInt32(pixels[at]) << 16 | UInt32(pixels[at + 1]) << 8 | UInt32(pixels[at + 2])
            let level: Int
            if let found = known[key] { level = found } else {
                let r = Int(key >> 16), g = Int(key >> 8 & 255), b = Int(key & 255)
                let best = source.indices.min { distance(source[$0], r, g, b) < distance(source[$1], r, g, b) }!
                level = distance(source[best], r, g, b) < 1500 ? best : -1
                known[key] = level
            }
            guard level >= 0 else { for k in 0..<4 { pixels[at + k] = 0 }; continue }
            let c = colors[level], alpha = Int(c.3)
            pixels[at] = UInt8(Int(c.0) * alpha / 255)
            pixels[at + 1] = UInt8(Int(c.1) * alpha / 255)
            pixels[at + 2] = UInt8(Int(c.2) * alpha / 255)
            pixels[at + 3] = c.3
        }
    }

    private static func distance(_ c: (Int, Int, Int), _ r: Int, _ g: Int, _ b: Int) -> Int {
        (c.0 - r) * (c.0 - r) + (c.1 - g) * (c.1 - g) + (c.2 - b) * (c.2 - b)
    }
}

/// A photo of the library with time and place, before it is taken over.
struct PhotoCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let taken: Date
    let lat, lon: Double
}

enum PhotoChoice {
    /// At once, so that a transfer stays manageable.
    static let limit = 200
    static let reach = 500.0
    struct Result: Equatable, Sendable { var photos: [PhotoCandidate] = []; var inZones = 0; var known = 0 }

    /// The newest first, without photos that are there already and without those in privacy zones.
    static func make(_ list: [PhotoCandidate], range: DateInterval?, onWays: Bool, book: MapBook, existing: [(taken: Date, lat: Double, lon: Double)],
                     zones: [SyncZone], calendar: Calendar) -> Result {
        var result = Result()
        let taken = Dictionary(grouping: existing) { Int($0.taken.timeIntervalSince1970 / 10) }
        var days: [Date: [MapWay]] = [:]
        if onWays { for item in book.ways { days[calendar.startOfDay(for: item.way.start), default: []].append(item) } }
        for photo in list.sorted(by: { $0.taken > $1.taken }) {
            if let range, photo.taken < range.start || photo.taken >= range.end { continue }
            if onWays, !(days[calendar.startOfDay(for: photo.taken)] ?? []).contains(where: { $0.distance(lat: photo.lat, lon: photo.lon, within: reach) != nil }) { continue }
            if zones.contains(where: { TrackAnalytics.haversine(lat1: $0.lat, lon1: $0.lon, lat2: photo.lat, lon2: photo.lon) <= Double($0.radius) }) {
                result.inZones += 1
                continue
            }
            let key = Int(photo.taken.timeIntervalSince1970 / 10)
            let same = (key - 1...key + 1).contains { slot in
                (taken[slot] ?? []).contains {
                    abs($0.taken.timeIntervalSince(photo.taken)) <= 2 && TrackAnalytics.haversine(lat1: $0.lat, lon1: $0.lon, lat2: photo.lat, lon2: photo.lon) <= 50
                }
            }
            if same { result.known += 1 } else { result.photos.append(photo) }
        }
        return result
    }
}
